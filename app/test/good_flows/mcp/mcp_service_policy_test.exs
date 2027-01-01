defmodule GoodFlows.MCPServicePolicyTest do
  # Review policy writes and service assignments (review-policy): every
  # writer that names or drops a service orchestrator changes its
  # assignment and its grants in the same transaction, and service consent
  # never carries mcp:policy.
  use GoodFlows.MCPCase, async: false

  import Ecto.Query
  import GoodFlows.ChangeRequestFixtures, only: [put_json: 3]
  import GoodFlows.SpryFixtures, only: [project_fixture: 2]
  import Phoenix.LiveViewTest

  alias GoodFlows.Accounts
  alias GoodFlows.Oauth
  alias GoodFlows.Repo
  alias GoodFlows.ReviewPolicies
  alias GoodFlows.ServiceAccounts
  alias GoodFlows.ServiceAccounts.{Access, Assignment, Grant, GrantProject}
  alias GoodFlowsWeb.ConnCase

  setup :setup_mcp_account

  # Acme's alpha and beta; Pilot is alpha's orchestrator and beta's reader,
  # connected by an admin for alpha (read, decide) and beta (read). Scout
  # has no access yet.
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
      api: ConnCase.api_conn(sk),
      pilot_mcp: %{account: account, token: response["access_token"]}
    }
  end

  describe "goodflows policy set" do
    test "replacing the orchestrator moves the assignment once, and the old token keeps beta",
         ctx do
      current = current!(ctx, "alpha")
      policy = orchestrator(current["policy"], ctx.scout.user_id)

      assert %{"data" => %{"version" => version}} =
               ctx |> put_policy("alpha", current["version"], policy) |> json_response(201)

      assert version == current["version"] + 1

      assert %{"data" => %{"version" => ^version}} =
               ctx |> put_policy("alpha", current["version"], policy) |> json_response(200)

      assert ReviewPolicies.current(ctx.alpha).version == version
      assert role(ctx.scout, ctx.alpha) == :orchestrator
      assert role(ctx.pilot, ctx.alpha) == nil
      assert role(ctx.pilot, ctx.beta) == :reader

      assert {:error, "The account has no project" <> _} =
               call_tool(ctx.pilot_mcp, "list_change_requests", %{"project" => "alpha"})

      assert {:ok, _} = call_tool(ctx.pilot_mcp, "list_change_requests", %{"project" => "beta"})
      assert slugs(call_tool(ctx.pilot_mcp, "list_projects")) == ["beta"]
      assert [%Grant{status: :active}] = Repo.all(Grant)
    end

    test "a stale write changes neither the policy nor any assignment", ctx do
      current = current!(ctx, "alpha")
      policy = orchestrator(current["policy"], ctx.scout.user_id)

      ctx |> put_policy("alpha", current["version"] - 1, policy) |> json_response(409)

      assert ReviewPolicies.current(ctx.alpha).version == current["version"]
      assert role(ctx.pilot, ctx.alpha) == :orchestrator
      assert role(ctx.scout, ctx.alpha) == nil
      assert active_entries() == [ctx.alpha.id, ctx.beta.id] |> Enum.sort()
    end

    test "clearing the orchestrator removes the outgoing service from that project only", ctx do
      current = current!(ctx, "alpha")
      policy = orchestrator(current["policy"], nil)

      ctx |> put_policy("alpha", current["version"], policy) |> json_response(201)

      assert role(ctx.pilot, ctx.alpha) == nil
      assert role(ctx.pilot, ctx.beta) == :reader
      assert active_entries() == [ctx.beta.id]
      assert slugs(call_tool(ctx.pilot_mcp, "list_projects")) == ["beta"]
    end

    test "an unchanged orchestrator and an exact retry keep every grant", ctx do
      current = current!(ctx, "alpha")
      policy = Map.put(current["policy"], "size", %{"max_changed_files" => 10})

      ctx |> put_policy("alpha", current["version"], policy) |> json_response(201)
      ctx |> put_policy("alpha", current["version"], policy) |> json_response(200)

      assert role(ctx.pilot, ctx.alpha) == :orchestrator
      assert active_entries() == [ctx.alpha.id, ctx.beta.id] |> Enum.sort()
      assert {:ok, _} = call_tool(ctx.pilot_mcp, "list_change_requests", %{"project" => "alpha"})
    end

    test "refuses newly naming a suspended, revoked or foreign service", ctx do
      {:ok, dormant} = ServiceAccounts.create(ctx.user, ctx.account, %{"name" => "Dormant"})
      {:ok, _} = ServiceAccounts.suspend(ctx.user, ctx.account, dormant)
      {:ok, gone} = ServiceAccounts.create(ctx.user, ctx.account, %{"name" => "Gone"})
      {:ok, _} = ServiceAccounts.revoke(ctx.user, ctx.account, gone)

      other_owner = user_fixture()
      other = account_fixture()
      account_user_fixture(other, other_owner, :owner)
      {:ok, foreign} = ServiceAccounts.create(other_owner, other, %{"name" => "Foreign"})

      current = current!(ctx, "beta")

      for service <- [dormant, gone, foreign] do
        policy = orchestrator(current["policy"], service.user_id)

        assert %{"errors" => %{"policy.orchestrator.user_id" => [message]}} =
                 ctx |> put_policy("beta", current["version"], policy) |> json_response(422)

        assert message =~ "name"
        assert role(service, ctx.beta) == nil
      end

      assert ReviewPolicies.current(ctx.beta).version == current["version"]
      assert role(ctx.pilot, ctx.beta) == :reader
    end

    test "an orchestrator that is already named may be suspended and kept", ctx do
      {:ok, _} = ServiceAccounts.suspend(ctx.user, ctx.account, ctx.pilot)
      current = current!(ctx, "alpha")
      policy = Map.put(current["policy"], "size", %{"max_changed_files" => 10})

      ctx |> put_policy("alpha", current["version"], policy) |> json_response(201)
      assert role(ctx.pilot, ctx.alpha) == :orchestrator
    end

    test "replacing a person keeps their membership; naming a person drops the service", ctx do
      member = user_fixture()
      account_user_fixture(ctx.account, member, :member)

      current = current!(ctx, "alpha")

      ctx
      |> put_policy("alpha", current["version"], orchestrator(current["policy"], member.id))
      |> json_response(201)

      assert role(ctx.pilot, ctx.alpha) == nil
      assert active_entries() == [ctx.beta.id]

      current = current!(ctx, "alpha")

      ctx
      |> put_policy(
        "alpha",
        current["version"],
        orchestrator(current["policy"], ctx.scout.user_id)
      )
      |> json_response(201)

      assert role(ctx.scout, ctx.alpha) == :orchestrator
      assert Accounts.get_account_user(member, ctx.account)
    end
  end

  describe "set_review_policy" do
    test "naming a reader makes it orchestrator and drops that project from its grants", ctx do
      owner_mcp = %{
        account: ctx.account,
        token:
          access_token(ctx.user, ctx.account,
            scope: "mcp:read mcp:write mcp:policy",
            policy: true
          )
      }

      current = current!(ctx, "beta")

      assert {:ok, %{"data" => %{"version" => 1}}} =
               call_tool(owner_mcp, "set_review_policy", %{
                 "project" => "beta",
                 "previous_version" => current["version"],
                 "policy" => orchestrator(current["policy"], ctx.pilot.user_id),
                 "note" => "Pilot reviews beta"
               })

      assert role(ctx.pilot, ctx.beta) == :orchestrator
      assert active_entries() == [ctx.alpha.id]
      assert slugs(call_tool(ctx.pilot_mcp, "list_projects")) == ["alpha"]
    end
  end

  describe "the dashboard" do
    test "demoting the orchestrator to read only keeps it as a reader", ctx do
      assign!(ctx.user, ctx.account, ctx.pilot, ctx.alpha, :reader)

      assert role(ctx.pilot, ctx.alpha) == :reader
      refute get_in(current!(ctx, "alpha"), ["policy", "orchestrator", "user_id"])
      assert active_entries() == [ctx.beta.id]
    end

    test "replacing a service orchestrator takes alpha away from it", ctx do
      assign!(ctx.user, ctx.account, ctx.scout, ctx.alpha, :orchestrator)

      assert role(ctx.scout, ctx.alpha) == :orchestrator
      assert role(ctx.pilot, ctx.alpha) == nil

      assert get_in(current!(ctx, "alpha"), ["policy", "orchestrator", "user_id"]) ==
               ctx.scout.user_id
    end
  end

  describe "while service access is off" do
    setup do
      owner_token =
        fn ctx ->
          access_token(ctx.user, ctx.account,
            scope: "mcp:read mcp:write mcp:policy",
            policy: true
          )
        end

      on_exit(fn -> Application.put_env(:good_flows, :service_accounts, enabled: true) end)
      %{owner_token: owner_token}
    end

    defp access_off!, do: Application.put_env(:good_flows, :service_accounts, enabled: false)

    test "REST and the CLI refuse newly naming a service, and say why", ctx do
      access_off!()
      current = current!(ctx, "beta")
      policy = orchestrator(current["policy"], ctx.scout.user_id)

      assert %{"errors" => %{"policy.orchestrator.user_id" => [message]}} =
               ctx |> put_policy("beta", current["version"], policy) |> json_response(422)

      assert message =~ "service access is off"
      assert message =~ "ask an operator to turn it on"
      assert ReviewPolicies.current(ctx.beta).version == current["version"]
      assert role(ctx.scout, ctx.beta) == nil
    end

    test "set_review_policy refuses newly naming a service, and says why", ctx do
      owner_mcp = %{account: ctx.account, token: ctx.owner_token.(ctx)}
      access_off!()
      current = current!(ctx, "beta")

      assert {:error, message} =
               call_tool(owner_mcp, "set_review_policy", %{
                 "project" => "beta",
                 "previous_version" => current["version"],
                 "policy" => orchestrator(current["policy"], ctx.pilot.user_id),
                 "note" => "Pilot reviews beta"
               })

      assert message =~ "service access is off"
      assert role(ctx.pilot, ctx.beta) == :reader
    end

    test "the dashboard refuses naming a service orchestrator, and says why", ctx do
      access_off!()

      {:ok, view, _html} =
        build_conn()
        |> ConnCase.log_in_user(ctx.user)
        |> live("/dashboard/accounts/#{ctx.account.slug}/service-accounts?id=#{ctx.scout.id}")

      view |> element("#assign-project") |> render_click()

      view
      |> form("#assign-project-form", assign: %{project: ctx.beta.id, role: "orchestrator"})
      |> render_submit()

      before = ReviewPolicies.current(ctx.beta).version
      html = view |> form("#access-review-form") |> render_submit()
      assert html =~ "Scout, and service access is off"
      assert html =~ "ask an operator to turn it on"
      assert role(ctx.scout, ctx.beta) == nil
      assert ReviewPolicies.current(ctx.beta).version == before
    end

    test "keeping a named service or naming a person still works", ctx do
      access_off!()
      current = current!(ctx, "alpha")
      policy = Map.put(current["policy"], "size", %{"max_changed_files" => 10})
      ctx |> put_policy("alpha", current["version"], policy) |> json_response(201)
      assert role(ctx.pilot, ctx.alpha) == :orchestrator

      member = user_fixture()
      account_user_fixture(ctx.account, member, :member)
      current = current!(ctx, "alpha")

      ctx
      |> put_policy("alpha", current["version"], orchestrator(current["policy"], member.id))
      |> json_response(201)

      assert role(ctx.pilot, ctx.alpha) == nil
    end
  end

  describe "service consent" do
    test "never offers or issues mcp:policy", ctx do
      {_verifier, challenge} = pkce_pair()

      view =
        build_conn()
        |> ConnCase.log_in_user(ctx.user)
        |> get("/oauth/authorize", %{
          "response_type" => "code",
          "client_id" => Oauth.client_id(),
          "redirect_uri" => Oauth.redirect_uri(),
          "code_challenge" => challenge,
          "code_challenge_method" => "S256",
          "scope" => "mcp:read mcp:write mcp:decide mcp:policy",
          "state" => "s",
          "resource" => Oauth.account_mcp_url(ctx.account.slug)
        })
        |> consent_view()

      assert has_element?(view, "input[name='consent[policy]'][type=checkbox]")
      choose_service(view, ctx.pilot, %{ctx.alpha.id => ["mcp:read"]})
      refute has_element?(view, "input[name='consent[projects][#{ctx.alpha.id}][mcp:policy]']")
      refute render(view) =~ "mcp:policy"

      assert {:error, :stale_selection} =
               Access.issue_grant(
                 ctx.user,
                 ctx.account,
                 %{id: Oauth.client_id(), name: "Grok"},
                 Oauth.account_mcp_url(ctx.account.slug),
                 ~w(mcp:read mcp:write mcp:decide mcp:policy),
                 %{
                   "service" => ctx.pilot.id,
                   "projects" => %{ctx.alpha.id => ["mcp:read", "mcp:policy"]}
                 }
               )
    end
  end

  ## Helpers

  defp assign!(owner, account, service, project, role) do
    {:ok, review} = ServiceAccounts.review(account, service, project.id, role)

    {:ok, _review} =
      ServiceAccounts.apply_review(owner, account, service, project.id, role, review.stamp,
        confirm_replace: true
      )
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

  defp orchestrator(policy, nil),
    do: Map.update(policy, "orchestrator", %{}, &Map.delete(&1, "user_id"))

  defp orchestrator(policy, user_id),
    do:
      Map.update(
        policy,
        "orchestrator",
        %{"user_id" => user_id},
        &Map.put(&1, "user_id", user_id)
      )

  defp role(service, project) do
    Repo.one(
      from a in Assignment,
        where: a.service_account_id == ^service.id and a.project_id == ^project.id,
        select: a.role
    )
  end

  defp active_entries do
    Repo.all(from e in GrantProject, where: e.status == :active, select: e.project_id)
    |> Enum.sort()
  end

  defp slugs({:ok, %{"data" => projects}}), do: projects |> Enum.map(& &1["slug"]) |> Enum.sort()
end
