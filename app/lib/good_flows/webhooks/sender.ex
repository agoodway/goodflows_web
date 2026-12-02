defmodule GoodFlows.Webhooks.Sender do
  @moduledoc """
  Sends one webhook delivery. It resolves the URL's host, refuses the
  delivery when any of its addresses is in a refused range
  (`GoodFlows.Webhooks.Address.refusal/2`), and connects only to an
  address it checked: the request goes to that IP, with the URL's host
  name as the `Host` header and as the TLS server name, so certificate
  verification still runs against the host name. Redirects are not
  followed, nothing is retried here, the response body is read and
  discarded, and the whole request is abandoned after 10 seconds.

  Results: `{:status, status, headers}`, `{:error, message}` for a
  timeout, connection error or unresolved host (retried by the caller),
  or `{:refused, reason}` for a refused address. No message contains the
  URL beyond its host.
  """
  alias GoodFlows.Webhooks.{Address, Webhook}

  @timeout_ms 10_000

  @typedoc "The result of one attempt."
  @type result ::
          {:status, pos_integer(), %{optional(String.t()) => [String.t()]}}
          | {:error, String.t()}
          | {:refused, String.t()}

  @doc """
  Sends `body` to the webhook's URL with `headers` (the idempotency key,
  signature and authorization headers of this attempt) besides
  `Content-Type`, `User-Agent` and `Host`.
  """
  @spec send(Webhook.t(), iodata(), [{String.t(), String.t()}]) :: result()
  def send(%Webhook{} = webhook, body, headers) do
    uri = URI.parse(webhook.url)
    host = String.downcase(uri.host)

    case Address.resolve(host) do
      {:ok, ips} -> check_and_send(uri, host, ips, body, headers)
      {:error, reason} -> {:error, "could not resolve #{host} (#{inspect(reason)}); retrying"}
    end
  end

  defp check_and_send(uri, host, ips, body, headers) do
    loopback_ok? =
      uri.scheme == "http" and Address.allow_loopback?() and Address.loopback_host?(host)

    refused =
      Enum.find_value(ips, fn ip ->
        case Address.refusal(ip, loopback_ok?) do
          nil -> nil
          range -> {ip, range}
        end
      end)

    cond do
      refused != nil ->
        {ip, range} = refused

        {:refused,
         "#{host} resolves to #{range} address #{:inet.ntoa(ip)}, which webhooks may not " <>
           "reach; register an https URL of a public host"}

      uri.scheme == "http" and not loopback_ok? ->
        {:refused,
         "http URLs are allowed only to loopback hosts while the loopback-webhooks setting " <>
           "is on; register an https URL"}

      true ->
        request(uri, host, hd(ips), body, headers)
    end
  end

  defp request(uri, host, ip, body, headers) do
    port = uri.port || URI.default_port(uri.scheme)
    target = %{uri | host: ip |> :inet.ntoa() |> to_string(), port: port, userinfo: nil}

    options = [
      url: URI.to_string(target),
      body: body,
      headers:
        [
          {"host", host_header(uri.scheme, host, port)},
          {"content-type", "application/json"},
          {"user-agent", "GoodFlows-Webhooks/1"}
        ] ++ headers,
      inet6: tuple_size(ip) == 8,
      receive_timeout: @timeout_ms,
      # One pool per host name (the TLS server name), closed when idle.
      finch: [
        pool_max_idle_time: 60_000,
        conn_opts: [
          hostname: host,
          transport_opts: [timeout: @timeout_ms, inet6: tuple_size(ip) == 8]
        ]
      ],
      retry: false,
      redirect: false,
      decode_body: false,
      compressed: false,
      into: fn {:data, _data}, acc -> {:cont, acc} end
    ]

    # A raise or exit inside the request comes back as a result, so it
    # cannot take the linked delivery task down with it.
    task =
      Task.async(fn ->
        try do
          Req.post(options)
        rescue
          exception -> {:error, exception}
        catch
          kind, _reason -> {:error, kind}
        end
      end)

    case Task.yield(task, @timeout_ms) || Task.shutdown(task, :brutal_kill) do
      {:ok, {:ok, %Req.Response{status: status, headers: headers}}} ->
        {:status, status, headers}

      {:ok, {:error, exception}} when is_exception(exception) ->
        {:error, "could not deliver to #{host}: #{reason(exception)}; retrying"}

      {:ok, {:error, _kind}} ->
        {:error, "the request to #{host} failed; retrying"}

      {:exit, _reason} ->
        {:error, "the request to #{host} failed; retrying"}

      nil ->
        {:error, "#{host} did not answer within 10 seconds; retrying"}
    end
  end

  defp host_header(scheme, host, port) do
    name = if String.contains?(host, ":"), do: "[#{host}]", else: host
    if URI.default_port(scheme) == port, do: name, else: "#{name}:#{port}"
  end

  defp reason(%{reason: :timeout}), do: "timed out"
  defp reason(%{reason: reason}) when is_atom(reason), do: inspect(reason)
  defp reason(%{reason: {:tls_alert, _alert}}), do: "TLS handshake failed"
  defp reason(%{__struct__: module}), do: "#{inspect(module)}"
end
