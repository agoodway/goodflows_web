defmodule GoodFlowsWeb.Oauth.TokenController do
  @moduledoc """
  OAuth token endpoint (authorization-code + PKCE and refresh).

  A refreshed token keeps the scopes the member granted: they can differ
  from the ones the client asked for, so a `scope` in the refresh is ignored.

  Parameters come from the request body only. Boruta would also take them from
  an unsigned JWT in `request` or behind `request_uri`, so those are dropped:
  the request checked here has to be the one Boruta runs.

  A code or refresh token of a service grant works only while the grant is
  live, checked under a lock on the grant so a revocation or a removed
  project cannot race it. Its new token is stamped with the grant, and its
  `scope` is the union of the grant's live project scopes: a summary, not
  authority (`GoodFlows.ServiceAccounts.Access`).
  """

  @behaviour Boruta.Oauth.TokenApplication

  use GoodFlowsWeb, :controller

  alias Boruta.Oauth.Error
  alias Boruta.Oauth.TokenResponse
  alias GoodFlows.Accounts
  alias GoodFlows.Accounts.User
  alias GoodFlows.Oauth
  alias GoodFlows.Oauth.TokenResource
  alias GoodFlows.Repo
  alias GoodFlows.ServiceAccounts.Access

  @doc "OAuth implementation module (overridable in tests)."
  def oauth_module, do: Application.get_env(:good_flows, :oauth_module, Boruta.Oauth)

  @doc "Exchanges an authorization code or refresh token."
  def token(%Plug.Conn{} = conn, _params) do
    conn =
      conn
      |> keep_body_params()
      |> Oauth.bind_stored_client()
      |> Oauth.canonicalize_redirect_uri()

    resource = Oauth.request_param(conn, "resource")

    cond do
      conn.assigns[:oauth_invalid_client] ->
        token_error(conn, %Error{
          status: :unauthorized,
          error: :invalid_client,
          error_description: "client_id is invalid"
        })

      bound_resource?(conn, resource) ->
        exchange_token(conn)

      true ->
        token_error(conn, %Error{
          status: :bad_request,
          error: :invalid_target,
          error_description: "resource does not match this authorization server"
        })
    end
  end

  defp keep_body_params(%{body_params: params} = conn) do
    params = Map.drop(params, ["request", "request_uri"])
    %{conn | params: params, query_params: %{}, body_params: params}
  end

  defp exchange_token(conn) do
    if Oauth.request_param(conn, "grant_type") == "refresh_token" do
      conn |> ignore_scope() |> rotate_refresh()
    else
      exchange_code(conn)
    end
  end

  defp exchange_code(conn) do
    case source_grant(conn) do
      nil ->
        oauth_module().token(conn, __MODULE__)

      grant_id ->
        conn
        |> with_live_grant(grant_id, fn conn -> oauth_module().token(conn, __MODULE__) end)
        |> case do
          {:ok, result_conn} -> result_conn
          {:error, result_conn} -> result_conn
        end
    end
  end

  # The service grant of the code or refresh token being exchanged, or nil.
  defp source_grant(conn) do
    row =
      case Oauth.request_param(conn, "grant_type") do
        "refresh_token" ->
          TokenResource.get_by_refresh_token(Oauth.request_param(conn, "refresh_token"))

        _code ->
          TokenResource.get_by_value(Oauth.request_param(conn, "code"))
      end

    TokenResource.service_grant_id(row)
  end

  # Runs the exchange while holding the grant, with the grant's live
  # scopes as the request's, and rolls it back when it fails.
  defp with_live_grant(conn, grant_id, exchange) do
    Repo.transaction(fn ->
      case Access.lock_for_refresh(grant_id) do
        {:ok, scopes} ->
          conn
          |> Oauth.put_scopes(scopes)
          |> Plug.Conn.assign(:service_grant, {grant_id, scopes})
          |> exchange.()
          |> keep_success()

        refused ->
          Repo.rollback(refused_grant(conn, refused, Oauth.request_param(conn, "grant_type")))
      end
    end)
  end

  # A refresh of an active grant while service access is off: the client
  # keeps its refresh token and retries once access is back on.
  defp refused_grant(conn, :unavailable, "refresh_token") do
    token_error(conn, %Error{
      status: :service_unavailable,
      error: :temporarily_unavailable,
      error_description: "service access is off for now; retry this refresh later"
    })
  end

  defp refused_grant(conn, _refused, _grant_type), do: ended_grant(conn)

  defp keep_success(result_conn) do
    if is_integer(result_conn.status) and result_conn.status >= 400,
      do: Repo.rollback(result_conn),
      else: result_conn
  end

  defp ended_grant(conn) do
    token_error(conn, %Error{
      status: :bad_request,
      error: :invalid_grant,
      error_description: "the connection has ended; an owner or admin can approve a new one"
    })
  end

  defp ignore_scope(%{body_params: params} = conn),
    do: %{conn | body_params: Map.delete(params, "scope")}

  defp rotate_refresh(conn) do
    case Repo.transaction(fn -> token_inside_transaction(conn) end) do
      {:ok, result_conn} -> result_conn
      {:error, result_conn} -> result_conn
    end
  end

  defp token_inside_transaction(conn) do
    case TokenResource.claim_unrevoked_refresh(Oauth.request_param(conn, "refresh_token")) do
      :ok -> exchange_claimed_refresh(conn)
      :error -> Repo.rollback(invalid_refresh(conn))
    end
  end

  defp exchange_claimed_refresh(conn) do
    result_conn =
      case source_grant(conn) do
        nil ->
          oauth_module().token(conn, __MODULE__)

        grant_id ->
          case with_live_grant(conn, grant_id, &oauth_module().token(&1, __MODULE__)) do
            {:ok, result_conn} -> result_conn
            {:error, result_conn} -> Repo.rollback(result_conn)
          end
      end

    if is_integer(result_conn.status) and result_conn.status >= 400 do
      Repo.rollback(result_conn)
    else
      result_conn
    end
  end

  defp invalid_refresh(conn) do
    token_error(conn, %Error{
      status: :bad_request,
      error: :invalid_grant,
      error_description: "refresh token is invalid, expired, or revoked"
    })
  end

  @doc "CORS preflight for the token endpoint."
  def options(conn, _params) do
    send_resp(conn, 200, "")
  end

  @impl Boruta.Oauth.TokenApplication
  def token_success(conn, %TokenResponse{} = response) do
    resource = Oauth.request_param(conn, "resource")

    with :ok <- TokenResource.stamp_value(response.access_token, resource),
         :ok <- stamp_grant(conn, response),
         :ok <- require_complete_owner(response) do
      render_token(conn, response)
    else
      :incomplete ->
        reject_issued_token(conn, response, :invalid_grant, "resource owner no longer exists")

      :error ->
        reject_issued_token(
          conn,
          response,
          :invalid_target,
          "resource does not match this authorization server"
        )
    end
  end

  defp stamp_grant(conn, response) do
    case conn.assigns[:service_grant] do
      {grant_id, scopes} -> TokenResource.stamp_grant(response.access_token, grant_id, scopes)
      nil -> :ok
    end
  end

  @impl Boruta.Oauth.TokenApplication
  def token_error(conn, %Error{status: status, error: error, error_description: description}) do
    conn
    |> put_status(status)
    |> json(%{"error" => error, "error_description" => description})
  end

  defp bound_resource?(conn, resource) do
    Oauth.valid_resource?(resource) and stored_resource_matches?(conn, resource)
  end

  defp stored_resource_matches?(conn, resource) do
    case Oauth.request_param(conn, "grant_type") do
      "authorization_code" ->
        TokenResource.matches_value?(Oauth.request_param(conn, "code"), resource)

      "refresh_token" ->
        TokenResource.matches_refresh?(Oauth.request_param(conn, "refresh_token"), resource)

      _ ->
        false
    end
  end

  defp require_complete_owner(%TokenResponse{token: %{sub: sub}}) do
    if match?(%User{}, Accounts.get_user(sub)), do: :ok, else: :incomplete
  end

  defp require_complete_owner(_), do: :incomplete

  defp reject_issued_token(conn, response, error, description) do
    TokenResource.delete_by_value(response.access_token)

    token_error(conn, %Error{
      status: :bad_request,
      error: error,
      error_description: description
    })
  end

  defp render_token(conn, response) do
    body =
      %{
        "token_type" => response.token_type,
        "access_token" => response.access_token,
        "expires_in" => response.expires_in,
        "refresh_token" => response.refresh_token,
        "id_token" => response.id_token,
        "scope" => reported_scope(conn, response)
      }
      |> Enum.reject(fn {_key, value} -> is_nil(value) end)
      |> Map.new()

    conn
    |> put_resp_header("pragma", "no-cache")
    |> put_resp_header("cache-control", "no-store")
    |> json(body)
  end

  defp reported_scope(conn, response) do
    case conn.assigns[:service_grant] do
      {_grant_id, scopes} -> Enum.join(scopes, " ")
      nil -> token_scope(response)
    end
  end

  defp token_scope(%{token: %{scope: scope}}) when is_binary(scope) and scope != "", do: scope
  defp token_scope(_), do: nil
end
