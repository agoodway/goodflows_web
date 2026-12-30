defmodule GoodFlowsWeb.Plugs.JsonBody do
  @moduledoc """
  Reads a strict JSON body for change request and review policy writes,
  after authentication and project (and change request) resolution. The
  endpoint leaves these routes unparsed
  (`GoodFlowsWeb.Plugs.BodyParsers.strict_json_route?/1`).

      plug JsonBody, limit: :change_request_max_body_bytes, default: 65_536

  The rules follow workflow-run uploads: `415` unless `Content-Type` is
  `application/json` (optionally `charset=utf-8`) with no `Content-Encoding`
  other than `identity`; `413` when the declared `Content-Length` or the
  bytes read exceed the limit (`config :good_flows, <limit>`, read on every
  request, falling back to `default`); `408` past the read deadline
  (`:change_request_read_timeout_ms`, default 30,000); `400` for an
  unreadable body or malformed JSON; and `422` on `body` for nesting deeper
  than 8 levels, duplicate keys, U+0000 or integers beyond ±(2^53 - 1).
  Messages are fixed and never echo the body. With `errors: {module,
  function}`, those `422` errors are rendered by `module.function(errors)`
  from the `{path, message}` list instead, for a route that names the
  value at fault.

  The normalized document is stored at `:json_body` in `conn.private`,
  and the SHA-256 of the raw body bytes at `:json_body_sha256`.
  """
  @behaviour Plug

  import Plug.Conn

  alias GoodFlows.DocumentErrors
  alias GoodFlows.JsonDocument
  alias GoodFlowsWeb.{RawBody, RawBodyHeaders}

  @max_depth 8
  @max_integer JsonDocument.max_integer()
  @default_read_timeout_ms 30_000

  @impl Plug
  def init(opts), do: Keyword.validate!(opts, [:limit, :default, :errors])

  @impl Plug
  def call(conn, opts) do
    case read(conn, opts) do
      {:ok, conn} -> conn
      {:error, conn, reason} -> reject(conn, reason, opts)
    end
  end

  @doc """
  Reads the body like `call/2`, but returns the reason for a refused body
  instead of responding.
  """
  @spec read(Plug.Conn.t(), keyword()) :: {:ok, Plug.Conn.t()} | {:error, Plug.Conn.t(), term()}
  def read(conn, opts) do
    limit = limit(opts)
    deadline = System.monotonic_time(:millisecond) + read_timeout_ms()

    with :ok <- RawBodyHeaders.check_json_content_type(conn),
         :ok <- RawBodyHeaders.check_content_encoding(conn),
         :ok <- RawBodyHeaders.check_declared_length(conn, limit),
         {:ok, conn, body} <- RawBody.read(conn, limit, deadline) do
      decode(conn, body)
    else
      {:error, reason} -> {:error, conn, reason}
      {:error, conn, reason} -> {:error, conn, reason}
    end
  end

  defp limit(opts), do: Application.get_env(:good_flows, opts[:limit], opts[:default])

  @doc """
  Applies the size, nesting, integer and U+0000 rules of `read/2` to an
  object that was already decoded, such as an MCP call's arguments. Size and
  nesting are those of its compact JSON. A refusal names the keys of `object`
  at fault: for the size, the key with the largest value. A duplicate key is
  gone by now, so it is not refused.
  """
  @spec check_object(%{String.t() => term()}, keyword()) ::
          {:ok, map()} | {:error, %{String.t() => [String.t()]}}
  def check_object(object, opts) do
    with :ok <- check_object_size(object, limit(opts)),
         :ok <- check_object_depth(object),
         {:error, errors} when is_list(errors) <- JsonDocument.normalize(object) do
      by_key =
        for error <- errors do
          {path, message} = name_range(error)
          {Enum.take(path, 1), message}
        end

      {:error, DocumentErrors.render(by_key)}
    end
  end

  defp check_object_size(object, limit) do
    size = json_size(object)

    if size <= limit do
      :ok
    else
      {key, _value} = Enum.max_by(object, fn {_key, value} -> json_size(value) end)

      message =
        "is too large: the arguments are #{size} bytes of JSON, over the limit of #{limit}"

      {:error, %{key => [message]}}
    end
  end

  defp json_size(value), do: value |> Jason.encode_to_iodata!() |> IO.iodata_length()

  defp check_object_depth(object) do
    Enum.find_value(object, :ok, fn {key, value} ->
      case JsonDocument.check_depth(Jason.encode!(%{key => value}), @max_depth) do
        :ok -> nil
        {:error, :too_deep} -> {:error, %{key => [too_deep()]}}
      end
    end)
  end

  @doc "The overall body read deadline in milliseconds."
  @spec read_timeout_ms() :: pos_integer()
  def read_timeout_ms,
    do:
      Application.get_env(:good_flows, :change_request_read_timeout_ms, @default_read_timeout_ms)

  defp decode(conn, body) do
    with :ok <- JsonDocument.check_depth(body, @max_depth),
         {:ok, decoded} <- JsonDocument.decode(body),
         {:ok, document} <- JsonDocument.normalize(decoded) do
      {:ok,
       conn
       |> put_private(:json_body, document)
       |> put_private(:json_body_sha256, :crypto.hash(:sha256, body))}
    else
      {:error, errors} when is_list(errors) -> {:error, conn, Enum.map(errors, &name_range/1)}
      {:error, reason} -> {:error, conn, reason}
    end
  end

  # Test reports keep the bare message, which their spec quotes.
  defp name_range({path, "is out of range"}) do
    {path,
     "has an integer that is out of range; send integers from -#{@max_integer} to #{@max_integer}"}
  end

  defp name_range(error), do: error

  defp reject(conn, reason, opts) when is_list(reason),
    do: reject_errors(conn, reason, opts[:errors])

  defp reject(conn, :too_deep, _opts) do
    send_json(conn, 422, %{errors: %{"body" => [too_deep()]}})
  end

  defp reject(conn, :too_large, opts) do
    detail = "Body exceeds the limit of #{limit(opts)} bytes; shorten it and send it again"
    send_json(conn, 413, %{errors: %{detail: detail}})
  end

  defp reject(conn, reason, _opts) do
    {status, detail} = error(reason)
    send_json(conn, status, %{errors: %{detail: detail}})
  end

  defp too_deep do
    "is nested deeper than the limit of #{@max_depth} levels of objects and arrays; " <>
      "send a flatter document"
  end

  defp reject_errors(conn, errors, {module, function}),
    do: send_json(conn, 422, %{errors: apply(module, function, [errors])})

  defp reject_errors(conn, errors, nil) do
    messages = errors |> Enum.map(&elem(&1, 1)) |> Enum.uniq()
    send_json(conn, 422, %{errors: %{"body" => messages}})
  end

  defp send_json(conn, status, body) do
    conn
    |> put_resp_content_type("application/json")
    |> send_resp(status, Jason.encode!(body))
    |> halt()
  end

  defp error(:unsupported_media_type),
    do: {415, "Content-Type must be application/json (charset utf-8)"}

  defp error(:unsupported_encoding), do: {415, "Content-Encoding must be absent or identity"}
  defp error(:timeout), do: {408, "Body was not received in time"}
  defp error(:unreadable), do: {400, "Body could not be read"}
  defp error(:malformed_json), do: {400, "Body is not valid JSON"}
end
