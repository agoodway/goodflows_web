defmodule GoodFlowsWeb.Plugs.VersionQuery do
  @moduledoc """
  Keeps the 400 for a malformed query on `GET /api/v1/version` out of caches.

  The endpoint reads the query before the router runs, so that error never
  reaches the router's `:no_store` pipeline. This plug reads the query of that
  route first, and hands a failure on with a conn that has the header. Every
  other request passes through unchanged.
  """
  @behaviour Plug

  import Plug.Conn

  alias Plug.Conn.WrapperError

  @impl Plug
  def init(opts), do: opts

  @impl Plug
  def call(%Plug.Conn{method: method, path_info: [_, _, _] = path} = conn, _opts)
      when method in ["GET", "HEAD"] do
    # Decoded as the router does it. A malformed escape stays as it is.
    if Enum.map(path, &URI.decode/1) == ["api", "v1", "version"],
      do: fetch_query(conn),
      else: conn
  end

  def call(conn, _opts), do: conn

  defp fetch_query(conn) do
    fetch_query_params(conn)
  rescue
    error in Plug.Conn.InvalidQueryError ->
      conn
      |> put_resp_header("cache-control", "no-store")
      |> WrapperError.reraise(:error, error, __STACKTRACE__)
  end
end
