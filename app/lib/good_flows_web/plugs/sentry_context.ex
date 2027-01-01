defmodule GoodFlowsWeb.Plugs.SentryContext do
  @moduledoc """
  Runs `Sentry.PlugContext` on a copy of the request without any `search`
  parameter, so it is absent from the `url`, `query_string` and `data` of
  every Sentry event of the request. Like the `:filter_parameters` of the
  request logs, this takes every name that contains `search`, at any level,
  so a misspelled one such as `search[` is left out too.

  A `search` can be a private test name, as a query parameter or as an
  argument of the MCP tool `list_run_tests` (see
  `GoodFlows.TestReports.RunTests`), and must not reach a third party. The
  request itself goes on unchanged.

  For `/api/v1/projects/:project/verify-runs/:run_id` and an account's MCP
  endpoint the copy has no query at all: a client may send a presigned URL that
  they returned as `scenario`, `result` or any other parameter. For a service
  webhook's setup page (`/webhook-setup/:token`) the copy has neither the
  token in its path nor any parameter, since the body holds a receiver's key.

  No query string makes this plug raise. When a query cannot be decoded, the
  Sentry context has no query; the plugs that need the query answer `400`.
  """
  @behaviour Plug

  alias GoodFlowsWeb.Plugs.BodyParsers
  alias Plug.Conn
  alias Plug.Conn.InvalidQueryError

  @impl Plug
  def init(opts), do: Sentry.PlugContext.init(opts)

  @impl Plug
  def call(conn, opts) do
    conn |> without_link_query() |> without_search() |> Sentry.PlugContext.call(opts)
    conn
  end

  # Decoded as the router does it, which serves `verify%2Druns` too.
  defp without_link_query(conn) do
    case BodyParsers.decoded_path(conn) do
      ["api", "v1", "projects", _project, "verify-runs", _run_id] -> without_query(conn)
      ["accounts", _account, "mcp"] -> without_query(conn)
      ["webhook-setup" | _token] -> without_setup_token(conn)
      _other -> conn
    end
  end

  # A service webhook's setup path is its secret token, and its body the
  # receiver's key: neither goes to Sentry.
  defp without_setup_token(conn) do
    %{
      conn
      | request_path: "/webhook-setup/[FILTERED]",
        path_info: ["webhook-setup", "[FILTERED]"],
        query_string: "",
        query_params: %{},
        path_params: %{},
        body_params: %{},
        params: %{}
    }
  end

  # The parsed body stays: it names the MCP tool that failed.
  defp without_query(conn) do
    body = if is_struct(conn.body_params), do: %{}, else: conn.body_params
    %{conn | query_string: "", query_params: %{}, params: body}
  end

  defp without_search(conn) do
    conn = fetch_query(%{conn | query_string: drop_search_pairs(conn.query_string)})
    %{conn | params: drop_search(conn.params)}
  end

  defp fetch_query(conn) do
    Conn.fetch_query_params(conn)
  rescue
    InvalidQueryError ->
      Conn.fetch_query_params(%{conn | query_string: ""})
  end

  # Keeps the other pairs as they were sent: a decoded query cannot always be
  # encoded again.
  defp drop_search_pairs(query) do
    query |> String.split("&") |> Enum.reject(&search_pair?/1) |> Enum.join("&")
  end

  defp search_pair?(pair) do
    [name | _value] = String.split(pair, "=", parts: 2)
    name |> URI.decode_www_form() |> search?()
  end

  # `x[][a]=1&x[a]=2` decodes to a map with a nil key.
  defp search?(name), do: is_binary(name) and String.contains?(name, "search")

  defp drop_search(%_struct{} = value), do: value

  defp drop_search(%{} = map),
    do: for({key, value} <- map, not search?(key), into: %{}, do: {key, drop_search(value)})

  defp drop_search(list) when is_list(list), do: Enum.map(list, &drop_search/1)
  defp drop_search(value), do: value
end
