defmodule GoodFlowsWeb.ReviewPolicyLiveTest do
  use GoodFlowsWeb.ConnCase, async: true

  import GoodFlows.AccountsFixtures
  import GoodFlows.SpryFixtures
  import Phoenix.LiveViewTest

  alias GoodFlows.ReviewPolicies

  setup :register_and_log_in_user

  setup %{user: user} do
    account = account_fixture()
    member = account_user_fixture(account, user, :member)
    admin = account_user_fixture(account, user_fixture(%{email: "admin@example.com"}), :admin)
    {key, _token} = api_key_fixture(admin, %{type: :private})
    project = project_fixture(account, %{slug: "web"})
    %{account: account, member: member, admin: admin, key: key, project: project}
  end

  defp policy_path(ctx, query \\ ""),
    do: "/dashboard/accounts/#{ctx.account.slug}/projects/web/review-policy#{query}"

  defp write!(ctx, previous, sections, note) do
    {:ok, :created, version} =
      ReviewPolicies.write(ctx.project, ctx.admin, ctx.key, %{
        "previous_version" => previous,
        "policy" => Map.merge(%{"format" => "review-policy/1"}, sections),
        "note" => note
      })

    version
  end

  test "a member sees the default policy of a project that never wrote one", ctx do
    {:ok, view, _html} = live(ctx.conn, policy_path(ctx))

    assert has_element?(view, "#policy-version", "Version 0")
    assert has_element?(view, "#default-policy-notice")
    assert has_element?(view, "#setting-claims-min_proof_level", "ran")
    assert has_element?(view, "#setting-claims-min_proof_level", "default")
    assert has_element?(view, "#builtin-path-0[data-builtin]", "goodflows.toml")
    assert has_element?(view, "#builtin-path-0", "needs_review")
    refute has_element?(view, "[id^=policy-path-]")
    assert has_element?(view, "#policy-history-0")
  end

  test "a policy entry for exactly goodflows.toml replaces the built-in one", ctx do
    write!(
      ctx,
      0,
      %{"paths" => [%{"glob" => "goodflows.toml", "outcome" => "ignore"}]},
      "Trust CI config"
    )

    {:ok, view, _html} = live(ctx.conn, policy_path(ctx))

    assert has_element?(view, "#policy-path-0", "goodflows.toml")
    assert has_element?(view, "#policy-path-0", "ignore")
    assert has_element?(view, "#policy-path-0 [data-replaces-builtin]", "replaces built in")
    refute has_element?(view, "[id^=builtin-path-]")
  end

  test "the current version shows written settings, effective defaults and history", ctx do
    write!(ctx, 0, %{"size" => %{"max_changed_files" => 10}}, "Tighter size")

    write!(
      ctx,
      1,
      %{"paths" => [%{"glob" => "app/priv/**", "outcome" => "blocked"}]},
      "Guard migrations"
    )

    {:ok, view, _html} = live(ctx.conn, policy_path(ctx))

    assert has_element?(view, "#policy-version", "Version 2")
    refute has_element?(view, "#default-policy-notice")
    assert has_element?(view, "#policy-written-by", "admin@example.com")
    assert has_element?(view, "#policy-note", "Guard migrations")
    assert has_element?(view, "#policy-path-0", "app/priv/**")
    assert has_element?(view, "#policy-path-0", "blocked")

    refute has_element?(
             view,
             "#policy-path-0[data-replaces-builtin], #policy-path-0 [data-replaces-builtin]"
           )

    assert has_element?(view, "#builtin-path-0", "goodflows.toml")
    # Version 2 does not carry version 1's size setting: each version is whole.
    assert has_element?(view, "#setting-size-max_changed_files", "40")
    assert has_element?(view, "#setting-size-max_changed_files", "default")

    for n <- [2, 1, 0], do: assert(has_element?(view, "#policy-history-#{n}"))

    view |> element("#policy-history-1 a") |> render_click()

    assert_patch(view, policy_path(ctx, "?version=1"))
    assert has_element?(view, "#policy-version", "Version 1")
    assert has_element?(view, "#old-version-notice")
    assert has_element?(view, "#setting-size-max_changed_files", "10")
    refute has_element?(view, "#setting-size-max_changed_files", "default")
  end

  test "the ignored paths list the built-in globs, marked as built in", ctx do
    write!(ctx, 0, %{"evidence" => %{"ignore_paths" => ["docs/**"]}}, "Own list")

    {:ok, view, _html} = live(ctx.conn, policy_path(ctx))

    row = "#setting-evidence-ignore_paths"
    assert has_element?(view, row, "docs/**")
    refute has_element?(view, "#{row} [data-builtin]", "docs/**")

    for {glob, index} <- Enum.with_index(["goodflows/specs/**/*.md", "goodflows/changes/**/*.md"]) do
      assert has_element?(view, "#builtin-ignore-path-#{index}[data-builtin]", glob)
      assert has_element?(view, "#{row} #builtin-ignore-path-#{index}", "built in")
    end

    view |> form("#version-form", %{"version" => "0"}) |> render_change()
    assert has_element?(view, "#{row} #builtin-ignore-path-0", "goodflows/specs/**/*.md")
    assert has_element?(view, "#{row} #builtin-ignore-path-1", "goodflows/changes/**/*.md")
  end

  test "the header switches between versions", ctx do
    write!(ctx, 0, %{"size" => %{"max_changed_files" => 10}}, "Tighter size")
    write!(ctx, 1, %{"size" => %{"max_changed_files" => 20}}, "Looser size")

    {:ok, view, _html} = live(ctx.conn, policy_path(ctx))

    assert has_element?(view, "#newer-version[disabled]")
    view |> form("#version-form", %{"version" => "0"}) |> render_change()
    assert_patch(view, policy_path(ctx, "?version=0"))
    assert has_element?(view, "#policy-version", "Version 0")
    assert has_element?(view, "#older-version[disabled]")

    view |> element("#newer-version") |> render_click()
    assert_patch(view, policy_path(ctx, "?version=1"))
    assert has_element?(view, "#setting-size-max_changed_files", "10")

    view |> element("#newer-version") |> render_click()
    assert_patch(view, policy_path(ctx))
    assert has_element?(view, "#policy-version", "Version 2")
    assert has_element?(view, "#setting-size-max_changed_files", "20")

    view |> element("#older-version") |> render_click()
    assert_patch(view, policy_path(ctx, "?version=1"))
  end

  test "an unknown version falls back to the current one", ctx do
    target = policy_path(ctx)

    assert {:error, {:live_redirect, %{to: ^target, flash: %{"error" => error}}}} =
             live(ctx.conn, policy_path(ctx, "?version=9"))

    assert error == "Policy version 9 not found"
  end

  test "the project overview links to the policy", ctx do
    {:ok, view, _html} = live(ctx.conn, "/dashboard/accounts/#{ctx.account.slug}/projects/web")

    assert {:ok, policy, _html} =
             view |> element("#review-policy-link") |> render_click() |> follow_redirect(ctx.conn)

    assert has_element?(policy, "#policy-version", "Version 0")
  end

  test "a project of another account redirects to the projects page", ctx do
    other = project_fixture(account_fixture(), %{slug: "elsewhere"})

    assert {:error, {:live_redirect, %{flash: %{"error" => "Project not found"}}}} =
             live(
               ctx.conn,
               "/dashboard/accounts/#{ctx.account.slug}/projects/#{other.slug}/review-policy"
             )
  end

  test "the review section shows how answers carry", ctx do
    {:ok, view, _html} = live(ctx.conn, policy_path(ctx))
    assert has_element?(view, "#setting-review-carry .tag-badge", "identical_diff")
    assert has_element?(view, "#setting-review-carry", "default")
    assert has_element?(view, "#setting-review-carry", "did not change")

    write!(ctx, 0, %{"review" => %{"carry" => "unchanged_items"}}, "Carry unchanged items")
    {:ok, view, _html} = live(ctx.conn, policy_path(ctx))
    assert has_element?(view, "#setting-review-carry .tag-badge", "unchanged_items")
    refute has_element?(view, "#setting-review-carry", "default")
  end

  test "QA 2: the code review section shows the defaults, then the written values", ctx do
    {:ok, view, _html} = live(ctx.conn, policy_path(ctx))

    for {setting, value} <- [
          {"required", "false"},
          {"failed_outcome", "ignore"},
          {"max_failed", "3"},
          {"cover_head", "false"}
        ] do
      assert has_element?(view, "#setting-code_review-#{setting} .tag-badge", value)
      assert has_element?(view, "#setting-code_review-#{setting}", "default")
    end

    section = %{
      "required" => true,
      "failed_outcome" => "blocked",
      "max_failed" => 5,
      "cover_head" => true
    }

    write!(ctx, 0, %{"code_review" => section}, "Require reviews")
    {:ok, view, _html} = live(ctx.conn, policy_path(ctx))

    for {setting, value} <- section do
      assert has_element?(view, "#setting-code_review-#{setting} .tag-badge", to_string(value))
      refute has_element?(view, "#setting-code_review-#{setting}", "default")
    end
  end

  test "QA 1: the orchestrator section shows the written member and the default limits", ctx do
    {:ok, view, _html} = live(ctx.conn, policy_path(ctx))
    assert has_element?(view, "#setting-orchestrator-user_id", "none")

    write!(ctx, 0, %{"orchestrator" => %{"user_id" => ctx.user.id}}, "Name the bot")
    {:ok, view, _html} = live(ctx.conn, policy_path(ctx))

    assert has_element?(view, "#setting-orchestrator-user_id", ctx.user.id)
    assert has_element?(view, "#setting-orchestrator-user_id", ctx.user.email)
    refute has_element?(view, "#setting-orchestrator-user_id", "default")

    for {setting, value} <- [
          {"approve_changes", "two_way"},
          {"merge", "two_way"},
          {"answer_questions", "ordinary"},
          {"answer_reviews", "ordinary"}
        ] do
      assert has_element?(view, "#setting-orchestrator-#{setting} .tag-badge", value)
      assert has_element?(view, "#setting-orchestrator-#{setting}", "default")
    end
  end

  test "required jobs are listed per workflow, with no notice where strict evidence works",
       ctx do
    write!(
      ctx,
      0,
      %{
        "evidence" => %{
          "required_workflows" => ["backend", "ci"],
          "required_jobs" => %{"backend" => ["lint", "test"], "ci" => ["build"]}
        }
      },
      "Strict floors"
    )

    {:ok, view, _html} = live(ctx.conn, policy_path(ctx))

    assert has_element?(view, "#required-jobs-backend", "lint")
    assert has_element?(view, "#required-jobs-backend", "test")
    assert has_element?(view, "#required-jobs-ci", "build")
    refute has_element?(view, "#strict-advisory-notice")
  end

  test "a policy without required jobs shows none for them", ctx do
    {:ok, view, _html} = live(ctx.conn, policy_path(ctx))

    assert has_element?(view, "#setting-evidence-required_jobs", "none")
    refute has_element?(view, "#strict-advisory-notice")
  end
end
