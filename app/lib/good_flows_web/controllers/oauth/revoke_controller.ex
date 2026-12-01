defmodule GoodFlowsWeb.Oauth.RevokeController do
  @moduledoc """
  OAuth token revocation endpoint.
  """

  @behaviour Boruta.Oauth.RevokeApplication

  use GoodFlowsWeb, :controller

  alias Boruta.Oauth.Error

  @doc "OAuth implementation module (overridable in tests)."
  def oauth_module, do: Application.get_env(:good_flows, :oauth_module, Boruta.Oauth)

  @doc "Revokes an access or refresh token."
  def revoke(%Plug.Conn{} = conn, _params) do
    conn |> oauth_module().revoke(__MODULE__)
  end

  @impl Boruta.Oauth.RevokeApplication
  def revoke_success(%Plug.Conn{} = conn) do
    send_resp(conn, 200, "")
  end

  @impl Boruta.Oauth.RevokeApplication
  def revoke_error(conn, %Error{status: status, error: error, error_description: description}) do
    conn
    |> put_status(status)
    |> json(%{"error" => error, "error_description" => description})
  end
end
