defmodule GoodFlowsWeb.MCP.AuthPlug do
  @moduledoc """
  The MCP endpoint of one account: `/accounts/:account_slug/mcp`.

  Every request except a CORS preflight needs a bearer access token issued by
  this app. The token must be bound to this account's MCP URL, carry an MCP
  scope that covers the request, and belong to a user who is still a member of
  the account. Browser session cookies are never accepted.

  The request whose scope is checked is the request that runs: Arbor is given
  that request as its body, and never reads one itself. A `POST` that is not
  JSON is `415`, because its body was not parsed and so cannot be checked.

  An authorized request is handed to `Arbor.MCP.HttpPlug` with a
  `GoodFlows.MCP.Scope` as its application context. The user is the
  request's principal and the account its tenant, so MCP sessions and stored
  tasks cannot be shared between users or accounts.

  A service identity's token also needs its grant to be live
  (`GoodFlows.ServiceAccounts.Access.token_access/3`); its scopes are then
  the union of the grant's live project scopes, and the tools check each
  project on its own.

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
  alias GoodFlows.ServiceAccounts.Access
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
         %User{} = user <- Accounts.get_user(token.sub),
         {:ok, service, scopes} <- token_scopes(value, user, token, conn.assigns.mcp_account) do
      authorize_member(conn, user, token, service, %AuthInfo{
        token: value,
        client_id: token.client && token.client.id,
        subject: token.sub,
        scopes: scopes,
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

  defp token_scopes(value, user, token, account) do
    case Access.token_access(value, user, account) do
      :person -> {:ok, nil, Authorization.granted(token.scope)}
      {:ok, access} -> {:ok, access, access.scopes}
      :error -> :error
    end
  end

  defp authorize_member(conn, user, token, service, auth_info) do
    account = conn.assigns.mcp_account
    granted = auth_info.scopes

    cond do
      not AccountContext.full_member?(user, account) ->
        Error.not_found(conn)

      conn.method == "POST" and not json?(conn) ->
        Error.unsupported_media_type(conn)

      match?({:error, _missing}, authorize_request(conn, granted)) ->
        {:error, missing} = authorize_request(conn, granted)
        Error.insufficient_scope(conn, missing, granted)

      true ->
        conn
        |> assign(:mcp_user, user)
        |> assign(:mcp_scope, %Scope{
          user: user,
          account: account,
          scopes: granted,
          service: service
        })
        |> assign(:mcp_token_client_id, token.client && token.client.id)
        |> HttpPlug.put_auth_info(auth_info)
        |> put_checked_body()
        |> dispatch()
    end
  end

  defp authorize_request(%Plug.Conn{method: "POST"} = conn, granted) do
    conn |> request() |> Authorization.authorize(granted)
  end

  defp authorize_request(_conn, granted), do: Authorization.authorize(nil, granted)

  # Arbor uses `raw_body` instead of reading or rebuilding a body.
  defp put_checked_body(%Plug.Conn{method: "POST"} = conn),
    do: assign(conn, :raw_body, conn |> request() |> Jason.encode!())

  defp put_checked_body(conn), do: conn

  # `Plug.Parsers` puts JSON that is not an object, such as a batch, under `_json`.
  defp request(%Plug.Conn{body_params: %{"_json" => value} = params}) when map_size(params) == 1,
    do: value

  defp request(%Plug.Conn{body_params: params}), do: params

  # The types `Plug.Parsers.JSON` parses.
  defp json?(conn) do
    with [value | _] <- get_req_header(conn, "content-type"),
         {:ok, "application", subtype, _params} <- Utils.content_type(value) do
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
