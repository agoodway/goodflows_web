defmodule GoodFlowsWeb.Oauth.MetadataController do
  @moduledoc """
  RFC 9728 protected-resource metadata and RFC 8414 authorization-server metadata.
  """

  use GoodFlowsWeb, :controller

  alias GoodFlows.AccountContext
  alias GoodFlows.Oauth

  @doc "RFC 9728 protected-resource metadata for an active account slug."
  def protected_resource(conn, %{"account_slug" => slug}) do
    with_active_account(conn, slug, fn account ->
      json(conn, Oauth.protected_resource_metadata(account.slug))
    end)
  end

  @doc "RFC 8414 authorization-server metadata, optionally scoped to an active account slug."
  def authorization_server(conn, %{"account_slug" => slug}) do
    with_active_account(conn, slug, fn _account ->
      json(conn, Oauth.authorization_server_metadata())
    end)
  end

  def authorization_server(conn, _params) do
    json(conn, Oauth.authorization_server_metadata())
  end

  @doc "CORS preflight for metadata documents."
  def options(conn, _params) do
    send_resp(conn, 200, "")
  end

  defp with_active_account(conn, slug, fun) do
    case AccountContext.get_active_account_by_slug(slug) do
      {:ok, account} ->
        fun.(account)

      {:error, :not_found} ->
        conn
        |> put_status(:not_found)
        |> json(%{"error" => "not_found", "error_description" => "Not found"})
    end
  end
end
