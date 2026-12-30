defmodule GoodFlowsWeb.MCP.AuthPlug do
  @moduledoc """
  The MCP endpoint of one account: `/accounts/:account_slug/mcp`.

  Every request except a CORS preflight needs a bearer access token issued by
  this app. The token must be bound to this account's MCP URL, carry an MCP
  scope that covers the request, and belong to a user who is still a member of
  the account. Browser session cookies are never accepted.

  The scopes are checked against the request `Plug.Parsers` decoded, and that
  same term is what Arbor runs: it is passed on as `conn.assigns.raw_body`,
  which Arbor reads instead of the body. A body that is not JSON
  (`application/json` or `application/*+json`) is passed on as `null`, which
  Arbor answers with a `400` JSON-RPC error.

  An authorized request is handed to `Arbor.MCP.HttpPlug` with a
  `GoodFlows.MCP.Scope` as its application context. The user is the
  request's principal and the account its tenant, so MCP sessions and stored
  tasks cannot be shared between users or accounts.

  Runs after `GoodFlowsWeb.MCP.LoadAccount`.
  """

  @behaviour Plug

  import Plug.Conn

  alias Arbor.MCP.HttpPlug
  alias Arbor.MCP.Server.AuthInfo
  alias Boruta.Oauth.Authorization.AccessToken
  alias GoodFlows.AccountContext
  alias GoodFlows.Accounts
  alias GoodFlows.Accounts.User
  alias GoodFlows.MCP.{Authorization, Runtime, Scope}
  alias GoodFlows.Oauth
  alias GoodFlows.Oauth.TokenResource
  alias GoodFlowsWeb.MCP.Error
  alias Plug.Conn.Utils

  @impl Plug
  def init(opts), do: opts

  @impl Plug
  def call(%Plug.Conn{method: "OPTIONS"} = conn, _opts), do: dispatch(conn)
  def call(conn, _opts), do: authorize_bearer(conn)

  @doc "Resolver `Arbor.MCP.HttpPlug` calls for the per-request context of tool handlers."
  def application_context(conn), do: conn.assigns[:mcp_scope]

  @doc "The request's principal: the user's id. Called by `Arbor.MCP.HttpPlug`."
  def principal_id(conn, _request, _claims), do: scope_id(conn, :user)

  @doc "The request's tenant: the account's id. Called by `Arbor.MCP.HttpPlug`."
  def tenant_id(conn, _request, _claims), do: scope_id(conn, :account)

  defp scope_id(conn, key) do
    case conn.assigns[:mcp_scope] do
      %Scope{} = scope -> scope |> Map.fetch!(key) |> Map.fetch!(:id)
      nil -> nil
    end
  end

  defp authorize_bearer(conn) do
    resource = Oauth.account_mcp_url(conn.path_params["account_slug"])

    with {:ok, value} <- bearer_token(conn),
         {:ok, token} <- AccessToken.authorize(value: value),
         true <- TokenResource.matches_value?(value, resource),
         %User{} = user <- Accounts.get_user(token.sub) do
      authorize_member(conn, user, token, %AuthInfo{
        token: value,
        client_id: token.client && token.client.id,
        subject: token.sub,
        scopes: Authorization.granted(token.scope),
        expires_at: token.expires_at,
        audience: resource
      })
    else
      :missing ->
        Error.unauthorized(conn, "invalid_request", "A bearer access token is required.")

      _invalid ->
        Error.unauthorized(conn, "invalid_token", "The access token is invalid or expired.")
    end
  end

  defp authorize_member(conn, user, token, auth_info) do
    account = conn.assigns.mcp_account
    granted = auth_info.scopes
    request = request(conn)

    with {:member, true} <- {:member, AccountContext.full_member?(user, account)},
         :ok <- Authorization.authorize(request, granted) do
      conn
      |> assign(:raw_body, Jason.encode!(request))
      |> assign(:mcp_user, user)
      |> assign(:mcp_scope, %Scope{user: user, account: account, scopes: granted})
      |> assign(:mcp_token_client_id, token.client && token.client.id)
      |> HttpPlug.put_auth_info(auth_info)
      |> dispatch()
    else
      {:member, false} -> Error.not_found(conn)
      {:error, missing} -> Error.insufficient_scope(conn, missing, granted)
    end
  end

  # The request this conn carries, or nil when its body is empty or not JSON.
  # Plug.Parsers puts a JSON body that is not an object, such as a batch,
  # under "_json". An object there was sent that way, so it stays wrapped.
  defp request(conn) do
    case {json?(conn), conn.body_params} do
      {true, %{"_json" => value} = params} when map_size(params) == 1 and not is_map(value) ->
        value

      {true, params} when not is_struct(params) and map_size(params) > 0 ->
        params

      _no_json ->
        nil
    end
  end

  defp json?(conn) do
    with [type | _] <- get_req_header(conn, "content-type"),
         {:ok, "application", subtype, _params} <- Utils.content_type(type) do
      subtype == "json" or String.ends_with?(subtype, "+json")
    else
      _other -> false
    end
  end

  defp bearer_token(conn) do
    case get_req_header(conn, "authorization") do
      ["Bearer " <> value] when value != "" -> {:ok, String.trim(value)}
      ["bearer " <> value] when value != "" -> {:ok, String.trim(value)}
      _other -> :missing
    end
  end

  # The router matches the full path, so move it into `script_name` the way
  # `forward` would. Arbor then sees the mount root and names the endpoint
  # after this account's URL.
  defp dispatch(conn) do
    mounted = %{conn | script_name: conn.script_name ++ conn.path_info, path_info: []}
    HttpPlug.call(mounted, http_opts())
  end

  defp http_opts do
    config = Application.get_env(:good_flows, GoodFlows.MCP, [])

    case :persistent_term.get(__MODULE__, nil) do
      {^config, opts} ->
        opts

      _stale ->
        opts = build(config)
        :persistent_term.put(__MODULE__, {config, opts})
        opts
    end
  end

  defp build(config) do
    HttpPlug.init(
      runtime: Runtime,
      path: "/mcp",
      protocol_mode: :prefer_modern,
      allowed_hosts: Keyword.get(config, :allowed_hosts, :any),
      allowed_origins: Keyword.get(config, :allowed_origins, []),
      handler_opts: &__MODULE__.application_context/1,
      principal_id: &__MODULE__.principal_id/3,
      tenant_id: &__MODULE__.tenant_id/3
    )
  end
end
