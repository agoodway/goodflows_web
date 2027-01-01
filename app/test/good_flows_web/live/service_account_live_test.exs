defmodule GoodFlowsWeb.ServiceAccountLiveTest do
  # The service accounts page (service-accounts): creating an identity with
  # no access, and reviewing an access change before it is saved.
  use GoodFlowsWeb.ConnCase, async: true

  import Ecto.Query
  import GoodFlows.AccountsFixtures
  import GoodFlows.SpryFixtures, only: [project_fixture: 2]
  import Phoenix.LiveViewTest

  alias GoodFlows.Accounts.User
  alias GoodFlows.Repo
  alias GoodFlows.ReviewPolicies
  alias GoodFlows.ServiceAccounts
  alias GoodFlows.ServiceAccounts.{Assignment, Grant, GrantProject, ServiceAccount}
  alias GoodFlows.ServiceWebhooks

  setup :register_and_log_in_user

  setup %{user: user} do
    account = account_fixture()
    account_user_fixture(account, user, :owner)

    %{
      account: account,
      alpha: project_fixture(account, %{slug: "alpha", name: "alpha"}),
      beta: project_fixture(account, %{slug: "beta", name: "beta"}),
      path: ~p"/dashboard/accounts/#{account.slug}/service-accounts"
    }
  end

  defp assign!(ctx, service, project, role) do
    {:ok, review} = ServiceAccounts.review(ctx.account, service, project.id, role)

    {:ok, _} =
      ServiceAccounts.apply_review(ctx.user, ctx.account, service, project.id, role, review.stamp,
        confirm_replace: true
      )
  end

  # An active connection of `service` with an entry on each project.
  defp grant!(ctx, service, projects) do
    grant =
      Repo.insert!(%Grant{
        service_account_id: service.id,
        client_id: "client",
        client_name: "Client",
        resource: "https://example.com/mcp",
        approved_by_user_id: ctx.user.id,
        approved_by_email: ctx.user.email
      })

    for project <- projects,
        do:
          Repo.insert!(%GrantProject{
            grant_id: grant.id,
            project_id: project.id,
            scopes: ["mcp:read"],
            original_scopes: ["mcp:read"]
          })

    grant
  end

  defp active_entries(grant),
    do:
      Repo.all(
        from e in GrantProject,
          where: e.grant_id == ^grant.id and e.status == :active,
          select: e.project_id
      )
      |> Enum.sort()

  defp create!(view, name, purpose \\ "") do
    view |> element("#new-service-account") |> render_click()

    view
    |> form("#create-service-account-form", service_account: %{name: name, purpose: purpose})
    |> render_submit()
  end

  test "an owner creates an identity with no access and cancels the assignment", ctx do
    {:ok, view, _html} = live(ctx.conn, ctx.path)
    create!(view, "Pilot", "Review changes")

    assert has_element?(view, "#assign-project-dialog")
    view |> element("#assign-project-dialog button", "Cancel") |> render_click()

    assert [service] = Repo.all(ServiceAccount)
    assert service.name == "Pilot"
    assert service.purpose == "Review changes"
    assert Repo.aggregate(Assignment, :count) == 0
    assert Repo.aggregate(Grant, :count) == 0
    assert has_element?(view, "#service-account-no-projects")

    user = Repo.get!(User, service.user_id)
    assert user.service and user.email == nil and user.hashed_password == nil

    assert [%{role: :member}] =
             Repo.all(from au in GoodFlows.Accounts.AccountUser, where: au.user_id == ^user.id)

    assert {:error, _} =
             GoodFlows.Accounts.update_account_user_role(
               hd(
                 Repo.all(
                   from au in GoodFlows.Accounts.AccountUser, where: au.user_id == ^user.id
                 )
               ),
               :admin
             )

    # The list stacks above the details only at 720 px or less.
    assert has_element?(
             view,
             "#service-accounts-layout.min-\\[721px\\]\\:grid-cols-\\[minmax\\(0\\,1\\.45fr\\)_minmax\\(0\\,1fr\\)\\]"
           )

    assert has_element?(view, "#service-accounts-list.min-\\[721px\\]\\:col-start-2")
  end

  test "a duplicate name ignoring case and spaces is refused", ctx do
    {:ok, view, _html} = live(ctx.conn, ctx.path)
    create!(view, "Pilot")
    view |> element("#assign-project-dialog button", "Cancel") |> render_click()

    html = create!(view, " pilot ")
    assert html =~ "That name is already in use"
    assert Repo.aggregate(ServiceAccount, :count) == 1
  end

  test "a plain member sees and creates nothing", ctx do
    member = user_fixture()
    account_user_fixture(ctx.account, member, :member)
    {:ok, _pilot} = ServiceAccounts.create(ctx.user, ctx.account, %{"name" => "Pilot"})

    {:ok, view, _html} = ctx.conn |> log_in_user(member) |> live(ctx.path)
    assert has_element?(view, "#service-accounts-forbidden")
    refute has_element?(view, "#new-service-account")
    refute has_element?(view, "#service-accounts-list")

    assert {:error, :forbidden} =
             ServiceAccounts.create(member, ctx.account, %{"name" => "Other"})

    assert Repo.aggregate(ServiceAccount, :count) == 1
  end

  test "assigning defaults to read only and shows what changes before saving", ctx do
    {:ok, _pilot} = ServiceAccounts.create(ctx.user, ctx.account, %{"name" => "Pilot"})
    {:ok, view, _html} = live(ctx.conn, ctx.path)

    view |> element("#assign-project") |> render_click()
    assert has_element?(view, "#assign-role-reader[checked]")

    view |> form("#assign-project-form", assign: %{project: ctx.beta.id}) |> render_submit()
    assert has_element?(view, "#access-review-change", "No access → Read only")
    assert Repo.aggregate(Assignment, :count) == 0

    view |> form("#access-review-form") |> render_submit()
    assert [%Assignment{role: :reader, project_id: beta}] = Repo.all(Assignment)
    assert beta == ctx.beta.id
    assert ReviewPolicies.current(ctx.beta.id).version == 0
  end

  test "replacing an orchestrator needs confirmation, and a stale review saves nothing", ctx do
    {:ok, pilot} = ServiceAccounts.create(ctx.user, ctx.account, %{"name" => "Pilot"})
    {:ok, second} = ServiceAccounts.create(ctx.user, ctx.account, %{"name" => "Second"})
    {:ok, review} = ServiceAccounts.review(ctx.account, pilot, ctx.alpha.id, :orchestrator)

    {:ok, _} =
      ServiceAccounts.apply_review(
        ctx.user,
        ctx.account,
        pilot,
        ctx.alpha.id,
        :orchestrator,
        review.stamp
      )

    assert ReviewPolicies.current(ctx.alpha.id).version == 1
    assign!(ctx, pilot, ctx.beta, :reader)
    grant = grant!(ctx, pilot, [ctx.alpha, ctx.beta])

    {:ok, view, _html} = live(ctx.conn, ctx.path <> "?id=#{second.id}")
    view |> element("#assign-project") |> render_click()

    view
    |> form("#assign-project-form", assign: %{project: ctx.alpha.id, role: "orchestrator"})
    |> render_submit()

    assert has_element?(view, "#access-review-displaced", "Pilot → Second")
    assert has_element?(view, "#access-review-policy", "v1 → v2")
    assert has_element?(view, "#access-review-save", "Replace orchestrator")
    assert has_element?(view, "#access-review-impact dd", "1 · 0 · 0")

    # Saving without the box changes nothing.
    view |> form("#access-review-form") |> render_submit()
    assert has_element?(view, "#access-review-error")
    assert ReviewPolicies.current(ctx.alpha.id).version == 1

    # Another writer changes the policy: the open review is stale.
    current = ReviewPolicies.current(ctx.alpha.id)
    admin = GoodFlows.Accounts.get_account_user(ctx.user, ctx.account)

    {:ok, :created, _} =
      ReviewPolicies.write(ctx.alpha, GoodFlows.Review.dashboard_actor(admin), %{
        "previous_version" => current.version,
        "policy" => Map.put(current.document, "size", %{"max_changed_files" => 7}),
        "note" => "unrelated limit"
      })

    view |> form("#access-review-form", confirm: %{replace: "true"}) |> render_submit()
    assert has_element?(view, "#access-review-error", "Nothing was saved")
    assert has_element?(view, "#access-review-policy", "v2 → v3")

    assert [%Assignment{service_account_id: pilot_id, role: :orchestrator}] =
             Repo.all(from a in Assignment, where: a.project_id == ^ctx.alpha.id)

    assert pilot_id == pilot.id
    assert ReviewPolicies.current(ctx.alpha.id).document["size"]["max_changed_files"] == 7
    assert active_entries(grant) == Enum.sort([ctx.alpha.id, ctx.beta.id])

    # The fresh review saves: the replacement is named and Pilot loses alpha.
    view |> form("#access-review-form", confirm: %{replace: "true"}) |> render_submit()
    policy = ReviewPolicies.current(ctx.alpha.id)
    assert policy.version == 3
    assert policy.document["orchestrator"]["user_id"] == second.user_id
    assert policy.document["size"]["max_changed_files"] == 7

    assert [%Assignment{service_account_id: second_id, role: :orchestrator}] =
             Repo.all(from a in Assignment, where: a.project_id == ^ctx.alpha.id)

    assert second_id == second.id
    assert active_entries(grant) == [ctx.beta.id]
  end

  test "only the account's owners and admins manage identities, grants and assignments",
       ctx do
    {:ok, pilot} = ServiceAccounts.create(ctx.user, ctx.account, %{"name" => "Pilot"})
    assign!(ctx, pilot, ctx.alpha, :reader)
    grant = grant!(ctx, pilot, [ctx.alpha])

    {:ok, destination} =
      ServiceWebhooks.approve_destination(ctx.user, ctx.account, "https://example.com/hook")

    {:ok, review} = ServiceAccounts.review(ctx.account, pilot, ctx.alpha.id, nil)

    member = user_fixture()
    account_user_fixture(ctx.account, member, :member)
    other_owner = user_fixture()
    other_account = account_fixture()
    account_user_fixture(other_account, other_owner, :owner)

    attempts = fn actor, account ->
      [
        ServiceAccounts.suspend(actor, account, pilot),
        ServiceAccounts.resume(actor, account, pilot),
        ServiceAccounts.revoke(actor, account, pilot),
        ServiceAccounts.apply_review(actor, account, pilot, ctx.alpha.id, nil, review.stamp),
        ServiceAccounts.remove_grant_project(actor, account, grant.id, ctx.alpha.id),
        ServiceAccounts.revoke_grant(actor, account, grant.id),
        ServiceWebhooks.remove_destination(actor, account, destination.id)
      ]
    end

    assert Enum.uniq(attempts.(member, ctx.account)) == [{:error, :forbidden}]
    assert Enum.uniq(attempts.(other_owner, other_account)) == [{:error, :not_found}]

    assert %ServiceAccount{status: :active} = Repo.get!(ServiceAccount, pilot.id)
    assert [%Assignment{role: :reader}] = Repo.all(Assignment)
    assert %Grant{status: :active} = Repo.get!(Grant, grant.id)
    assert active_entries(grant) == [ctx.alpha.id]
    assert [_destination] = ServiceWebhooks.list_destinations(ctx.account)
  end
end
