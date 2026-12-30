defmodule GoodFlows.MCP.Result do
  @moduledoc "Builds MCP tool results from plain Elixir values."

  alias Arbor.MCP.Server.{Context, Result}

  # Arbor's default `max_output_frame_bytes` and `max_output_term_bytes`. It
  # drops a larger message, and the call then ends without an answer.
  @max_message_bytes 1_048_576
  # The keys Arbor adds around a result, such as `_meta`.
  @envelope_bytes 1_024

  @doc "A successful result carrying `value` as both JSON text and structured content."
  @spec ok(term()) :: map()
  def ok(value) do
    value = jsonable(value)
    Result.structured(Jason.encode!(value), value)
  end

  @doc "A tool error the calling model can read and correct."
  @spec error(String.t()) :: map()
  def error(message) when is_binary(message), do: Result.error(message)

  @doc """
  Whether `result`, as the answer to the request being served, fits in one
  MCP message. Arbor limits both the JSON it sends, in which the JSON text of
  `ok/1` is escaped, and the size of the Erlang term it is made from.
  """
  @spec fits_message?(map()) :: boolean()
  def fits_message?(result) do
    message = %{"jsonrpc" => "2.0", "id" => Context.request_id(), "result" => result}
    limit = @max_message_bytes - @envelope_bytes

    :erlang.external_size(message) <= limit and
      message |> Jason.encode_to_iodata!() |> IO.iodata_length() <= limit
  end

  @doc "Converts structs, atoms, dates and decimals into JSON-encodable values."
  @spec jsonable(term()) :: term()
  def jsonable(%DateTime{} = value), do: DateTime.to_iso8601(value)
  def jsonable(%Decimal{} = value), do: Decimal.to_float(value)
  def jsonable(%_{} = struct), do: struct |> Map.from_struct() |> jsonable()

  def jsonable(map) when is_map(map) do
    Map.new(map, fn {key, value} -> {to_string(key), jsonable(value)} end)
  end

  def jsonable(list) when is_list(list), do: Enum.map(list, &jsonable/1)
  def jsonable(value) when is_boolean(value) or is_nil(value), do: value
  def jsonable(value) when is_atom(value), do: Atom.to_string(value)
  def jsonable(value) when is_binary(value) or is_number(value), do: value
  def jsonable(value), do: inspect(value)
end
