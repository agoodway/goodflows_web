defmodule GoodFlowsWeb.PublicFormat do
  @moduledoc "Public page negotiation. More specific media ranges override wildcards, even at q=0."
  alias Plug.Conn.Utils

  @offers [{:html, "text", "html"}, {:md, "text", "markdown"}, {:json, "application", "json"}]

  @doc "Validates the explicit override first, otherwise ranks the three offers in server preference order."
  def negotiate("html", _), do: {:ok, :html}
  def negotiate(md, _) when md in ["md", "markdown"], do: {:ok, :md}
  def negotiate("json", _), do: {:ok, :json}
  def negotiate(nil, []), do: {:ok, :html}

  def negotiate(nil, headers) do
    ranges =
      for header <- headers,
          range <- media_ranges(header),
          {:ok, type, subtype, params} <- [Utils.media_type(range)],
          media_params = Map.delete(params, "q"),
          supported?(media_params),
          do: {type, subtype, map_size(media_params), quality(params["q"])}

    @offers
    |> Enum.map(fn {format, type, subtype} -> {format, weight(ranges, type, subtype)} end)
    |> Enum.max_by(&elem(&1, 1))
    |> case do
      {_, 0} -> :not_acceptable
      {format, _} -> {:ok, format}
    end
  end

  def negotiate(_, _), do: :invalid_format

  # Neither UTF-8 nor a quality value can contain a comma or a literal quote.
  # Mask those values so Plug splits neither a quoted comma nor an escaped quote.
  defp media_ranges(header) do
    header
    |> String.replace(~r/"(?:[^"\\]++|\\.)*+"/, fn value ->
      if String.contains?(value, [",", "\\\""]), do: "unsupported", else: value
    end)
    |> Utils.list()
  end

  defp supported?(params) when map_size(params) == 0, do: true

  defp supported?(%{"charset" => charset} = params) when map_size(params) == 1,
    do: String.downcase(charset) == "utf-8"

  defp supported?(_), do: false

  defp quality(nil), do: 1000
  defp quality(q) when q in ["1", "1.", "1.0", "1.00", "1.000"], do: 1000

  defp quality("0." <> fraction) when byte_size(fraction) <= 3 do
    if fraction =~ ~r/\A[0-9]*\z/,
      do: String.to_integer(String.pad_trailing(fraction, 3, "0")),
      else: 0
  end

  defp quality(_), do: 0

  defp weight(ranges, type, subtype) do
    ranges
    |> Enum.map(fn
      {^type, ^subtype, params, q} -> {3, params, q}
      {^type, "*", params, q} -> {2, params, q}
      {"*", "*", params, q} -> {1, params, q}
      _ -> {0, 0, 0}
    end)
    |> Enum.max(fn -> {0, 0, 0} end)
    |> elem(2)
  end
end
