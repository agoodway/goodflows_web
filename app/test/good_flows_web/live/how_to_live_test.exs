defmodule GoodFlowsWeb.HowToLiveTest do
  use GoodFlowsWeb.ConnCase, async: true

  import GoodFlows.AccountsFixtures
  import Phoenix.LiveViewTest

  alias GoodFlows.Oauth

  setup :register_and_log_in_user

  setup %{user: user} do
    account = account_fixture(%{name: "Acme Corp"})
    account_user_fixture(account, user, :member)
    %{account: account, path: ~p"/dashboard/accounts/#{account.slug}/how-to"}
  end

  test "shows this account's MCP URL in every client's copy payload", %{
    conn: conn,
    account: account,
    path: path
  } do
    mcp_url = Oauth.account_mcp_url(account.slug)
    {:ok, view, _html} = live(conn, path)

    assert has_element?(view, ~s(#how-to-mcp-url-copy[data-copy-value="#{mcp_url}"]))

    for {id, payload} <- [
          {"amp", "amp mcp remote --personal add goodflows #{mcp_url} --auth oauth"},
          {"claude-code", "claude mcp add --transport http goodflows #{mcp_url}"},
          {"codex", "codex mcp add goodflows --url #{mcp_url}"},
          {"chatgpt", mcp_url}
        ] do
      assert has_element?(
               view,
               ~s(#how-to-client-#{id}-copy[data-copy-value="#{payload}"])
             )
    end

    for id <- ~w(codex grok-cli cursor) do
      assert has_element?(view, "#how-to-client-#{id}-guide", "Setup guide")
    end

    for id <- ~w(amp claude-code chatgpt) do
      refute has_element?(view, "#how-to-client-#{id}-guide")
    end

    assert has_element?(view, "#how-to-scope-mcp-read", "list_projects")
    assert has_element?(view, "#how-to-scope-mcp-write", "answer_review_item")
    refute has_element?(view, "#how-to-scope-mcp-read", "answer_review_item")

    for tool <- ~w(move_change answer_question approve_merge) do
      assert has_element?(view, "#how-to-scope-mcp-decide", tool)
      refute has_element?(view, "#how-to-scope-mcp-write", tool)
    end

    assert has_element?(view, "#how-to-decide-note", "mcp:decide")
    assert has_element?(view, "#how-to-decide-note", "access the client already has keeps it")

    assert has_element?(view, "#how-to-scope-mcp-policy", "set_review_policy")
    refute has_element?(view, "#how-to-scope-mcp-write", "set_review_policy")
    assert has_element?(view, "#how-to-policy-note", "mcp:policy")
    assert has_element?(view, "#how-to-policy-note", "owner or admin")

    for tool <- ~w(register_webhook list_webhooks delete_webhook) do
      assert has_element?(view, "#how-to-scope-mcp-webhooks", tool)
    end

    assert has_element?(view, "#how-to-webhooks-note", "mcp:webhooks")
    assert has_element?(view, "#how-to-webhooks-note", "service account")
    assert has_element?(view, "#how-to-webhooks-note", "setup_url")
  end

  test "links the agent and API setup to this account's keys", %{
    conn: conn,
    account: account,
    path: path
  } do
    {:ok, view, _html} = live(conn, path)

    assert has_element?(view, "#how-to-skills-copy[data-copy-value='goodflows skills install']")
    assert has_element?(view, "#how-to-env", "GOODFLOWS_API_KEY")

    assert has_element?(
             view,
             ~s(#how-to-api-keys[href="/dashboard/accounts/#{account.slug}/api-keys"])
           )

    assert has_element?(view, ~s(#how-to-api a[href="/api/v1/docs"]))

    assert has_element?(
             view,
             ~s(.nav-item.active[href="/dashboard/accounts/#{account.slug}/how-to"])
           )
  end

  test "offers nothing to submit or trigger on the server", %{conn: conn, path: path} do
    {:ok, view, _html} = live(conn, path)

    for selector <- ~w(form input textarea select [phx-click] [phx-submit] [phx-change]) do
      refute has_element?(view, "#how-to #{selector}")
    end
  end

  test "redirects non-members", %{conn: conn} do
    other = account_fixture()

    assert {:error, {:redirect, %{to: "/dashboard"}}} =
             live(conn, ~p"/dashboard/accounts/#{other.slug}/how-to")
  end
end
