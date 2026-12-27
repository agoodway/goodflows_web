defmodule GoodFlowsWeb.FormerSlug do
  @moduledoc "Redirects a public or dashboard URL that names an account by a former slug."

  import Plug.Conn

  alias GoodFlows.Accounts.Account

  @doc "Sends the request to the same path and query under the account's current slug."
  @spec redirect(Plug.Conn.t(), Account.t(), 301 | 302) :: Plug.Conn.t()
  def redirect(conn, %Account{slug: slug}, status) do
    path = "/" <> Enum.join(rename(conn.path_info, slug), "/")
    query = if conn.query_string == "", do: "", else: "?" <> conn.query_string

    # A relative location keeps the host, and with it the session cookie.
    # Phoenix's redirect/2 raises on some paths a visitor can request.
    conn |> put_resp_header("location", path <> query) |> send_resp(status, "")
  end

  defp rename(["p", _former | rest], slug), do: ["p", slug | rest]

  defp rename(["dashboard", "accounts", _former | rest], slug),
    do: ["dashboard", "accounts", slug | rest]
end
