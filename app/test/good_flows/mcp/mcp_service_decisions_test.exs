defmodule GoodFlows.MCPServiceDecisionsTest do
  # Orchestrator decisions with service identities (orchestrator-decisions):
  # a handoff keeps the recorded merge approval under its first author and
  # the review page says when it no longer counts, and personal consent
  # never lists or grants mcp:webhooks.
  use GoodFlows.MCPCase, async: false

  import GoodFlows.ChangeRequestFixtures,
    only: [create_cr: 3, cr_path: 3, post_json: 3, put_json: 3]

  import GoodFlows.SpryFixtures, only: [project_fixture: 2]

  import GoodFlows.StoredChangeFixtures,
    only: [change_md: 2, push_stored_change: 3, qa_md: 1]

  import Phoenix.LiveViewTest

  alias GoodFlows.Accounts
  alias GoodFlows.OrchestratorDecisions.{MergeApproval, Question}
  alias GoodFlows.Repo
  alias GoodFlows.ServiceAccounts
  alias GoodFlowsWeb.ConnCase

  setup :setup_mcp_account

  # Acme's alpha and beta; Pilot is alpha's orchestrator and beta's reader,
  # with one grant covering both. Scout has no access yet.
  setup %{user: owner, account: account} do
    alpha = project_fixture(account, %{slug: "alpha", name: "alpha"})
    beta = project_fixture(account, %{slug: "beta", name: "beta"})
    {:ok, pilot} = ServiceAccounts.create(owner, account, %{"name" => "Pilot"})
    {:ok, scout} = ServiceAccounts.create(owner, account, %{"name" => "Scout"})
    assign!(owner, account, pilot, alpha, :orchestrator)
    assign!(owner, account, pilot, beta, :reader)

    admin = user_fixture()
    account_user_fixture(account, admin, :admin)

    response =
      service_token_response(admin, account, pilot, %{
        alpha.id => ["mcp:read", "mcp:decide"],
        beta.id => ["mcp:read"]
      })

    {_key, sk} = api_key_fixture(Accounts.get_account_user(owner, account), %{type: :private})

    %{
      alpha: alpha,
      beta: beta,
      pilot: pilot,
      scout: scout,
      admin: admin,
      api: ConnCase.api_conn(sk),
      pilot_mcp: %{account: account, token: response["access_token"]}
    }
  end

  describe "a handoff" do
    setup ctx do
      number = ready_change_request!(ctx, "alpha")
      question = ask!(ctx, number)
      args = %{"project" => "alpha", "number" => number}

      {:ok, _} =
        call_tool(
          ctx.pilot_mcp,
          "answer_question",
          Map.merge(args, %{"question_id" => question["id"], "answer" => "Yes"})
        )

      {:ok, %{"data" => approval}} =
        call_tool(ctx.pilot_mcp, "approve_merge", Map.put(args, "note", "Ship it"))

      %{number: number, question: question, args: args, approval: approval}
    end

    test "keeps the first approval under Pilot; the successor neither overwrites nor inherits it",
         ctx do
      page = open_page(ctx, ctx.number)
      assert has_element?(page, "#merge-approval", "Pilot (service account)")
      refute has_element?(page, "#merge-approval-lapsed")

      hand_to!(ctx, ctx.scout)

      scout =
        service_token_response(ctx.admin, ctx.account, ctx.scout, %{
          ctx.alpha.id => ["mcp:read", "mcp:decide"]
        })

      scout_mcp = %{account: ctx.account, token: scout["access_token"]}

      assert {:error, refused} =
               call_tool(scout_mcp, "approve_merge", Map.put(ctx.args, "note", "Mine now"))

      assert refused =~ "Pilot (service account)"
      assert refused =~ "a person's merge approval"

      assert [%MergeApproval{note: "Ship it"} = stored] = Repo.all(MergeApproval)
      assert Repo.preload(stored, :account_user).account_user.user_id == ctx.pilot.user_id
      assert approval!(ctx, ctx.number) == ctx.approval
      assert length(events(ctx, "merge_approved")) == 1

      answered =
        Repo.get!(Question, ctx.question["id"]) |> Repo.preload(:answered_by_account_user)

      assert answered.answer == "Yes"
      assert answered.answered_by_account_user.user_id == ctx.pilot.user_id

      page = open_page(ctx, ctx.number)
      assert has_element?(page, "#merge-approval", "Merge approved by the orchestrator, Pilot")
      assert has_element?(page, "#merge-approval-lapsed", "Pilot (service account)")
      assert has_element?(page, "#merge-approval-lapsed", "no longer the project's orchestrator")
      assert has_element?(page, "#merge-approval-lapsed", "a person's merge approval")
    end

    test "says so when the merge limit no longer allows the approval", ctx do
      current = current!(ctx, "alpha")
      policy = put_in(current["policy"], ["orchestrator", "merge"], "none")
      ctx |> put_policy("alpha", current["version"], policy) |> json_response(201)

      page = open_page(ctx, ctx.number)
      assert has_element?(page, "#merge-approval-lapsed", "orchestrator.merge")
      assert has_element?(page, "#merge-approval-lapsed", "a person's merge approval")
      assert [%MergeApproval{}] = Repo.all(MergeApproval)

      # The same author's retry still gets its approval back.
      assert {:ok, %{"data" => returned}} =
               call_tool(ctx.pilot_mcp, "approve_merge", Map.put(ctx.args, "note", "Again"))

      assert returned == ctx.approval
    end

    test "REST refuses a successor's approval and names the first author", ctx do
      member = user_fixture()
      account_user_fixture(ctx.account, member, :member)
      current = current!(ctx, "alpha")
      policy = put_in(current["policy"], ["orchestrator", "user_id"], member.id)
      ctx |> put_policy("alpha", current["version"], policy) |> json_response(201)

      {_key, sk} =
        api_key_fixture(Accounts.get_account_user(member, ctx.account), %{type: :private})

      body =
        sk
        |> ConnCase.api_conn()
        |> post_json(cr_path("alpha", ctx.number, "/merge-approval"), %{"note" => "Mine"})
        |> json_response(409)

      assert body["errors"]["error"] == "merge_approval_lapsed"
      assert body["errors"]["detail"] =~ "Pilot (service account)"
      assert body["errors"]["detail"] =~ "a person's merge approval"
      assert approval!(ctx, ctx.number) == ctx.approval
    end

    test "revoking the first author keeps its approval and names it", ctx do
      {:ok, _} = ServiceAccounts.revoke(ctx.user, ctx.account, ctx.pilot)

      assert approval!(ctx, ctx.number) == ctx.approval
      page = open_page(ctx, ctx.number)
      assert has_element?(page, "#merge-approval-lapsed", "Pilot (service account)")
    end
  end

  describe "personal consent of mcp:webhooks, which the server supports" do
    test "keeps the eligible scopes of a request that names it, and never offers it", ctx do
      view = ctx.user |> authorize_conn(ctx.account, "mcp:read mcp:webhooks") |> consent_view()
      refute has_element?(view, "[id*='mcp-webhooks']")
      refute has_element?(view, "input[name*='webhooks']")

      response =
        token_response(ctx.user, ctx.account,
          scope: "mcp:read mcp:webhooks",
          decide: false,
          policy: false
        )

      assert response["scope"] == "mcp:read"
    end

    test "refuses a request for it alone when no box is ticked", ctx do
      view = ctx.user |> authorize_conn(ctx.account, "mcp:webhooks") |> consent_view()
      refute has_element?(view, "input[name*='webhooks']")
      assert has_element?(view, "#oauth-consent-allow[disabled]")
      assert view |> form("#oauth-consent-form") |> render_submit() =~ "oauth-consent-form"
    end
  end

  defp assign!(owner, account, service, project, role) do
    {:ok, review} = ServiceAccounts.review(account, service, project.id, role)

    {:ok, _review} =
      ServiceAccounts.apply_review(owner, account, service, project.id, role, review.stamp,
        confirm_replace: true
      )
  end

  defp hand_to!(ctx, service) do
    current = current!(ctx, "alpha")
    policy = put_in(current["policy"], ["orchestrator", "user_id"], service.user_id)
    ctx |> put_policy("alpha", current["version"], policy) |> json_response(201)
  end

  defp current!(ctx, slug),
    do:
      ctx.api
      |> get("/api/v1/projects/#{slug}/review-policy")
      |> json_response(200)
      |> Map.get("data")

  defp put_policy(ctx, slug, previous, policy) do
    put_json(ctx.api, "/api/v1/projects/#{slug}/review-policy", %{
      "previous_version" => previous,
      "policy" => policy,
      "note" => "Change the orchestrator"
    })
  end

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

  defp ask!(ctx, number) do
    ctx.api
    |> post_json(cr_path("alpha", number, "/questions"), %{
      "question" => "Keep v1?",
      "risk" => "ordinary"
    })
    |> json_response(201)
    |> Map.fetch!("data")
  end

  defp approval!(ctx, number),
    do:
      ctx.api
      |> get(cr_path("alpha", number, "/merge-approval"))
      |> json_response(200)
      |> Map.get("data")

  defp events(ctx, type) do
    ctx.api
    |> get("/api/v1/projects/alpha/events", %{"limit" => 200})
    |> json_response(200)
    |> Map.fetch!("data")
    |> Enum.filter(&(&1["type"] == type))
  end

  defp open_page(ctx, number) do
    path = "/dashboard/accounts/#{ctx.account.slug}/projects/alpha/change-requests/#{number}"
    {:ok, view, _html} = build_conn() |> ConnCase.log_in_user(ctx.user) |> live(path)
    view
  end

  defp authorize_conn(user, account, scope) do
    {_verifier, challenge} = pkce_pair()

    build_conn()
    |> ConnCase.log_in_user(user)
    |> get("/oauth/authorize", %{
      "response_type" => "code",
      "client_id" => GoodFlows.Oauth.client_id(),
      "redirect_uri" => GoodFlows.Oauth.redirect_uri(),
      "code_challenge" => challenge,
      "code_challenge_method" => "S256",
      "scope" => scope,
      "state" => "s",
      "resource" => GoodFlows.Oauth.account_mcp_url(account.slug)
    })
  end
end
