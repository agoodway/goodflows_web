defmodule GoodFlows.Webhooks.Address do
  @moduledoc """
  Where a webhook URL may point. `check_url/1` validates a URL at
  registration; `resolve/1` resolves a host at delivery and `refusal/2`
  says why an address may not be reached.

  Refused: unspecified (`0.0.0.0/8`, `::`), loopback (`127.0.0.0/8`,
  `::1`), private (RFC 1918), shared (`100.64.0.0/10`), link-local
  (`169.254.0.0/16`, which holds the cloud metadata address, and
  `fe80::/10`), unique-local (`fc00::/7`), multicast (`224.0.0.0/4`,
  `ff00::/8`) and the IPv4-mapped form (`::ffff:0:0/96`) of any of them.
  While the loopback-webhooks setting
  (`config :good_flows, :webhooks_allow_loopback`, on only in development
  and test) is on, an `http` URL to a loopback host may register, and its
  loopback addresses may be reached.
  """

  import Bitwise

  @max_url_bytes 2048
  @resolve_timeout_ms 5_000

  @doc "The longest URL accepted, in bytes."
  @spec max_url_bytes() :: pos_integer()
  def max_url_bytes, do: @max_url_bytes

  @doc "Whether the loopback-webhooks setting is on."
  @spec allow_loopback?() :: boolean()
  def allow_loopback?, do: Application.get_env(:good_flows, :webhooks_allow_loopback, false)

  @doc """
  Validates a URL for registration. Returns `{:ok, host}` (lowercase) or
  `{:error, message}`; no message contains the URL.
  """
  @spec check_url(String.t()) :: {:ok, String.t()} | {:error, String.t()}
  def check_url(url) when is_binary(url) do
    with :ok <- check_size(url),
         {:ok, uri} <- parse(url) do
      check_target(uri)
    end
  end

  defp check_size(url) when byte_size(url) > @max_url_bytes,
    do: {:error, "must be at most #{@max_url_bytes} bytes"}

  defp check_size(_url), do: :ok

  defp parse(url) do
    case URI.new(url) do
      {:ok, %URI{userinfo: userinfo}} when is_binary(userinfo) ->
        {:error,
         "must not carry a user name or password; send the URL without the part before @ in its host"}

      {:ok, %URI{scheme: scheme, host: host} = uri}
      when scheme in ["http", "https"] and is_binary(host) and host != "" ->
        {:ok, %{uri | host: String.downcase(host)}}

      {:ok, %URI{scheme: scheme}} when scheme not in [nil, "http", "https"] ->
        {:error, "must be an https URL"}

      _other ->
        {:error, "is not a valid URL; send an absolute https URL with a host"}
    end
  end

  defp check_target(%URI{scheme: "http", host: host}) do
    if allow_loopback?() and loopback_host?(host),
      do: {:ok, host},
      else: {:error, "must be an https URL"}
  end

  defp check_target(%URI{scheme: "https", host: host}) do
    case lenient_ip_literal(host) do
      {:ok, ip} ->
        case refusal(ip, false) do
          nil -> {:ok, host}
          range -> {:error, "names #{range} address #{host}; use a public host"}
        end

      :error ->
        {:ok, host}
    end
  end

  @doc "Whether `host` (lowercase, without brackets) is a loopback host name or address."
  @spec loopback_host?(String.t()) :: boolean()
  def loopback_host?(host) do
    case ip_literal(host) do
      {:ok, ip} -> loopback?(ip)
      :error -> host == "localhost" or String.ends_with?(host, ".localhost")
    end
  end

  @doc "Parses an IP literal host."
  @spec ip_literal(String.t()) :: {:ok, :inet.ip_address()} | :error
  def ip_literal(host) do
    case :inet.parse_strict_address(String.to_charlist(host)) do
      {:ok, ip} -> {:ok, ip}
      {:error, _reason} -> :error
    end
  end

  # Also the short and numeric IPv4 forms (127.1, 2130706433, 0177.0.0.1)
  # that the resolver and URL parsers read as an address, with or without
  # one trailing dot (127.0.0.1.).
  defp lenient_ip_literal(host) do
    case :inet.parse_address(String.to_charlist(String.replace_suffix(host, ".", ""))) do
      {:ok, ip} -> {:ok, ip}
      {:error, _reason} -> :error
    end
  end

  @doc """
  Resolves `host` to every IPv4 and IPv6 address it has (an IP literal
  resolves to itself). `{:error, reason}` when it has none or the resolver
  times out.
  """
  @spec resolve(String.t()) :: {:ok, [:inet.ip_address()]} | {:error, term()}
  def resolve(host) do
    case ip_literal(host) do
      {:ok, ip} ->
        {:ok, [ip]}

      :error ->
        resolve_name(String.to_charlist(host))
    end
  end

  # IPv4 addresses first, so a dual-stack host is reached over IPv4.
  defp resolve_name(name) do
    results =
      for family <- [:inet, :inet6], do: :inet.getaddrs(name, family, @resolve_timeout_ms)

    case for({:ok, ips} <- results, ip <- ips, uniq: true, do: ip) do
      [] -> {:error, Enum.find_value(results, &resolve_error/1)}
      ips -> {:ok, ips}
    end
  end

  defp resolve_error({:error, reason}), do: reason
  defp resolve_error(_result), do: nil

  @doc """
  Why `ip` may not be reached, as text naming the range, or nil when it
  may. With `allow_loopback?` true, loopback addresses may be reached.
  """
  @spec refusal(:inet.ip_address(), boolean()) :: String.t() | nil
  def refusal({0, 0, 0, 0, 0, 0xFFFF, high, low}, allow_loopback?) do
    ip = {high >>> 8, high &&& 0xFF, low >>> 8, low &&& 0xFF}

    case refusal(ip, allow_loopback?) do
      nil -> nil
      range -> "an IPv4-mapped " <> Regex.replace(~r/^an? /, range, "")
    end
  end

  def refusal(ip, allow_loopback?) do
    case range(ip) do
      nil -> nil
      "a loopback" <> _rest when allow_loopback? -> nil
      range -> range
    end
  end

  @doc "Whether `ip` is a loopback address (including its IPv4-mapped form)."
  @spec loopback?(:inet.ip_address()) :: boolean()
  def loopback?(ip), do: match?("a loopback" <> _rest, range(ip)) or mapped_loopback?(ip)

  defp mapped_loopback?({0, 0, 0, 0, 0, 0xFFFF, high, _low}), do: high >>> 8 == 127
  defp mapped_loopback?(_ip), do: false

  defp range({0, _b, _c, _d}), do: "an unspecified (0.0.0.0/8)"
  defp range({127, _b, _c, _d}), do: "a loopback (127.0.0.0/8)"
  defp range({10, _b, _c, _d}), do: "a private (RFC 1918, 10.0.0.0/8)"
  defp range({172, b, _c, _d}) when b in 16..31, do: "a private (RFC 1918, 172.16.0.0/12)"
  defp range({192, 168, _c, _d}), do: "a private (RFC 1918, 192.168.0.0/16)"
  defp range({100, b, _c, _d}) when b in 64..127, do: "a shared (100.64.0.0/10)"
  defp range({169, 254, _c, _d}), do: "a link-local (169.254.0.0/16)"
  defp range({a, _b, _c, _d}) when a in 224..239, do: "a multicast (224.0.0.0/4)"
  defp range({_a, _b, _c, _d}), do: nil
  defp range({0, 0, 0, 0, 0, 0, 0, 0}), do: "an unspecified (::)"
  defp range({0, 0, 0, 0, 0, 0, 0, 1}), do: "a loopback (::1)"

  defp range({a, _, _, _, _, _, _, _}) when (a &&& 0xFE00) == 0xFC00,
    do: "a unique-local (fc00::/7)"

  defp range({a, _, _, _, _, _, _, _}) when (a &&& 0xFFC0) == 0xFE80,
    do: "a link-local (fe80::/10)"

  defp range({a, _, _, _, _, _, _, _}) when (a &&& 0xFF00) == 0xFF00, do: "a multicast (ff00::/8)"
  defp range({_a, _, _, _, _, _, _, _}), do: nil
end
