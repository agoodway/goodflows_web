defmodule GoodFlowsWeb.MCP.Error do
  @moduledoc "JSON error responses for the MCP transport."

  import Plug.Conn

  alias GoodFlows.MCP.Authorization
  alias GoodFlows.Oauth

  @doc """
  HTTP 401 JSON body with an account-specific WWW-Authenticate challenge,
  which names the scopes to sign in with.
  """
  @spec unauthorized(Plug.Conn.t(), String.t(), String.t()) :: Plug.Conn.t()
  def unauthorized(conn, error, description) do
    send_auth_error(conn, 401, error, description, scope: Oauth.default_scopes())
  end

  @doc "HTTP 403 JSON body with an account-specific WWW-Authenticate challenge."
  @spec forbidden(Plug.Conn.t(), String.t(), String.t(), keyword()) :: Plug.Conn.t()
  def forbidden(conn, error, description, opts \\ []) do
    send_auth_error(conn, 403, error, description, opts)
  end

  @doc "Generic JSON HTTP 404 that does not disclose account data."
  @spec not_found(Plug.Conn.t()) :: Plug.Conn.t()
  def not_found(conn), do: send_error(conn, 404, "not_found", "Not found")

  @doc "JSON HTTP 415 for a request body that is not JSON."
  @spec unsupported_media_type(Plug.Conn.t()) :: Plug.Conn.t()
  def unsupported_media_type(conn) do
    send_error(conn, 415, "unsupported_media_type", "Content-Type must be application/json.")
  end

  @doc "Echo an allowed request Origin on MCP error responses."
  @spec put_cors_origin(Plug.Conn.t()) :: Plug.Conn.t()
  def put_cors_origin(conn) do
    case List.first(get_req_header(conn, "origin")) do
      origin when is_binary(origin) ->
        if allowed_origin?(origin) do
          put_resp_header(conn, "access-control-allow-origin", origin)
        else
          conn
        end

      _missing ->
        conn
    end
  end

  defp allowed_origin?(origin) do
    allowed =
      :good_flows
      |> Application.get_env(GoodFlows.MCP, [])
      |> Keyword.get(:allowed_origins, [])

    allowed == :any or origin in allowed
  end

  defp send_auth_error(conn, status, error, description, opts) do
    conn
    |> put_resp_header("www-authenticate", www_authenticate(conn, error, description, opts))
    |> send_error(status, error, description)
  end

  defp send_error(conn, status, error, description) do
    conn
    |> put_cors_origin()
    |> put_resp_header("vary", "Origin")
    |> put_resp_content_type("application/json")
    |> send_resp(status, Jason.encode!(%{error: error, error_description: description}))
    |> halt()
  end

  defp www_authenticate(conn, error, description, opts) do
    slug = conn.path_params["account_slug"]
    metadata = Oauth.protected_resource_metadata_url(slug)

    [
      ~s(Bearer realm="good_flows"),
      ~s(error="#{error}"),
      ~s(error_description="#{description}"),
      ~s(resource_metadata="#{metadata}")
    ]
    |> maybe_scope_param(opts[:scope])
    |> Enum.join(", ")
  end

  defp maybe_scope_param(parts, scope) when is_binary(scope) and scope != "" do
    parts ++ [~s(scope="#{scope}")]
  end

  defp maybe_scope_param(parts, scopes) when is_list(scopes) and scopes != [] do
    maybe_scope_param(parts, Enum.join(scopes, " "))
  end

  defp maybe_scope_param(parts, _), do: parts

  @doc """
  HTTP 403 insufficient_scope for a token without the `missing` scopes. The
  challenge also names the MCP scopes the token has (`granted`), because some
  clients then ask for exactly the scopes it names. The description says how
  to get the missing ones, for a client that shows it to its member instead.
  """
  @spec insufficient_scope(Plug.Conn.t(), [String.t()], [String.t()]) :: Plug.Conn.t()
  def insufficient_scope(conn, missing, granted) do
    forbidden(
      conn,
      "insufficient_scope",
      "The access token is missing the #{Enum.join(missing, " ")} scope. " <> next_step(missing),
      scope: Enum.filter(Authorization.scopes(), &(&1 in missing or &1 in granted))
    )
  end

  # mcp:webhooks has no box for a person: an owner or admin ticks it for
  # an orchestrator project when connecting a service account.
  defp next_step(["mcp:webhooks"]) do
    "Only a service account connection can hold mcp:webhooks: an owner or admin connects " <>
      "the client as the service account and ticks Manage its own webhooks for each " <>
      "project where it is the orchestrator."
  end

  defp next_step(missing) do
    case Enum.filter(Oauth.choice_scopes() -- ["mcp:webhooks"], &(&1 in missing)) do
      [] ->
        "Sign in again with the scopes this challenge names, and allow the client."

      choices ->
        scopes = if missing -- choices != [], do: " with the scopes this challenge names"

        "Sign in again#{scopes} and tick the box for #{Enum.join(choices, " and the box for ")} " <>
          "on the page where you allow the client."
    end
  end
end
