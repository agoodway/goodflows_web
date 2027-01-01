defmodule GoodFlowsWeb.Oauth.AuthorizeController do
  @moduledoc """
  Authorization-code + PKCE authorize endpoint. Requires login, then consent
  for every request: a code is issued only when the browser returns with the
  `GoodFlowsWeb.Oauth.ConsentChoice` made on the screen, and it carries the
  scopes of that choice instead of the ones in the query.

  A choice to connect a service identity is issued to that identity, not to
  the signed-in person, and only after `GoodFlows.ServiceAccounts.Access`
  checked it again and recorded the grant; the code is stamped with the
  grant. The grant and the code are written in one transaction, so a
  refused request leaves neither.
  """

  @behaviour Boruta.Oauth.AuthorizeApplication

  use GoodFlowsWeb, :controller

  alias Boruta.Oauth.AuthorizeResponse
  alias Boruta.Oauth.Error
  alias GoodFlows.AccountContext
  alias GoodFlows.Oauth
  alias GoodFlows.Oauth.ResourceOwners
  alias GoodFlows.Oauth.TokenResource
  alias GoodFlows.Repo
  alias GoodFlows.ServiceAccounts.Access
  alias GoodFlowsWeb.Oauth.ConsentChoice

  @stale_choice "The service account's access changed while you chose. Nothing was connected. Review the request again."

  @doc "OAuth implementation module (overridable in tests)."
  def oauth_module, do: Application.get_env(:good_flows, :oauth_module, Boruta.Oauth)

  @doc "Starts the authorization-code + PKCE flow."
  def authorize(%Plug.Conn{} = conn, _params) do
    conn
    |> Oauth.bind_resolved_client()
    |> Oauth.canonicalize_redirect_uri()
    |> Oauth.canonicalize_scope()
    |> authorize_logged_in(conn.assigns.current_scope.user)
  end

  defp authorize_logged_in(conn, user) do
    cond do
      conn.assigns[:oauth_invalid_scope] ->
        invalid_scope(conn)

      missing_client_id?(conn) ->
        invalid_request(conn, "client_id is required")

      conn.assigns[:oauth_invalid_client] ->
        invalid_client(conn)

      true ->
        authorize_logged_in_params(conn, user)
    end
  end

  defp missing_client_id?(conn) do
    id = Oauth.request_param(conn, "client_id")
    not is_binary(id) or id == ""
  end

  defp authorize_logged_in_params(conn, user) do
    cond do
      conn.query_params["response_type"] != "code" ->
        invalid_request(conn, "response_type must be code")

      conn.query_params["code_challenge_method"] != "S256" ->
        invalid_request(conn, "code_challenge_method must be S256")

      not matching_redirect?(conn) ->
        invalid_request(conn, "redirect_uri does not match the registered client")

      true ->
        authorize_resource(conn, user)
    end
  end

  defp authorize_resource(conn, user) do
    case Oauth.fetch_account_resource(conn.query_params["resource"]) do
      {:ok, account} ->
        authorize_membership(conn, user, account)

      :error ->
        invalid_target(conn)
    end
  end

  defp authorize_membership(conn, user, account) do
    resource_owner = ResourceOwners.to_resource_owner(user)

    cond do
      not AccountContext.full_member?(user, account) ->
        invalid_target(conn)

      requested_scopes(conn) == [] ->
        invalid_scope(conn)

      true ->
        authorize_consent(conn, user, account, resource_owner)
    end
  end

  defp authorize_consent(conn, user, account, resource_owner) do
    nonce = get_session(conn, :oauth_consent_nonce)

    case ConsentChoice.verify(conn.query_params["consent_ok"], nonce) do
      {:ok, scopes, nil} ->
        conn |> Oauth.put_scopes(scopes) |> oauth_module().authorize(resource_owner, __MODULE__)

      {:ok, _scopes, binding} ->
        authorize_service(conn, user, account, resource_owner, binding)

      :error ->
        ask_again(conn, resource_owner)
    end
  end

  defp ask_again(conn, resource_owner) do
    conn |> restore_asked_scope() |> oauth_module().preauthorize(resource_owner, __MODULE__)
  end

  # The choice must be for this very request and person; the grant is
  # checked again and recorded with the code, or neither is.
  defp authorize_service(conn, user, account, resource_owner, binding) do
    if binding["user_id"] == user.id and binding["client_id"] == conn.assigns.oauth_client.id and
         binding["resource"] == conn.query_params["resource"] do
      conn
      |> issue_service_code(user, account, binding)
      |> case do
        {:ok, issued} -> issued
        {:error, :stale} -> conn |> put_flash(:error, @stale_choice) |> ask_again(resource_owner)
        {:error, refused} -> refused
      end
    else
      ask_again(conn, resource_owner)
    end
  end

  defp issue_service_code(conn, user, account, binding) do
    resource = conn.query_params["resource"]
    client = conn.assigns.oauth_client

    Repo.transaction(fn ->
      with {:ok, grant, service_user, scopes} <-
             Access.issue_grant(user, account, client, resource, asked_scopes(conn), binding) do
        conn
        |> Oauth.put_scopes(scopes)
        |> assign(:service_grant, {grant.id, scopes})
        |> oauth_module().authorize(ResourceOwners.to_resource_owner(service_user), __MODULE__)
        |> keep_issued()
      else
        {:error, _reason} -> Repo.rollback(:stale)
      end
    end)
  end

  defp keep_issued(issued),
    do: if(issued.assigns[:service_code_issued], do: issued, else: Repo.rollback(issued))

  # What the client asked for on the screen the choice was made on.
  defp asked_scopes(conn) do
    case ConsentChoice.asked(conn.query_params["consent_ok"]) do
      {:ok, scopes} -> scopes
      :error -> []
    end
  end

  # The way back from the consent screen names the scopes the member allowed.
  # When it is refused, such as a link reopened from the browser's history,
  # the screen is for what the client asked for, not for that choice.
  defp restore_asked_scope(conn) do
    case ConsentChoice.asked(conn.query_params["consent_ok"]) do
      {:ok, scopes} -> Oauth.put_scopes(conn, scopes)
      :error -> conn
    end
  end

  @impl Boruta.Oauth.AuthorizeApplication
  def authorize_success(conn, %AuthorizeResponse{} = response) do
    resource = conn.query_params["resource"]

    case stamp_code(conn, response.code, resource) do
      :ok ->
        url =
          response
          |> AuthorizeResponse.redirect_to_url()
          |> Oauth.restore_redirect_url(conn.assigns[:oauth_original_redirect_uri])

        conn
        |> Plug.Conn.delete_session(:oauth_consent_nonce)
        |> assign(:service_code_issued, conn.assigns[:service_grant] != nil)
        |> return_to_client(url)

      :error ->
        TokenResource.delete_by_value(response.code)
        invalid_request(conn, "failed to bind authorization code to resource")
    end
  end

  defp stamp_code(conn, code, resource) do
    with :ok <- TokenResource.stamp_value(code, resource) do
      case conn.assigns[:service_grant] do
        {grant_id, scopes} -> TokenResource.stamp_grant(code, grant_id, scopes)
        nil -> :ok
      end
    end
  end

  @impl Boruta.Oauth.AuthorizeApplication
  def authorize_error(%Plug.Conn{} = conn, %Error{status: :unauthorized}) do
    conn
    |> put_session(:user_return_to, current_path(conn))
    |> redirect(to: ~p"/users/log-in")
  end

  def authorize_error(conn, %Error{format: format} = error) when not is_nil(format) do
    url =
      error
      |> Error.redirect_to_url()
      |> Oauth.restore_redirect_url(conn.assigns[:oauth_original_redirect_uri])

    return_to_client(conn, url)
  end

  def authorize_error(conn, %Error{status: status, error: error, error_description: description}) do
    # Plain text: these errors cannot be sent back to the client's redirect
    # URI, and the description can echo request input.
    conn
    |> put_status(status)
    |> text("#{error}: #{description}")
  end

  @impl Boruta.Oauth.AuthorizeApplication
  def preauthorize_success(conn, _response) do
    conn
    |> put_session(
      :oauth_authorize_params,
      Map.take(conn.query_params, Oauth.authorize_param_keys())
    )
    |> put_session(
      :oauth_original_redirect_uri,
      conn.assigns[:oauth_original_redirect_uri]
    )
    |> put_session(:oauth_identity_basis, conn.assigns[:oauth_identity_basis])
    |> put_session(:oauth_consent_nonce, consent_nonce())
    |> redirect(to: ~p"/oauth/consent")
  end

  @impl Boruta.Oauth.AuthorizeApplication
  def preauthorize_error(conn, error), do: authorize_error(conn, error)

  # See GoodFlowsWeb.Oauth.AuthorizeHTML for why this is a page and not a 302.
  defp return_to_client(conn, url) do
    conn
    |> put_resp_header("cache-control", "no-store")
    |> put_root_layout(false)
    |> put_layout(false)
    |> put_view(html: GoodFlowsWeb.Oauth.AuthorizeHTML)
    |> render(:redirect, url: url)
  end

  defp matching_redirect?(conn) do
    client = conn.assigns[:oauth_client]

    requested =
      conn.assigns[:oauth_original_redirect_uri] || Oauth.request_param(conn, "redirect_uri")

    is_struct(client, Boruta.Ecto.Client) and Oauth.redirect_matches_client?(client, requested)
  end

  defp consent_nonce do
    16 |> :crypto.strong_rand_bytes() |> Base.url_encode64(padding: false)
  end

  defp requested_scopes(conn) do
    Oauth.requested_scopes(conn.query_params["scope"])
  end

  defp invalid_scope(conn) do
    authorize_error(conn, %Error{
      status: :bad_request,
      error: :invalid_scope,
      error_description: "requested scope is invalid"
    })
  end

  defp invalid_client(conn) do
    authorize_error(conn, %Error{
      status: :bad_request,
      error: :invalid_client,
      error_description: "client_id is invalid"
    })
  end

  defp invalid_request(conn, description) do
    authorize_error(conn, %Error{
      status: :bad_request,
      error: :invalid_request,
      error_description: description
    })
  end

  defp invalid_target(conn) do
    authorize_error(conn, %Error{
      status: :bad_request,
      error: :invalid_target,
      error_description: "resource does not match this authorization server"
    })
  end
end
