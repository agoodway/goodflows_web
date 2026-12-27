defmodule GoodFlowsWeb.MCP.LoadAccount do
  @moduledoc """
  Resolves the `:account_slug` of an MCP URL to an active account.

  A former slug keeps serving instead of redirecting. OAuth tokens and
  consents are bound to the exact URL the client connects to, so the challenge,
  the metadata and the token check all use the slug from the URL.

  An unknown or suspended slug gets the same generic 404 a non-member gets, so
  the response does not reveal which accounts exist.
  """

  @behaviour Plug

  alias GoodFlows.AccountContext
  alias GoodFlowsWeb.MCP.Error

  @impl Plug
  def init(opts), do: opts

  @impl Plug
  def call(conn, _opts) do
    case AccountContext.get_active_account_by_slug(conn.path_params["account_slug"]) do
      {:ok, account} -> Plug.Conn.assign(conn, :mcp_account, account)
      {:error, :not_found} -> Error.not_found(conn)
    end
  end
end
