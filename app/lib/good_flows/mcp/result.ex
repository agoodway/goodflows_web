defmodule GoodFlows.MCP.Result do
  @moduledoc """
  Builds MCP tool results from plain Elixir values.

  It also adds the values a tool takes to Arbor's input validation errors.
  Arbor names the argument and the schema rule it breaks ("#/to: value does
  not satisfy enum"), which does not tell a model what to send instead. A
  tool module that declares

      @before_compile GoodFlows.MCP.Result
      @explained_tools ["move_change"]

  after `use Arbor.MCP.Server.DSL` answers such an error for those tools with
  what the schema allows appended. Every call of such a module runs inside
  `GoodFlows.MCP.CurrentTool.within/2`, so a handler can read its tool's
  name. When Arbor gave up on checking the
  arguments, which it words like an error in them, the answer says so instead.
  """

  alias Arbor.MCP.Server.{Context, Result}
  alias GoodFlows.MCP.CurrentTool

  # The most `fits_message?/1` lets a page take. Arbor drops a message over its
  # own `max_output_frame_bytes` or `max_output_term_bytes`, which
  # `GoodFlows.Application` sets higher, and the call then ends without an answer.
  @max_message_bytes 1_048_576
  # The keys Arbor adds around a result, such as `_meta`.
  @envelope_bytes 1_024

  defmacro __before_compile__(_env) do
    quote do
      defoverridable handle_call_tool: 3

      @impl true
      def handle_call_tool(name, arguments, state) when name in @explained_tools do
        {:ok, %{inputSchema: schema}, _state} = handle_get_tool(name, state)

        unquote(CurrentTool).within(name, fn ->
          with {:ok, result, state} <- super(name, arguments, state),
               do: {:ok, unquote(__MODULE__).explain_input_error(result, schema), state}
        end)
      end

      def handle_call_tool(name, arguments, state),
        do: unquote(CurrentTool).within(name, fn -> super(name, arguments, state) end)
    end
  end

  @doc "A successful result carrying `value` as both JSON text and structured content."
  @spec ok(term()) :: map()
  def ok(value) do
    value = jsonable(value)
    Result.structured(Jason.encode!(value), value)
  end

  @doc "A tool error the calling model can read and correct."
  @spec error(String.t()) :: map()
  def error(message) when is_binary(message), do: Result.error(message)

  @doc "`result`, with what `schema` allows when it is an input validation error."
  @spec explain_input_error(map(), map()) :: map()
  def explain_input_error(
        %{isError: true, content: [%{text: "Input validation error: invalid"}]},
        _schema
      ) do
    # All Arbor says when its check runs out of time or hits a size limit.
    error(
      "The arguments could not be checked, for example because the server is busy. " <>
        "Nothing was done. Send the same call again. If it keeps failing, " <>
        "the arguments may be too large."
    )
  end

  def explain_input_error(
        %{isError: true, content: [%{text: "Input validation error" <> _ = text}]},
        schema
      ) do
    allowed =
      for {name, property} <- schema.properties,
          text =~ "#/#{name}:",
          do: "#{name} #{takes(property)}"

    error(Enum.join([text | allowed] ++ ["Nothing was done. Correct it and call again."], ". "))
  end

  def explain_input_error(result, _schema), do: result

  @doc """
  Whether `result`, as the answer to the request being served, fits in one
  1 MiB MCP message. Arbor limits both the JSON it sends, in which the JSON text of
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

  defp takes(%{enum: values}), do: "must be one of " <> Enum.join(values, ", ")

  defp takes(%{type: "integer", minimum: min, maximum: max}),
    do: "must be a whole number from #{min} to #{max}"

  defp takes(%{type: "integer", minimum: min}), do: "must be a whole number of at least #{min}"
  defp takes(%{type: "string"}), do: "must be text"
  defp takes(%{type: ["string", "null"]}), do: "must be text or null"
end
