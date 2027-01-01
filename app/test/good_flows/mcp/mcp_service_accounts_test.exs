defmodule GoodFlows.MCPServiceAccountsTest do
  # A service identity over OAuth and MCP (service-accounts): consent that
  # separates the actor from the approver, calls kept inside the grant's
  # own projects, and grants that end project by project.
  use GoodFlows.MCPCase, async: false

  import Ecto.Query
  import GoodFlows.ChangeRequestFixtures, only: [create_cr: 3, cr_path: 3, post_json: 3]
  import GoodFlows.SpryFixtures, only: [project_fixture: 2]

  import GoodFlows.StoredChangeFixtures,
    only: [change_md: 2, push_stored_change: 3, qa_md: 1]

  import Phoenix.LiveViewTest

  alias GoodFlows.Accounts
  alias GoodFlows.Oauth
  alias GoodFlows.Repo
  alias GoodFlows.ServiceAccounts
  alias GoodFlows.ServiceAccounts.{Grant, GrantProject}
  alias GoodFlowsWeb.ConnCase

  setup :setup_mcp_account

  # Acme's alpha and beta; Pilot is alpha's orchestrator and beta's reader.
  setup %{user: owner, account: account} do
    alpha = project_fixture(account, %{slug: "alpha", name: "alpha"})
    beta = project_fixture(account, %{slug: "beta", name: "beta"})

    {:ok, pilot} =
      ServiceAccounts.create(owner, account, %{"name" => "Pilot", "purpose" => "Review changes"})

    assign!(owner, account, pilot, alpha, :orchestrator)
    assign!(owner, account, pilot, beta, :reader)
    {_key, sk} = api_key_fixture(Accounts.get_account_user(owner, account), %{type: :private})

    %{alpha: alpha, beta: beta, pilot: pilot, api: ConnCase.api_conn(sk)}
  end

  defp assign!(owner, account, service, project, role) do
    {:ok, review} = ServiceAccounts.review(account, service, project.id, role)

    {:ok, _review} =
      ServiceAccounts.apply_review(owner, account, service, project.id, role, review.stamp,
        confirm_replace: true
      )
  end

  defp admin!(account) do
    admin = user_fixture()
    account_user_fixture(account, admin, :admin)
    admin
  end

  defp approve(ctx, approver, projects, opts \\ []) do
    service_token_response(approver, ctx.account, ctx.pilot, projects, opts)
  end

  defp mcp(ctx, response), do: %{account: ctx.account, token: response["access_token"]}

  defp refresh(ctx, response, scope \\ nil) do
    build_conn()
    |> post("/oauth/token", %{
      "grant_type" => "refresh_token",
      "refresh_token" => response["refresh_token"],
      "client_id" => Oauth.client_id(),
      "scope" => scope,
      "resource" => Oauth.account_mcp_url(ctx.account.slug)
    })
  end

  defp slugs({:ok, %{"data" => projects}}), do: projects |> Enum.map(& &1["slug"]) |> Enum.sort()

  defp authorize_conn(user, account, scope) do
    {_verifier, challenge} = pkce_pair()

    build_conn()
    |> ConnCase.log_in_user(user)
    |> get("/oauth/authorize", %{
      "response_type" => "code",
      "client_id" => Oauth.client_id(),
      "redirect_uri" => Oauth.redirect_uri(),
      "code_challenge" => challenge,
      "code_challenge_method" => "S256",
      "scope" => scope,
      "state" => "s",
      "resource" => Oauth.account_mcp_url(account.slug)
    })
  end

  describe "consent" do
    test "starts as the person with no project chosen, and offers only each project's role",
         ctx do
      admin = admin!(ctx.account)
      # Neither an unassigned project nor an archived assigned one is offered.
      gamma = project_fixture(ctx.account, %{slug: "gamma", name: "gamma"})
      delta = project_fixture(ctx.account, %{slug: "delta", name: "delta"})
      assign!(ctx.user, ctx.account, ctx.pilot, delta, :reader)
      {:ok, _delta} = GoodFlows.Projects.archive_project(ctx.account, delta)
      scope = "mcp:read mcp:write mcp:decide mcp:policy mcp:webhooks"
      view = admin |> authorize_conn(ctx.account, scope) |> consent_view()

      assert has_element?(view, "#oauth-consent-actor-self[checked]")
      refute has_element?(view, "#oauth-consent-projects")

      view
      |> form("#oauth-consent-form", %{"consent" => %{"actor" => ctx.pilot.id}})
      |> render_change()

      refute has_element?(view, "input[name^='consent[projects]'][checked]")
      assert has_element?(view, "#oauth-consent-allow[disabled]")
      assert has_element?(view, "#oauth-consent-project-#{ctx.alpha.id}")
      assert has_element?(view, "#oauth-consent-project-#{ctx.beta.id}")
      refute has_element?(view, "#oauth-consent-project-#{gamma.id}")
      refute has_element?(view, "#oauth-consent-project-#{delta.id}")
      refute has_element?(view, "#oauth-consent-actor", "gamma")
      refute has_element?(view, "#oauth-consent-actor", "delta")

      # The reason Allow is off shows outside the review, which narrow
      # screens hide until the last step.
      assert has_element?(view, "#oauth-consent-nothing", "Choose at least one project")
      refute has_element?(view, "#oauth-consent-review #oauth-consent-nothing")

      view
      |> form("#oauth-consent-form", %{
        "consent" => %{
          "projects" => %{
            ctx.alpha.id => %{"selected" => "true"},
            ctx.beta.id => %{"selected" => "true"}
          }
        }
      })
      |> render_change()

      alpha = "consent[projects][#{ctx.alpha.id}]"
      beta = "consent[projects][#{ctx.beta.id}]"
      assert has_element?(view, "input[name='#{alpha}[mcp:read]'][checked]")
      assert has_element?(view, "input[name='#{alpha}[mcp:write]'][checked]")
      assert has_element?(view, "input[name='#{alpha}[mcp:decide]']")
      refute has_element?(view, "input[name='#{alpha}[mcp:decide]'][checked]")
      assert has_element?(view, "input[name='#{alpha}[mcp:webhooks]']")
      refute has_element?(view, "input[name='#{alpha}[mcp:webhooks]'][checked]")
      assert has_element?(view, "input[name='#{beta}[mcp:read]'][checked]")
      refute has_element?(view, "input[name='#{beta}[mcp:write]']")
      refute has_element?(view, "input[name='#{beta}[mcp:decide]']")
      refute has_element?(view, "input[name='#{beta}[mcp:webhooks]']")
      refute has_element?(view, "input[name*='mcp:policy']")

      # An empty beta blocks approval until read is back.
      view
      |> form("#oauth-consent-form", %{
        "consent" => %{
          "projects" => %{
            ctx.alpha.id => %{
              "selected" => "true",
              "mcp:read" => "true",
              "mcp:write" => "true",
              "mcp:decide" => "true"
            },
            ctx.beta.id => %{"selected" => "true", "mcp:read" => "false"}
          }
        }
      })
      |> render_change()

      assert has_element?(view, "#oauth-consent-project-#{ctx.beta.id}-empty")
      assert has_element?(view, "#oauth-consent-allow[disabled]")

      assert has_element?(view, "#oauth-consent-acting-as", "Pilot")
      assert has_element?(view, "#oauth-consent-approver", admin.email)
      assert has_element?(view, "#oauth-consent-shared", "every bot on the Grok account")
    end

    test "an orchestrator project offers no decision or webhook box the client did not ask for",
         ctx do
      admin = admin!(ctx.account)
      view = admin |> authorize_conn(ctx.account, "mcp:read mcp:write") |> consent_view()

      view
      |> form("#oauth-consent-form", %{"consent" => %{"actor" => ctx.pilot.id}})
      |> render_change()

      view
      |> form("#oauth-consent-form", %{
        "consent" => %{"projects" => %{ctx.alpha.id => %{"selected" => "true"}}}
      })
      |> render_change()

      alpha = "consent[projects][#{ctx.alpha.id}]"
      assert has_element?(view, "input[name='#{alpha}[mcp:read]'][checked]")
      assert has_element?(view, "input[name='#{alpha}[mcp:write]'][checked]")
      refute has_element?(view, "input[name='#{alpha}[mcp:decide]']")
      refute has_element?(view, "input[name='#{alpha}[mcp:webhooks]']")
    end

    test "guides narrow screens through three steps, keeping the step and the choices", ctx do
      view = ctx.user |> authorize_conn(ctx.account, "mcp:read mcp:write") |> consent_view()
      hidden_narrow = &has_element?(view, "##{&1}.max-\\[721px\\]\\:hidden")

      assert has_element?(view, "#oauth-consent[data-step='1']")
      assert has_element?(view, "#oauth-consent-step[aria-live='polite']", "Step 1 of 3")
      refute hidden_narrow.("oauth-consent-actor")
      assert hidden_narrow.("oauth-consent-permissions")
      assert hidden_narrow.("oauth-consent-review")

      choose_service(view, ctx.pilot, %{ctx.beta.id => ["mcp:read"]})
      view |> element("#oauth-consent-continue") |> render_click()
      assert has_element?(view, "#oauth-consent[data-step='2']")
      assert has_element?(view, "#oauth-consent-step", "Step 2 of 3")
      assert_push_event(view, "consent:focus", %{to: "#oauth-consent-step-2-title"})

      assert has_element?(
               view,
               "#oauth-consent-projects #oauth-consent-step-2-title[tabindex='-1']"
             )

      assert hidden_narrow.("oauth-consent-actor")
      refute hidden_narrow.("oauth-consent-projects")

      view |> element("#oauth-consent-continue") |> render_click()
      assert has_element?(view, "#oauth-consent[data-step='3']")
      assert_push_event(view, "consent:focus", %{to: "#oauth-consent-step-3-title"})

      assert has_element?(
               view,
               "#oauth-consent-review #oauth-consent-step-3-title[tabindex='-1']"
             )

      refute hidden_narrow.("oauth-consent-review")
      assert has_element?(view, "#oauth-consent-selected-#{ctx.beta.id}")
      assert has_element?(view, "#oauth-consent-allow", "Allow as Pilot")

      # Wide screens show every step side by side from the same state.
      assert has_element?(view, "#oauth-consent-form.min-\\[721px\\]\\:grid")
      view |> element("#oauth-consent-back-review") |> render_click()
      assert has_element?(view, "#oauth-consent-project-#{ctx.beta.id}-mcp-read[checked]")
    end

    test "a plain member is offered no service identity", ctx do
      member = user_fixture()
      account_user_fixture(ctx.account, member, :member)
      view = member |> authorize_conn(ctx.account, "mcp:read") |> consent_view()
      refute has_element?(view, "#oauth-consent-actor")
    end

    test "with no identity to choose, narrow screens start at permissions in two steps", ctx do
      member = user_fixture()
      account_user_fixture(ctx.account, member, :member)
      view = member |> authorize_conn(ctx.account, "mcp:read") |> consent_view()

      assert has_element?(view, "#oauth-consent[data-step='2']")
      assert has_element?(view, "#oauth-consent-step", "Step 1 of 2 · Choose permissions")
      refute has_element?(view, "#oauth-consent-back")
      assert has_element?(view, "#oauth-consent-continue.ml-auto")

      view |> element("#oauth-consent-continue") |> render_click()
      assert has_element?(view, "#oauth-consent[data-step='3']")
      assert has_element?(view, "#oauth-consent-step", "Step 2 of 2 · Review access")
      assert_push_event(view, "consent:focus", %{to: "#oauth-consent-step-3-title"})

      view |> element("#oauth-consent-back-review") |> render_click()
      assert has_element?(view, "#oauth-consent[data-step='2']")
      assert_push_event(view, "consent:focus", %{to: "#oauth-consent-step-2-title"})
      assert has_element?(view, "#oauth-consent-permissions #oauth-consent-step-2-title")

      # Back never reaches the empty identity step.
      render_click(view, "step", %{"to" => "1"})
      assert has_element?(view, "#oauth-consent[data-step='2']")
      refute_push_event(view, "consent:focus", %{})
    end

    test "issues one grant with each project's own scopes, and reports their union", ctx do
      admin = admin!(ctx.account)

      response =
        approve(ctx, admin, %{
          ctx.alpha.id => ["mcp:read", "mcp:write", "mcp:decide"],
          ctx.beta.id => ["mcp:read"]
        })

      assert response["scope"] == "mcp:read mcp:write mcp:decide"
      assert [grant] = Repo.all(Grant) |> Repo.preload(:projects)
      assert grant.approved_by_email == admin.email

      assert grant.projects |> Map.new(&{&1.project_id, &1.scopes}) == %{
               ctx.alpha.id => ["mcp:read", "mcp:write", "mcp:decide"],
               ctx.beta.id => ["mcp:read"]
             }

      # No personal consent was remembered for the service choice.
      refute Repo.get_by(GoodFlows.Oauth.Consent, user_id: admin.id)
    end

    test "a service choice replayed or carried to another person's request issues nothing", ctx do
      admin = admin!(ctx.account)
      conn = authorize_conn(admin, ctx.account, "mcp:read")
      view = consent_view(conn)
      choose_service(view, ctx.pilot, %{ctx.beta.id => ["mcp:read"]})

      {:error, {:redirect, %{to: path}}} = view |> form("#oauth-consent-form") |> render_submit()
      issued = conn |> recycle() |> get(path)
      assert code_from_redirect(issued)
      assert Repo.aggregate(Grant, :count) == 1

      # The same link again: the nonce is spent.
      assert redirected_to(issued |> recycle() |> get(path)) == "/oauth/consent"

      member = user_fixture()
      account_user_fixture(ctx.account, member, :member)
      other = authorize_conn(member, ctx.account, "mcp:read")
      assert redirected_to(other |> recycle() |> get(path)) == "/oauth/consent"
      assert Repo.aggregate(Grant, :count) == 1
    end

    test "stale authority at issuance records nothing", ctx do
      admin = admin!(ctx.account)
      conn = authorize_conn(admin, ctx.account, "mcp:read")
      view = consent_view(conn)
      choose_service(view, ctx.pilot, %{ctx.beta.id => ["mcp:read"]})
      {:error, {:redirect, %{to: path}}} = view |> form("#oauth-consent-form") |> render_submit()

      assign_review = fn -> ServiceAccounts.review(ctx.account, ctx.pilot, ctx.beta.id, nil) end
      {:ok, review} = assign_review.()

      {:ok, _} =
        ServiceAccounts.apply_review(
          ctx.user,
          ctx.account,
          ctx.pilot,
          ctx.beta.id,
          nil,
          review.stamp
        )

      assert redirected_to(conn |> recycle() |> get(path)) == "/oauth/consent"
      assert Repo.aggregate(Grant, :count) == 0

      assert Repo.one(
               from t in "oauth_tokens", where: not is_nil(t.service_grant_id), select: count()
             ) == 0
    end
  end

  describe "a service call" do
    setup ctx do
      admin = admin!(ctx.account)
      response = approve(ctx, admin, %{ctx.alpha.id => ["mcp:read", "mcp:decide"]})
      %{admin: admin, response: response}
    end

    test "survives the approver's departure with only the original scopes", ctx do
      Accounts.remove_user_from_account(ctx.account, ctx.admin)

      refreshed =
        ctx |> refresh(ctx.response, "mcp:read mcp:decide mcp:policy") |> json_response(200)

      assert refreshed["scope"] == "mcp:read mcp:decide"
      assert slugs(call_tool(mcp(ctx, refreshed), "list_projects")) == ["alpha"]
      refute Accounts.get_account_user(ctx.admin, ctx.account)
      assert [%Grant{approved_by_email: email}] = Repo.all(Grant)
      assert email == ctx.admin.email
    end

    test "reaches only its grant's projects and never the policy or REST", ctx do
      token = mcp(ctx, ctx.response)
      create_cr(ctx.api, "beta", %{})

      assert slugs(call_tool(token, "list_projects")) == ["alpha"]

      assert {:error, "The account has no project" <> _} =
               call_tool(token, "get_change_request", %{"project" => "beta", "number" => 1})

      conn =
        mcp_post(token, "tools/call", %{
          "name" => "set_review_policy",
          "arguments" => %{
            "project" => "alpha",
            "previous_version" => 1,
            "policy" => %{},
            "note" => "x"
          }
        })

      assert json_response(conn, 403)["error"] == "insufficient_scope"

      rest =
        build_conn()
        |> put_req_header("authorization", "Bearer " <> token.token)
        |> get("/api/v1/projects")

      assert rest.status == 401
    end

    test "answers within policy as itself, on the mcp channel", ctx do
      number = ready_change_request!(ctx, "alpha")
      ordinary = ask!(ctx, "alpha", number, "Keep v1?", "ordinary")
      risky = ask!(ctx, "alpha", number, "Drop the column?", "risky")
      token = mcp(ctx, ctx.response)
      args = %{"project" => "alpha", "number" => number, "answer" => "Yes"}

      assert {:ok, %{"data" => %{"state" => "answered"} = answered}} =
               call_tool(token, "answer_question", Map.put(args, "question_id", ordinary["id"]))

      assert answered["answer"]["answered_by"]["user_id"] == ctx.pilot.user_id

      assert {:error, "orchestrator_forbidden: " <> _} =
               call_tool(token, "answer_question", Map.put(args, "question_id", risky["id"]))

      [event] =
        ctx.api
        |> get("/api/v1/projects/alpha/events", %{"limit" => 200})
        |> json_response(200)
        |> Map.fetch!("data")
        |> Enum.filter(&(&1["type"] == "question_answered"))

      assert event["actor"] == %{
               "user_id" => ctx.pilot.user_id,
               "key_id" => nil,
               "channel" => "mcp"
             }
    end
  end

  describe "a grant on two projects" do
    setup ctx do
      admin = admin!(ctx.account)

      response =
        approve(ctx, admin, %{
          ctx.alpha.id => ["mcp:read", "mcp:decide"],
          ctx.beta.id => ["mcp:read"]
        })

      %{admin: admin, response: response}
    end

    test "checks each batch item against its own project", ctx do
      alpha_q = ask!(ctx, "alpha", ready_change_request!(ctx, "alpha"), "Keep v1?", "ordinary")
      gamma = project_fixture(ctx.account, %{slug: "gamma", name: "gamma"})
      assign!(ctx.user, ctx.account, ctx.pilot, gamma, :reader)
      create_cr(ctx.api, "beta", %{})

      batch =
        for {id, name, args} <- [
              {1, "answer_question",
               %{
                 "project" => "alpha",
                 "number" => 1,
                 "question_id" => alpha_q["id"],
                 "answer" => "Yes"
               }},
              {2, "answer_question",
               %{"project" => "beta", "number" => 1, "question_id" => "nope", "answer" => "Yes"}},
              {3, "get_change", %{"project" => "gamma", "change_id" => "x"}},
              {4, "list_projects", %{}}
            ] do
          %{
            "jsonrpc" => "2.0",
            "id" => id,
            "method" => "tools/call",
            "params" => %{"name" => name, "arguments" => args}
          }
        end

      token = mcp(ctx, ctx.response)
      results = batch_call(token, batch)

      refute results[1]["isError"]
      assert results[2]["isError"]
      assert hd(results[2]["content"])["text"] =~ "does not have mcp:decide on project beta"
      assert hd(results[3]["content"])["text"] =~ "no project with the given project slug"

      assert results[4]["structuredContent"]["data"] |> Enum.map(& &1["slug"]) |> Enum.sort() == [
               "alpha",
               "beta"
             ]
    end

    test "loses one project without touching the other, then ends with the last", ctx do
      [grant] = Repo.all(Grant)
      token = mcp(ctx, ctx.response)

      :ok = ServiceAccounts.remove_grant_project(ctx.user, ctx.account, grant.id, ctx.alpha.id)

      assert {:error, "The account has no project" <> _} =
               call_tool(token, "list_change_requests", %{"project" => "alpha"})

      assert {:ok, _} = call_tool(token, "list_change_requests", %{"project" => "beta"})

      refreshed =
        ctx |> refresh(ctx.response, "mcp:read mcp:write mcp:decide") |> json_response(200)

      assert refreshed["scope"] == "mcp:read"
      assert slugs(call_tool(mcp(ctx, refreshed), "list_projects")) == ["beta"]
      assert Repo.aggregate(GoodFlows.ServiceAccounts.Assignment, :count) == 2

      :ok = ServiceAccounts.remove_grant_project(ctx.user, ctx.account, grant.id, ctx.beta.id)

      assert Repo.get!(Grant, grant.id).status == :ended

      assert json_response(mcp_post(mcp(ctx, refreshed), "tools/list", %{}), 401)["error"] ==
               "invalid_token"

      assert json_response(refresh(ctx, refreshed), 400)["error"] == "invalid_grant"
    end

    test "a role change removes that project from every grant", ctx do
      {:ok, review} = ServiceAccounts.review(ctx.account, ctx.pilot, ctx.alpha.id, :reader)
      assert review.affected_connections == 1
      assert review.ending_connections == 0

      {:ok, _} =
        ServiceAccounts.apply_review(
          ctx.user,
          ctx.account,
          ctx.pilot,
          ctx.alpha.id,
          :reader,
          review.stamp
        )

      assert [%GrantProject{project_id: beta}] =
               Repo.all(from e in GrantProject, where: e.status == :active)

      assert beta == ctx.beta.id
      assert slugs(call_tool(mcp(ctx, ctx.response), "list_projects")) == ["beta"]
    end

    test "revoking the connection ends every token, refresh token and entry", ctx do
      [grant] = Repo.all(Grant)
      :ok = ServiceAccounts.revoke_grant(ctx.user, ctx.account, grant.id)

      assert json_response(mcp_post(mcp(ctx, ctx.response), "tools/list", %{}), 401)["error"] ==
               "invalid_token"

      assert json_response(refresh(ctx, ctx.response), 400)["error"] == "invalid_grant"

      entries = Repo.all(from e in GrantProject, where: e.grant_id == ^grant.id)
      assert length(entries) == 2

      for entry <- entries,
          do: assert(%{status: :removed, removed_reason: "revoked by " <> _} = entry)
    end

    test "a token of an ended grant is refused even if it was not revoked", ctx do
      [grant] = Repo.all(Grant)
      # As when a refresh stamps a token while the grant ends.
      Repo.update_all(from(g in Grant, where: g.id == ^grant.id), set: [status: :ended])

      assert json_response(mcp_post(mcp(ctx, ctx.response), "tools/list", %{}), 401)["error"] ==
               "invalid_token"

      assert json_response(refresh(ctx, ctx.response), 400)["error"] == "invalid_grant"
    end

    test "deleting its projects one by one ends it with the last", ctx do
      [grant] = Repo.all(Grant)
      token = mcp(ctx, ctx.response)

      assert :ok = GoodFlows.Projects.delete_project(ctx.account, ctx.beta)
      assert Repo.get!(Grant, grant.id).status == :active
      assert slugs(call_tool(token, "list_projects")) == ["alpha"]

      assert :ok = GoodFlows.Projects.delete_project(ctx.account, ctx.alpha)

      assert %Grant{status: :ended, ended_reason: "last project removed"} =
               Repo.get!(Grant, grant.id)

      assert json_response(mcp_post(token, "tools/list", %{}), 401)["error"] == "invalid_token"
    end

    test "a refused project delete leaves the grant's entries as they were", ctx do
      [grant] = Repo.all(Grant)
      create_cr(ctx.api, "alpha", %{})

      assert {:error, :has_change_requests} =
               GoodFlows.Projects.delete_project(ctx.account, ctx.alpha)

      assert Repo.get!(Grant, grant.id).status == :active

      assert Repo.all(from e in GrantProject, where: e.status == :active, select: e.project_id)
             |> Enum.sort() == Enum.sort([ctx.alpha.id, ctx.beta.id])

      assert slugs(call_tool(mcp(ctx, ctx.response), "list_projects")) == ["alpha", "beta"]
    end

    test "an operator ends every grant before a rollback", ctx do
      assert ServiceAccounts.end_all_grants("rollback") == 1
      assert ServiceAccounts.end_all_grants("rollback") == 0

      assert json_response(mcp_post(mcp(ctx, ctx.response), "tools/list", %{}), 401)["error"] ==
               "invalid_token"

      assert json_response(refresh(ctx, ctx.response), 400)["error"] == "invalid_grant"
      assert Repo.aggregate(from(e in GrantProject, where: e.status == :active), :count) == 0
      assert Repo.aggregate(GoodFlows.ServiceAccounts.Assignment, :count) == 2
    end

    test "suspension ends every grant, and resuming brings none back", ctx do
      {:ok, _} = ServiceAccounts.suspend(ctx.user, ctx.account, ctx.pilot)
      {:ok, _} = ServiceAccounts.resume(ctx.user, ctx.account, ctx.pilot)

      assert json_response(mcp_post(mcp(ctx, ctx.response), "tools/list", %{}), 401)["error"] ==
               "invalid_token"

      assert json_response(refresh(ctx, ctx.response), 400)["error"] == "invalid_grant"
      assert Repo.aggregate(GoodFlows.ServiceAccounts.Assignment, :count) == 2

      # The assignments allow fresh consent.
      fresh = approve(ctx, ctx.admin, %{ctx.beta.id => ["mcp:read"]})
      assert slugs(call_tool(mcp(ctx, fresh), "list_projects")) == ["beta"]
    end

    test "permanent revocation clears assignments and the orchestrator, keeping attribution",
         ctx do
      {:ok, _} = ServiceAccounts.revoke(ctx.user, ctx.account, ctx.pilot)

      assert json_response(mcp_post(mcp(ctx, ctx.response), "tools/list", %{}), 401)["error"] ==
               "invalid_token"

      assert Repo.aggregate(GoodFlows.ServiceAccounts.Assignment, :count) == 0

      policy = ctx.api |> get("/api/v1/projects/alpha/review-policy") |> json_response(200)
      refute get_in(policy, ["data", "policy", "orchestrator", "user_id"])

      assert Accounts.member_emails(ctx.account)
             |> Map.values()
             |> Enum.member?("Pilot (service account)")

      assert {:error, :invalid_status} = ServiceAccounts.resume(ctx.user, ctx.account, ctx.pilot)
    end
  end

  test "service access stays off until enabled", ctx do
    response = approve(ctx, ctx.user, %{ctx.beta.id => ["mcp:read"]})
    Application.put_env(:good_flows, :service_accounts, enabled: false)
    on_exit(fn -> Application.put_env(:good_flows, :service_accounts, enabled: true) end)

    assert json_response(mcp_post(mcp(ctx, response), "tools/list", %{}), 401)["error"] ==
             "invalid_token"

    view = ctx.user |> authorize_conn(ctx.account, "mcp:read") |> consent_view()
    refute has_element?(view, "#oauth-consent-actor")

    # The service accounts page says why a bot cannot connect.
    {:ok, page, _html} =
      build_conn()
      |> ConnCase.log_in_user(ctx.user)
      |> live("/dashboard/accounts/#{ctx.account.slug}/service-accounts")

    assert has_element?(page, "#service-accounts-disabled", "Service access is off")
    assert has_element?(page, "#new-service-account")
  end

  test "while service access is off a refresh of an active grant is told to retry", ctx do
    response = approve(ctx, ctx.user, %{ctx.beta.id => ["mcp:read"]})
    Application.put_env(:good_flows, :service_accounts, enabled: false)
    on_exit(fn -> Application.put_env(:good_flows, :service_accounts, enabled: true) end)

    assert json_response(refresh(ctx, response), 503)["error"] == "temporarily_unavailable"

    Application.put_env(:good_flows, :service_accounts, enabled: true)
    refreshed = json_response(refresh(ctx, response), 200)
    assert refreshed["scope"] == "mcp:read"
    assert slugs(call_tool(mcp(ctx, refreshed), "list_projects")) == ["beta"]
  end

  test "while service access is off a refresh of an ended grant is invalid_grant", ctx do
    response = approve(ctx, ctx.user, %{ctx.beta.id => ["mcp:read"]})
    Repo.update_all(Grant, set: [status: :ended])
    Application.put_env(:good_flows, :service_accounts, enabled: false)
    on_exit(fn -> Application.put_env(:good_flows, :service_accounts, enabled: true) end)

    assert json_response(refresh(ctx, response), 400)["error"] == "invalid_grant"
  end

  test "the service accounts page shows no notice while service access is on", ctx do
    {:ok, page, _html} =
      build_conn()
      |> ConnCase.log_in_user(ctx.user)
      |> live("/dashboard/accounts/#{ctx.account.slug}/service-accounts")

    refute has_element?(page, "#service-accounts-disabled")
  end

  ## Helpers

  defp ready_change_request!(ctx, slug) do
    id = "change-#{System.unique_integer([:positive])}"

    ctx.api
    |> push_stored_change(slug, %{
      "files" => %{
        "change.md" => change_md(id, "door: two_way\n"),
        "qa-scenarios.md" => qa_md(id)
      },
      "source" => %{"commit" => nil, "branch" => nil, "dirty" => false}
    })
    |> json_response(201)

    for to <- ["ready_for_human", "ready_for_agent"] do
      body = if to == "ready_for_agent", do: %{"to" => to, "version" => 1}, else: %{"to" => to}

      ctx.api
      |> post_json("/api/v1/projects/#{slug}/changes/#{id}/state", body)
      |> json_response(200)
    end

    create_cr(ctx.api, slug, %{"change_id" => id})["number"]
  end

  defp ask!(ctx, slug, number, question, risk) do
    ctx.api
    |> post_json(cr_path(slug, number, "/questions"), %{"question" => question, "risk" => risk})
    |> json_response(201)
    |> Map.fetch!("data")
  end

  # Sends a JSON-RPC batch over a legacy 2025-03-26 session, which batches.
  defp batch_call(mcp, batch) do
    init =
      %{
        "jsonrpc" => "2.0",
        "id" => 0,
        "method" => "initialize",
        "params" => %{
          "protocolVersion" => "2025-03-26",
          "capabilities" => %{},
          "clientInfo" => %{"name" => "test", "version" => "1"}
        }
      }

    headers = [
      {"content-type", "application/json"},
      {"accept", "application/json, text/event-stream"}
    ]

    conn = mcp_post_body(mcp, Jason.encode!(init), headers)
    [session] = get_resp_header(conn, "mcp-session-id")

    session_headers =
      headers ++ [{"mcp-session-id", session}, {"mcp-protocol-version", "2025-03-26"}]

    mcp_post_body(
      mcp,
      Jason.encode!(%{"jsonrpc" => "2.0", "method" => "notifications/initialized"}),
      session_headers
    )

    mcp
    |> mcp_post_body(Jason.encode!(batch), session_headers)
    |> response_json()
    |> Map.new(&{&1["id"], &1["result"]})
  end

  defp response_json(conn) do
    case get_resp_header(conn, "content-type") do
      ["text/event-stream" <> _] ->
        conn.resp_body
        |> String.split("\n")
        |> Enum.flat_map(fn
          "data: " <> json -> [Jason.decode!(json)]
          _ -> []
        end)
        |> List.flatten()

      _json ->
        conn.resp_body |> Jason.decode!() |> List.wrap()
    end
  end
end
