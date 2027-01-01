defmodule GoodFlowsWeb.WebhookSetupController do
  @moduledoc """
  The private setup page of a service webhook (`GoodFlows.ServiceWebhooks`):
  the link a `register_webhook` call returns. It needs no login. Opening it
  changes nothing; its form takes the receiver's key once, in a password
  field a person or a secure fill enters. After that the page shows the
  verification ping's progress and outcome and never takes another key.

  Nothing here is cached or sent as a referrer, the request line is not
  logged (`GoodFlowsWeb.Endpoint.log_level/1`) and the token and key are
  filtered from parameter logs.
  """
  use GoodFlowsWeb, :controller

  alias GoodFlows.ServiceWebhooks

  plug :private_page

  @doc "Shows the form, the setup's progress, or why the link no longer works."
  def show(conn, %{"token" => token}) do
    case ServiceWebhooks.setup_status(token) do
      {:form, hook} -> page(conn, 200, :form, hook, nil)
      {:used, hook} -> page(conn, 200, :status, hook, nil)
      refusal -> refused(conn, refusal)
    end
  end

  @doc "Takes the receiver's key."
  def submit(conn, %{"token" => token} = params) do
    key = get_in(params, ["setup", "bearer_token"])

    case ServiceWebhooks.submit_key(token, key) do
      {:ok, hook} ->
        page(conn, 200, :status, hook, nil)

      {:error, :invalid_key} ->
        case ServiceWebhooks.setup_status(token) do
          {:form, hook} -> page(conn, 422, :form, hook, :invalid_key)
          :paused -> refused(conn, :paused)
          _other -> refused(conn, :invalid)
        end

      {:error, refusal} ->
        refused(conn, refusal)
    end
  end

  defp refused(conn, :used), do: page(conn, 409, :gone, nil, :used)
  defp refused(conn, :expired), do: page(conn, 410, :gone, nil, :expired)
  defp refused(conn, :paused), do: page(conn, 404, :gone, nil, :paused)
  defp refused(conn, _invalid), do: page(conn, 404, :gone, nil, :invalid)

  defp page(conn, status, view, hook, problem) do
    conn
    |> put_status(status)
    |> put_layout(false)
    |> put_root_layout(false)
    |> render(:page,
      view: view,
      hook: hook,
      problem: problem,
      token: conn.path_params["token"],
      max_key_bytes: ServiceWebhooks.max_key_bytes()
    )
  end

  defp private_page(conn, _opts) do
    conn
    |> put_resp_header("cache-control", "no-store")
    |> put_resp_header("referrer-policy", "no-referrer")
  end
end
