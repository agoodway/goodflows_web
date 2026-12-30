defmodule GoodFlowsWeb.ChangeRequestLiveTest do
  use GoodFlowsWeb.ConnCase, async: true

  import GoodFlows.AccountsFixtures
  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.GradingFixtures
  import GoodFlows.MergeFixtures
  import GoodFlows.ReviewFixtures
  import GoodFlows.SpryFixtures
  import Phoenix.LiveViewTest
  import Ecto.Query, only: [from: 2]

  alias GoodFlows.Caches.ObjectStore.Fake
  alias GoodFlows.ChangeRequests
  alias GoodFlows.ChangeRequests.Verdict
  alias GoodFlows.ProjectEvents
  alias GoodFlows.Repo
  alias GoodFlows.Review
  alias GoodFlows.Review.Answer
  alias GoodFlows.ScenarioSets

  setup :api_setup
  setup :register_and_log_in_user

  setup %{account: account, user: user} do
    membership = account_user_fixture(account, user, :member)
    project = project_fixture(account, %{slug: "web", default_branch: "main"})
    %{membership: membership, project: project, slug: project.slug}
  end

  defp list_path(ctx, query \\ ""),
    do: "/dashboard/accounts/#{ctx.account.slug}/projects/#{ctx.slug}/change-requests" <> query

  defp show_path(ctx, number), do: list_path(ctx) <> "/#{number}"

  # A `change_id` the project has no stored change for is stored and
  # approved first, as a change request opens only for an approved change.
  defp create!(ctx, attrs \\ %{}) do
    if id = attrs["change_id"],
      do: GoodFlows.StoredChangeFixtures.approved_change!(ctx.project, ctx.sk_key, id)

    body = Map.merge(%{"title" => "Add login", "source_branch" => "feat/login"}, attrs)
    {:ok, cr} = ChangeRequests.create(ctx.account, ctx.project, ctx.sk_key, body)
    cr
  end

  defp ready!(ctx, number),
    do: ctx.sk_conn |> post(cr_path(ctx.slug, number, "/ready")) |> json_response(200)

  defp close!(ctx, number),
    do: ctx.sk_conn |> post(cr_path(ctx.slug, number, "/close")) |> json_response(200)

  defp merge!(ctx, number),
    do: ctx.sk_conn |> merged(ctx.slug, number, sha(0xC1)) |> json_response(200)

  defp one_way!(ctx, number, head, overrides \\ %{}) do
    facts!(ctx.sk_conn, ctx.slug, number, head)

    claims!(
      ctx.sk_conn,
      ctx.slug,
      number,
      head,
      Map.merge(%{"cr" => number, "door" => "one_way"}, overrides)
    )
  end

  defp item_id(ctx, number, kind),
    do:
      "item-" <>
        String.replace(item!(packet(ctx.sk_conn, ctx.slug, number), kind)["id"], ":", "-")

  # Broadcasts a project event as the Listener does after a commit (the
  # SQL sandbox never commits), then waits for the debounced refresh.
  defp project_event(view, ctx) do
    :erlang.trace(view.pid, true, [:receive])

    Phoenix.PubSub.broadcast(
      GoodFlows.PubSub,
      ProjectEvents.topic(ctx.project.id),
      {:project_event, ctx.project.id}
    )

    assert_receive {:trace, _pid, :receive, :refresh}, 2_000
    :erlang.trace(view.pid, false, [:receive])
    render(view)
  end

  defp row_numbers(view) do
    view
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query("#change-requests a[id^=change-request-link-]")
    |> LazyHTML.attribute("id")
    |> Enum.map(fn "change-request-link-" <> n -> String.to_integer(n) end)
  end

  describe "list" do
    test "a member sees active change requests, newest first", ctx do
      [closed, merged, open, draft] = for _ <- 1..4, do: create!(ctx)
      close!(ctx, closed.number)
      merge!(ctx, merged.number)
      ready!(ctx, open.number)

      {:ok, view, _html} = live(ctx.conn, list_path(ctx))

      assert row_numbers(view) == [draft.number, open.number]

      assert has_element?(
               view,
               ~s(#filter-chip-state [data-selected="active"][aria-selected="true"])
             )

      assert has_element?(
               view,
               "#change-request-link-#{draft.number}[href='#{show_path(ctx, draft.number)}']"
             )

      refute has_element?(view, "#load-more")
    end

    test "?state=closed lists only closed change requests", ctx do
      [closed, _open] = for _ <- 1..2, do: create!(ctx)
      close!(ctx, closed.number)

      {:ok, view, _html} = live(ctx.conn, list_path(ctx, "?state=closed"))

      assert row_numbers(view) == [closed.number]

      assert has_element?(
               view,
               ~s(#filter-chip-state [data-selected="closed"][aria-selected="true"])
             )
    end

    test "picking a state in the filter bar patches ?state=", ctx do
      [closed, _open] = for _ <- 1..2, do: create!(ctx)
      close!(ctx, closed.number)
      {:ok, view, _html} = live(ctx.conn, list_path(ctx))

      view
      |> element("#select-opt-state-2")
      |> render_hook("select_option_value", %{"id" => "state", "selected" => "closed"})

      assert_patch(view, list_path(ctx, "?state=closed"))
      assert row_numbers(view) == [closed.number]
    end

    test "Load more shows all 51, and keeps them after a refresh", ctx do
      for _ <- 1..51, do: create!(ctx)
      {:ok, view, _html} = live(ctx.conn, list_path(ctx))

      assert length(row_numbers(view)) == 50
      view |> element("#load-more") |> render_click()
      assert row_numbers(view) == Enum.to_list(51..1//-1)
      refute has_element?(view, "#load-more")

      _ = project_event(view, ctx)
      assert length(row_numbers(view)) == 51

      assert has_element?(
               view,
               ~s(#filter-chip-state [data-selected="active"][aria-selected="true"])
             )
    end

    test "an empty filter names itself and offers all", ctx do
      {:ok, view, _html} = live(ctx.conn, list_path(ctx, "?state=merged"))

      assert has_element?(view, "#change-requests-empty", "No merged change requests")
      view |> element("#empty-show-all") |> render_click()
      assert has_element?(view, "#change-requests-empty", "No change requests yet")
    end

    test "a project of another account redirects with Project not found", ctx do
      other = project_fixture(ctx.other_account, %{slug: "elsewhere"})
      path = "/dashboard/accounts/#{ctx.account.slug}/projects/#{other.slug}/change-requests"

      assert {:error, {:live_redirect, %{to: to, flash: %{"error" => "Project not found"}}}} =
               live(ctx.conn, path)

      assert to == "/dashboard/accounts/#{ctx.account.slug}/projects"
    end

    test "merged and closed rows ignore a later stored verdict but show its review count",
         ctx do
      policy!(ctx.sk_conn, ctx.slug, %{"evidence" => %{"required_workflows" => ["ci"]}})
      blocked = create!(ctx)
      facts!(ctx.sk_conn, ctx.slug, blocked.number, sha(1))
      claims!(ctx.sk_conn, ctx.slug, blocked.number, sha(1), %{"cr" => blocked.number})

      _ =
        ctx.sk_conn
        |> post_json("/api/v1/projects/#{ctx.slug}/workflow-runs", run_document(sha(1), "failed"))
        |> json_response(201)

      assert verdict(ctx.sk_conn, ctx.slug, blocked.number)["state"] == "blocked"
      merge!(ctx, blocked.number)
      clean = create!(ctx)
      facts!(ctx.sk_conn, ctx.slug, clean.number, sha(2))
      claims!(ctx.sk_conn, ctx.slug, clean.number, sha(2), %{"cr" => clean.number})

      _ =
        ctx.sk_conn
        |> post_json("/api/v1/projects/#{ctx.slug}/workflow-runs", run_document(sha(2), "passed"))
        |> json_response(201)

      assert verdict(ctx.sk_conn, ctx.slug, clean.number)["state"] == "mergeable"
      merge!(ctx, clean.number)
      closed = create!(ctx)
      close!(ctx, closed.number)
      Repo.update_all(Verdict, set: [state: "mergeable", review: %{"items" => 2, "cleared" => 2}])

      {:ok, view, _html} = live(ctx.conn, list_path(ctx, "?state=merged"))
      assert has_element?(view, "#verdict-#{blocked.number}", "Blocked")
      assert has_element?(view, "#review-count-#{blocked.number}", "2 of 2")
      refute has_element?(view, "#verdict-#{clean.number}")

      assert has_element?(
               view,
               "#merged-unmergeable-#{blocked.number}",
               "Merged without a mergeable verdict"
             )

      {:ok, view, _html} = live(ctx.conn, list_path(ctx, "?state=closed"))
      assert row_numbers(view) == [closed.number]
      refute has_element?(view, "#verdict-#{closed.number}")
      assert has_element?(view, "#review-count-#{closed.number}", "2 of 2")
    end

    test "active rows show the stored review count, and 0 of 0 when nothing is counted", ctx do
      fresh = create!(ctx)
      counted = create!(ctx)

      Repo.update_all(from(v in Verdict, where: v.change_request_id == ^counted.id),
        set: [review: %{"items" => 4, "cleared" => 2}]
      )

      {:ok, view, _html} = live(ctx.conn, list_path(ctx))
      assert row_numbers(view) == [counted.number, fresh.number]
      assert has_element?(view, "#review-count-#{fresh.number}", "0 of 0")
      assert has_element?(view, "#review-count-#{counted.number}", "2 of 4")
    end
  end

  describe "merge queue (scenario 1)" do
    defp join_queue!(ctx, number, head, target \\ "main") do
      ctx.sk_conn
      |> post_json(cr_path(ctx.slug, number, "/merge-queue"), %{
        "head" => head,
        "target_branch" => target
      })
      |> json_response(201)
    end

    # Broadcasts a queue change as the Listener does after a join commits,
    # then waits for the debounced refresh.
    defp queue_changed(view, ctx) do
      :erlang.trace(view.pid, true, [:receive])

      Phoenix.PubSub.broadcast(
        GoodFlows.PubSub,
        GoodFlows.MergeQueue.topic(ctx.project.id),
        {:merge_queue_changed, ctx.project.id}
      )

      assert_receive {:trace, _pid, :receive, :refresh}, 2_000
      :erlang.trace(view.pid, false, [:receive])
      render(view)
    end

    defp line(branch), do: ~s(#merge-queue [data-target-branch="#{branch}"])

    defp queue_rows(view, branch) do
      view
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.query(line(branch) <> " tbody tr")
      |> Enum.map(fn row ->
        row
        |> LazyHTML.query("td")
        |> Enum.map(&(&1 |> LazyHTML.text() |> String.split() |> Enum.join(" ")))
      end)
    end

    test "with no lease and no line the page shows no queue", ctx do
      _ = mergeable!(ctx.sk_conn, ctx.slug, sha(1))
      {:ok, view, _html} = live(ctx.conn, list_path(ctx))
      refute has_element?(view, "#merge-queue")
    end

    test "a join shows the holder, the next CR and positions by target without a reload",
         ctx do
      a = mergeable!(ctx.sk_conn, ctx.slug, sha(1))
      b = mergeable!(ctx.sk_conn, ctx.slug, sha(2))
      c = mergeable!(ctx.sk_conn, ctx.slug, sha(3))

      d =
        mergeable!(ctx.sk_conn, ctx.slug, sha(4),
          attrs: %{"target_branch" => "release/2"},
          target: "release/2"
        )

      lease = acquire!(ctx.sk_conn, ctx.slug, a, sha(1), sha(0))
      {:ok, view, _html} = live(ctx.conn, list_path(ctx))
      assert has_element?(view, line("main") <> " #merge-queue-holder-#{a}")
      refute has_element?(view, "#merge-queue-entry-#{b}")

      join_queue!(ctx, b, sha(2))
      join_queue!(ctx, c, sha(3))
      join_queue!(ctx, d, sha(4), "release/2")
      _ = queue_changed(view, ctx)

      assert has_element?(view, line("main") <> " #merge-queue-holder-#{a}", "Merging")
      assert has_element?(view, line("main") <> " #merge-queue-entry-#{b}", "Next")
      assert has_element?(view, line("main") <> " #merge-queue-entry-#{c}")
      refute has_element?(view, line("main") <> " #merge-queue-entry-#{d}")
      assert has_element?(view, line("release/2") <> " #merge-queue-entry-#{d}", "Next")

      expires =
        Calendar.strftime(
          lease["expires_at"] |> DateTime.from_iso8601() |> elem(1),
          "%Y-%m-%d %H:%M UTC"
        )

      assert [
               ["Merging", "#" <> holder, "Lease until " <> ^expires],
               ["1 Next", "#" <> next, "Waiting"],
               ["2", "#" <> second, "Waiting"]
             ] = queue_rows(view, "main")

      assert String.starts_with?(holder, "#{a} ")
      assert String.starts_with?(next, "#{b} ")
      assert String.starts_with?(second, "#{c} ")

      assert [["1 Next", "#" <> only, _turn]] = queue_rows(view, "release/2")
      assert String.starts_with?(only, "#{d} ")

      refute has_element?(view, "#merge-queue button")
      refute has_element?(view, "#merge-queue form")
      refute has_element?(view, "#merge-queue [phx-click]")
    end

    test "leave, promotion and a new lease refresh the queue on project events", ctx do
      a = mergeable!(ctx.sk_conn, ctx.slug, sha(1))
      b = mergeable!(ctx.sk_conn, ctx.slug, sha(2))
      c = mergeable!(ctx.sk_conn, ctx.slug, sha(3))
      lease = acquire!(ctx.sk_conn, ctx.slug, a, sha(1), sha(0))
      join_queue!(ctx, b, sha(2))
      join_queue!(ctx, c, sha(3))
      {:ok, view, _html} = live(ctx.conn, list_path(ctx))

      _ = ctx.sk_conn |> delete(cr_path(ctx.slug, b, "/merge-queue")) |> json_response(200)
      _ = project_event(view, ctx)
      refute has_element?(view, "#merge-queue-entry-#{b}")
      assert [["Merging" | _], ["1 Next", _, "Waiting"]] = queue_rows(view, "main")
      assert has_element?(view, "#merge-queue-entry-#{c}", "Next")

      assert ctx.sk_conn |> release(ctx.slug, lease["id"]) |> response(204)
      _ = project_event(view, ctx)
      refute has_element?(view, "#merge-queue-holder-#{a}")
      assert [["1 Next", "#" <> _, "Turn ready until " <> _]] = queue_rows(view, "main")

      _ = acquire!(ctx.sk_conn, ctx.slug, c, sha(3), sha(0))
      _ = project_event(view, ctx)
      assert [["Merging", "#" <> holder, "Lease until " <> _]] = queue_rows(view, "main")
      assert String.starts_with?(holder, "#{c} ")
    end
  end

  describe "detail" do
    test "the change id links to its stored change only when one is stored", ctx do
      stored = create!(ctx, %{"change_id" => "add-login"})

      # Linked the way a change request opened before changes had to be
      # stored and approved is.
      unstored =
        ctx
        |> create!(%{"source_branch" => "feat/ghost"})
        |> Ecto.Changeset.change(change_id: "add-ghost")
        |> GoodFlows.Repo.update!()

      changes = "/dashboard/accounts/#{ctx.account.slug}/projects/#{ctx.slug}/changes"

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, stored.number))

      assert has_element?(
               view,
               "#details-panel a#change-id-link[href='#{changes}/add-login']",
               "add-login"
             )

      assert has_element?(
               view,
               "header a#header-change-link[href='#{changes}/add-login']",
               "Open change"
             )

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, unstored.number))

      assert has_element?(view, "#details-panel #change-id-tag", "add-ghost")
      refute has_element?(view, "#details-panel a#change-id-link")
      refute has_element?(view, "#details-panel a[href^='#{changes}']")
      refute has_element?(view, "#header-change-link")
    end

    test "needs_review is summarized by kind and each item shows its subject", ctx do
      policy!(ctx.sk_conn, ctx.slug, %{
        "paths" => [%{"glob" => "priv/repo/migrations/**", "outcome" => "needs_review"}]
      })

      cr = create!(ctx)

      facts!(ctx.sk_conn, ctx.slug, cr.number, sha(1),
        files: [file("priv/repo/migrations/1.exs")]
      )

      claims!(ctx.sk_conn, ctx.slug, cr.number, sha(1), %{"cr" => cr.number, "door" => "one_way"})

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      assert has_element?(view, "#header-verdict", "Needs review")
      refute has_element?(view, "#reasons")

      assert has_element?(
               view,
               "#summary-one_way_door[href='#review-group-one_way_door']",
               "1 one-way door"
             )

      assert has_element?(
               view,
               "#summary-sensitive_path[href='#review-group-sensitive_path']",
               "1 sensitive path"
             )

      assert has_element?(view, "#summary-cleared", "0 of 2 cleared")
      refute has_element?(view, "#verdict-panel", "priv/repo/migrations/1.exs")

      path = "#review-group-sensitive_path ##{item_id(ctx, cr.number, "sensitive_path")}-subject"
      assert has_element?(view, path, "priv/repo/migrations/**")
      assert has_element?(view, path, "priv/repo/migrations/1.exs")
      assert has_element?(view, "#review-group-one_way_door", "one-way door")
    end

    test "pending and blocked reasons stay listed; many unmapped files collapse", ctx do
      evidence = %{"required_workflows" => ["ci"]}

      policy!(ctx.sk_conn, ctx.slug, %{
        "evidence" => evidence,
        "coverage" => %{"unmapped_areas" => "needs_review"}
      })

      cr = create!(ctx)

      _ =
        ctx.sk_conn
        |> post_json("/api/v1/projects/#{ctx.slug}/feature-index", %{
          "features" => [feature("lib", ["lib/**"])]
        })
        |> json_response(201)

      paths = for n <- 1..6, do: "scripts/#{n}.sh"
      facts!(ctx.sk_conn, ctx.slug, cr.number, sha(1), files: Enum.map(paths, &file/1))
      claims!(ctx.sk_conn, ctx.slug, cr.number, sha(1), %{"cr" => cr.number})

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      short = String.slice(sha(1), 0, 7)

      assert has_element?(
               view,
               "#verdict-line-pending a[href='#workflow-run-ci']",
               "The ci workflow has not finished"
             )

      refute has_element?(view, "#verdict-panel", "required_workflow_missing")
      refute has_element?(view, "#verdict-panel", "head")

      assert has_element?(
               view,
               "#reasons li[data-rule=required_workflow_missing]",
               "The ci workflow has not finished a run on the latest commit, #{short}."
             )

      assert has_element?(view, "#summary-unmapped_area", "6 changed files without a feature")
      refute has_element?(view, "#reasons", "scripts/1.sh")
      assert has_element?(view, "#review-group-unmapped_area li", "scripts/6.sh")
      assert has_element?(view, "#review-group-unmapped_area-cleared", "0 of 6 cleared")
      assert has_element?(view, "#review-group-unmapped_area-explainer", "feature's paths")

      policy!(
        ctx.sk_conn,
        ctx.slug,
        %{"evidence" => evidence, "coverage" => %{"unmapped_areas" => "blocked"}},
        1
      )

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))
      assert has_element?(view, "#verdict-line-blocked + #verdict-line-pending")
      assert has_element?(view, "#verdict-line-blocked", "6 changed files without a feature")
      refute has_element?(view, "#verdict-line-blocked", "scripts/1.sh")
      assert has_element?(view, "#reason-details:not([open])", "Why it cannot merge yet (7)")

      for path <- paths,
          do: assert(has_element?(view, "#reasons li[data-rule=unmapped_area]", path))

      assert has_element?(view, "#reason-0[data-rule=unmapped_area]")
      assert has_element?(view, "#reason-6[data-rule=required_workflow_missing]")
    end

    test "mergeable says nothing blocks merging; no head says so", ctx do
      cr = create!(ctx)
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))
      assert has_element?(view, "#no-head", "No head yet")

      facts!(ctx.sk_conn, ctx.slug, cr.number, sha(1))
      claims!(ctx.sk_conn, ctx.slug, cr.number, sha(1), %{"cr" => cr.number})
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))
      assert has_element?(view, "#header-verdict", "Mergeable once ready")

      assert has_element?(
               view,
               "#no-reasons",
               "Nothing blocks merging at commit #{String.slice(sha(1), 0, 7)}."
             )

      assert has_element?(view, "#no-items")
      refute has_element?(view, "#verdict-line-needs_review")

      ready!(ctx, cr.number)
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))
      assert has_element?(view, "#header-verdict", "Mergeable")
      refute has_element?(view, "#header-verdict", "once ready")

      merge!(ctx, cr.number)
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      assert has_element?(
               view,
               "#no-reasons",
               "Nothing blocked the merge at commit #{String.slice(sha(1), 0, 7)}."
             )
    end

    test "an unknown or invalid number redirects with Change request not found", ctx do
      for _ <- 1..3, do: create!(ctx)

      for number <- ["999", "0", "abc"] do
        assert {:error, {:live_redirect, %{flash: %{"error" => "Change request not found"}}}} =
                 live(ctx.conn, show_path(ctx, number))
      end
    end

    test "review items: answered and unanswered, cleared count, earlier heads hidden", ctx do
      policy!(ctx.sk_conn, ctx.slug, %{
        "paths" => [%{"glob" => "priv/**", "outcome" => "needs_review"}]
      })

      cr = create!(ctx)
      facts!(ctx.sk_conn, ctx.slug, cr.number, sha(1), files: [file("priv/a.sql")])
      claims!(ctx.sk_conn, ctx.slug, cr.number, sha(1), %{"cr" => cr.number, "door" => "one_way"})
      door = item!(packet(ctx.sk_conn, ctx.slug, cr.number), "one_way_door")

      _ =
        ctx.sk_conn
        |> answer(ctx.slug, cr.number, door["id"], %{"head" => sha(1), "answer" => "approve"})
        |> json_response(201)

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))
      door_id = item_id(ctx, cr.number, "one_way_door")
      path_id = item_id(ctx, cr.number, "sensitive_path")
      assert has_element?(view, "#review-cleared", "1 of 2 cleared")
      assert has_element?(view, "##{door_id}-answer", "by ")

      assert has_element?(
               view,
               "##{path_id}[data-state=open] ##{path_id}-state",
               "Needs an answer"
             )

      assert has_element?(view, "##{door_id}[data-state=cleared] ##{door_id}-state", "Approved")
      assert has_element?(view, "#verdict-line-needs_review", "Needs review")
      refute has_element?(view, "#verdict-line-needs_review", "Cleared")

      path = item!(packet(ctx.sk_conn, ctx.slug, cr.number), "sensitive_path")

      _ =
        ctx.sk_conn
        |> answer(ctx.slug, cr.number, path["id"], %{"head" => sha(1), "answer" => "approve"})
        |> json_response(201)

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))
      assert has_element?(view, "#header-verdict", "Mergeable")
      assert has_element?(view, "#summary-cleared", "2 of 2 cleared")
      assert has_element?(view, "#verdict-line-needs_review", "Cleared")
      refute has_element?(view, "#verdict-line-needs_review", "Needs review")

      facts!(ctx.sk_conn, ctx.slug, cr.number, sha(2), files: [file("priv/a.sql")])
      claims!(ctx.sk_conn, ctx.slug, cr.number, sha(2), %{"cr" => cr.number, "door" => "one_way"})
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))
      assert has_element?(view, "##{door_id}-state", "Needs an answer")
      assert has_element?(view, "#review-cleared", "0 of 2 cleared")
    end

    test "a carried answer names who gave it, when, and the head it came from", ctx do
      patch_id = String.duplicate("a1", 20)
      cr = create!(ctx)
      facts!(ctx.sk_conn, ctx.slug, cr.number, sha(1), patch_id: patch_id)
      claims!(ctx.sk_conn, ctx.slug, cr.number, sha(1), %{"cr" => cr.number, "door" => "one_way"})
      door = item!(packet(ctx.sk_conn, ctx.slug, cr.number), "one_way_door")

      _ =
        ctx.member_sk_conn
        |> answer(ctx.slug, cr.number, door["id"], %{"head" => sha(1), "answer" => "approve"})
        |> json_response(201)

      given_at = ~U[2026-03-04 05:06:07.000000Z]
      Repo.update_all(Answer, set: [inserted_at: given_at])

      %Answer{account_user: %{user: approver}} =
        Repo.one!(from a in Answer, preload: [account_user: :user])

      facts!(ctx.sk_conn, ctx.slug, cr.number, sha(2), patch_id: patch_id, merge_base: sha(9))
      claims!(ctx.sk_conn, ctx.slug, cr.number, sha(2), %{"cr" => cr.number, "door" => "one_way"})

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))
      door_id = item_id(ctx, cr.number, "one_way_door")
      assert has_element?(view, "##{door_id}-state", "Approved")
      assert has_element?(view, "##{door_id}-answer", "by #{approver.email}")
      assert has_element?(view, "##{door_id}-answer", "2026-03-04 05:06 UTC")

      assert has_element?(
               view,
               "##{door_id}-answer",
               "carried from #{String.slice(sha(1), 0, 7)}"
             )

      assert has_element?(view, "#review-cleared", "1 of 1 cleared")
    end

    test "each open item shows its own risk and location", ctx do
      cr = create!(ctx)
      facts!(ctx.sk_conn, ctx.slug, cr.number, sha(1), files: [file("lib/a.ex")])

      claims!(ctx.sk_conn, ctx.slug, cr.number, sha(1), %{
        "cr" => cr.number,
        "left_open" => [
          %{
            "risk" => "Restart loses todos",
            "location" => "app/todos.py:32",
            "affected" => "ops"
          },
          %{"risk" => "Ids can collide", "location" => "app/todos.py:51", "affected" => "users"}
        ],
        "questions" => [
          %{
            "id" => "1",
            "text" => "Keep ids?",
            "options" => ["Yes", "No"],
            "recommendation" => "Yes"
          }
        ]
      })

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      items = packet(ctx.sk_conn, ctx.slug, cr.number)["items"]
      open = Enum.filter(items, &(&1["kind"] == "open_item"))

      expected = [
        {"Restart loses todos", "app/todos.py:32"},
        {"Ids can collide", "app/todos.py:51"}
      ]

      assert length(open) == 2

      for {item, {risk, location}} <- Enum.zip(open, expected) do
        dom = "#item-#{String.replace(item["id"], ":", "-")}-risk"
        assert has_element?(view, dom, risk)
        assert has_element?(view, dom, location)
      end

      assert has_element?(view, "#summary-question[href='#review-group-question']", "1 question")
      assert has_element?(view, "#summary-open_item", "2 open risks")
      refute has_element?(view, "#verdict-panel", "Ids can collide")
    end

    test "failed and not run scenario items show the run's reason and failed step", ctx do
      cr = create!(ctx, %{"change_id" => "add-export"})
      facts!(ctx.sk_conn, ctx.slug, cr.number, sha(1))
      claims!(ctx.sk_conn, ctx.slug, cr.number, sha(1), %{"cr" => cr.number})
      fm = intent_fm("add-export", [scenario("S1", "should"), scenario("S2", "should")])

      digest =
        ctx.sk_conn
        |> post_json(cr_path(ctx.slug, cr.number, "/scenario-sets"), set_body(fm))
        |> json_response(201)
        |> get_in(["data", "digest"])

      _ =
        ctx.sk_conn
        |> post_json(cr_path(ctx.slug, cr.number, "/scenario-sets/intent/approvals"), %{
          "digest" => digest
        })
        |> json_response(201)

      results = [
        %{result("S1", "failed") | "failed_step" => "step 3", "reason" => "Export button 404s"},
        %{result("S2", "not_run") | "reason" => "Needs a second account"}
      ]

      run!(ctx, digest, results, "2026-11-20T10:00:00Z")
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      failed = "##{item_id(ctx, cr.number, "failed_scenario")}-result"
      not_run = "##{item_id(ctx, cr.number, "not_run")}-result"
      assert has_element?(view, failed, "Export button 404s")
      assert has_element?(view, failed, "Failed at step 3")
      assert has_element?(view, not_run, "Needs a second account")
      refute has_element?(view, not_run, "Failed at")

      assert has_element?(
               view,
               "#review-group-failed_scenario a[href='#scenario-intent-S1']",
               "Intent set · scenario S1: Scenario S1"
             )
    end

    test "a merged change request shows no items, the notice and Merged without a lease", ctx do
      cr = create!(ctx)
      one_way!(ctx, cr.number, sha(1))
      merge!(ctx, cr.number)

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      refute has_element?(view, "#review-panel")
      refute has_element?(view, "button[phx-click=open_answer]")
      assert has_element?(view, "#merged-unmergeable-notice", "Needs review")
      assert has_element?(view, "#merged-without-lease", "Merged without a lease")
      refute has_element?(view, "#header-verdict")
      assert has_element?(view, "#verdict-panel", "Verdict at merge")

      assert has_element?(view, "#verdict-line-needs_review", "1 one-way door")
      refute has_element?(view, "#verdict-line-needs_review a")
      assert has_element?(view, "#reason-details", "Every reason at merge (1)")

      assert has_element?(
               view,
               "#reasons li[data-rule=one_way_door]",
               "The change description says this change was hard to undo."
             )

      refute has_element?(view, "#cleared-at-merge")
      assert has_element?(view, "#evidence-panel", "Last computed evidence")
      assert has_element?(view, "#evidence-frozen", "merged")
      assert has_element?(view, "#evidence-panel", "Review count")
      assert has_element?(view, "#evidence-review-count", "0 of 1 cleared")
    end

    test "a mergeable merge folds its cleared needs-review reasons into one line", ctx do
      cr = create!(ctx)
      one_way!(ctx, cr.number, sha(1))
      door = item!(packet(ctx.sk_conn, ctx.slug, cr.number), "one_way_door")

      _ =
        ctx.sk_conn
        |> answer(ctx.slug, cr.number, door["id"], %{"head" => sha(1), "answer" => "approve"})
        |> json_response(201)

      merge!(ctx, cr.number)
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      refute has_element?(view, "#merged-unmergeable-notice")
      refute has_element?(view, "#reasons li[data-outcome=needs_review]")
      assert has_element?(view, "#cleared-at-merge", "Review cleared before merge")
      assert has_element?(view, "#cleared-at-merge", "1 one-way door")
      refute has_element?(view, "#verdict-panel", "one_way_door")
      assert has_element?(view, "#cleared-at-merge", "1 of 1 cleared")
    end

    test "a closed change request shows its last review count as evidence", ctx do
      cr = create!(ctx)
      one_way!(ctx, cr.number, sha(1))
      close!(ctx, cr.number)

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      refute has_element?(view, "#review-panel")
      assert has_element?(view, "#evidence-panel", "Last computed evidence")
      assert has_element?(view, "#evidence-frozen", "closed")
      assert has_element?(view, "#evidence-panel", "Review count")
      assert has_element?(view, "#evidence-review-count", "0 of 1 cleared")
    end

    test "an active change request shows the review count only in Review items", ctx do
      cr = create!(ctx)
      one_way!(ctx, cr.number, sha(1))
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      assert has_element?(view, "#review-cleared", "0 of 1 cleared")
      refute has_element?(view, "#evidence-review-count")
    end

    test "the history lists the opening, then draft to open with who made it", ctx do
      cr = create!(ctx)
      ready!(ctx, cr.number)
      email = Repo.preload(ctx.sk_key, account_user: :user).account_user.user.email

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      assert has_element?(view, "#history-panel #history-opened", "Opened as draft by #{email}")

      ids =
        view
        |> render()
        |> LazyHTML.from_fragment()
        |> LazyHTML.query("#history-panel li")
        |> LazyHTML.attribute("id")

      assert ["history-opened", "history-" <> _ = moved] = ids
      assert has_element?(view, "##{moved}", "Draft")
      assert has_element?(view, "##{moved}", "Open")
      assert has_element?(view, "##{moved}", "by #{email}")
    end

    test "a missing required workflow shows as missing", ctx do
      policy!(ctx.sk_conn, ctx.slug, %{"evidence" => %{"required_workflows" => ["ci"]}})
      cr = create!(ctx)
      facts!(ctx.sk_conn, ctx.slug, cr.number, sha(1))
      claims!(ctx.sk_conn, ctx.slug, cr.number, sha(1), %{"cr" => cr.number})

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))
      assert has_element?(view, "#evidence-panel", "Evidence at head")
      assert has_element?(view, "#workflow-ci", "Missing")
      assert has_element?(view, "#claims-summary", "Two-way door")
    end

    test "an unqualified strict workflow says why and links the run it was judged on", ctx do
      policy!(ctx.sk_conn, ctx.slug, %{
        "evidence" => %{
          "required_workflows" => ["backend"],
          "required_jobs" => %{"backend" => ["lint", "test"]}
        }
      })

      owner = Repo.preload(ctx.sk_key, :account_user).account_user

      {_key, token} =
        api_key_fixture(owner, %{
          type: :private,
          name: GoodFlows.TrustedProducer.name_for(ctx.project.id)
        })

      document = GoodFlows.WorkflowRunFixtures.enforcement_document("E06", "run")

      token
      |> api_conn()
      |> post_json("/api/v1/projects/#{ctx.slug}/workflow-runs", document)
      |> json_response(201)

      cr = create!(ctx)
      head = document["source"]["commit"]
      facts!(ctx.sk_conn, ctx.slug, cr.number, head)
      claims!(ctx.sk_conn, ctx.slug, cr.number, head, %{"cr" => cr.number})

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      assert has_element?(view, "#workflow-backend[data-state=unqualified]", "Unqualified")
      refute has_element?(view, "#workflow-backend .status-badge-primary")
      refute has_element?(view, "#workflow-backend", "Passed")
      assert has_element?(view, "#workflow-backend-detail", "The newest run was cancelled.")

      run_path =
        "/dashboard/accounts/#{ctx.account.slug}/projects/#{ctx.slug}/runs/#{document["run_id"]}"

      assert has_element?(view, ~s(#workflow-backend-run[href="#{run_path}"]), "e0600001")
      refute has_element?(view, "[id^=resolution-workflow-]")
      assert has_element?(view, "#workflow-backend-run", "Judged run e0600001")
    end

    test "a passed run that cannot count is neither counted nor shown as clean evidence", ctx do
      policy!(ctx.sk_conn, ctx.slug, %{
        "evidence" => %{
          "required_workflows" => ["backend"],
          "required_jobs" => %{"backend" => ["lint", "test"]}
        }
      })

      owner = Repo.preload(ctx.sk_key, :account_user).account_user

      {_key, token} =
        api_key_fixture(owner, %{
          type: :private,
          name: GoodFlows.TrustedProducer.name_for(ctx.project.id)
        })

      # Outcome passed, but its floor required only lint.
      document = GoodFlows.WorkflowRunFixtures.enforcement_document("E33", "pass")

      token
      |> api_conn()
      |> post_json("/api/v1/projects/#{ctx.slug}/workflow-runs", document)
      |> json_response(201)

      cr = create!(ctx)
      head = document["source"]["commit"]
      facts!(ctx.sk_conn, ctx.slug, cr.number, head)
      claims!(ctx.sk_conn, ctx.slug, cr.number, head, %{"cr" => cr.number})

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      assert has_element?(view, "#workflow-backend[data-state=unqualified]")
      assert has_element?(view, "#workflow-runs-summary", "0 of 1 required passed")

      assert has_element?(
               view,
               "#workflow-run-backend-uncounted",
               "Cannot count: the newest run did not require every job the policy requires"
             )
    end

    test "a strict workflow with only unverified runs says none can count", ctx do
      policy!(ctx.sk_conn, ctx.slug, %{
        "evidence" => %{
          "required_workflows" => ["backend"],
          "required_jobs" => %{"backend" => ["lint"]}
        }
      })

      document = GoodFlows.WorkflowRunFixtures.enforcement_document("E04", "run")

      ctx.sk_conn
      |> post_json("/api/v1/projects/#{ctx.slug}/workflow-runs", document)
      |> json_response(201)

      cr = create!(ctx)
      facts!(ctx.sk_conn, ctx.slug, cr.number, document["source"]["commit"])

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      assert has_element?(view, "#workflow-backend[data-state=unqualified]")
      assert has_element?(view, "#workflow-backend-detail", "cannot verify who produced its runs")
      refute has_element?(view, "#workflow-backend-run")

      assert has_element?(
               view,
               "#workflow-run-backend-missing",
               "No run that can count: this server cannot verify who produced its runs"
             )
    end

    test "a diff scenario set shows whether it is accepted", ctx do
      policy!(ctx.sk_conn, ctx.slug, %{
        "scenarios" => %{
          "require_approved_intent" => true,
          "diff_only" => "weakening",
          "approver" => "any"
        }
      })

      cr = create!(ctx)
      facts!(ctx.sk_conn, ctx.slug, cr.number, sha(1))
      claims!(ctx.sk_conn, ctx.slug, cr.number, sha(1), %{"cr" => cr.number})

      [_d1, d2] =
        for scenarios <- [
              [scenario("S1"), scenario("S3")],
              [scenario("S1"), scenario("S3", "should")]
            ] do
          ctx.sk_conn
          |> post_json(
            cr_path(ctx.slug, cr.number, "/scenario-sets"),
            set_body(diff_fm(sha(1), scenarios))
          )
          |> json_response(201)
          |> get_in(["data", "digest"])
        end

      doc = run_doc(d2, "diff", sha(1), [result("S1"), result("S3")])

      _ =
        ctx.sk_conn
        |> post_json("/api/v1/projects/#{ctx.slug}/verify-runs", doc)
        |> json_response(201)

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))
      assert has_element?(view, "#scenario-set-diff", "Version 2")
      assert has_element?(view, "#scenario-set-diff", "not accepted")

      weakened = item!(packet(ctx.sk_conn, ctx.slug, cr.number), "diff_set_weakened")
      body = %{"head" => sha(1), "answer" => "approve"}
      _ = ctx.sk_conn |> answer(ctx.slug, cr.number, weakened["id"], body) |> json_response(201)

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))
      assert has_element?(view, "#scenario-set-diff", "Version 2")
      refute has_element?(view, "#scenario-set-diff", "not accepted")
      assert has_element?(view, "#scenario-set-diff", "accepted")
    end

    test "a held lease names its key and expiry; without one, No lease held", ctx do
      number = mergeable!(ctx.sk_conn, ctx.slug, sha(1))
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, number))
      assert has_element?(view, "#no-lease", "No lease held")

      lease = acquire!(ctx.sk_conn, ctx.slug, number, sha(1), sha(0))
      {:ok, expires_at, 0} = DateTime.from_iso8601(lease["expires_at"])
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, number))
      assert has_element?(view, "#lease-held", ctx.sk_key.name)

      assert has_element?(
               view,
               "#lease-held",
               Calendar.strftime(expires_at, "%Y-%m-%d %H:%M UTC")
             )

      Repo.delete_all(Verdict)
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, number))
      assert has_element?(view, "#lease-held", ctx.sk_key.name)
    end
  end

  describe "live refresh" do
    defp graded!(ctx, door) do
      cr = create!(ctx, %{"change_id" => "add-export"})
      facts!(ctx.sk_conn, ctx.slug, cr.number, sha(1))
      claims!(ctx.sk_conn, ctx.slug, cr.number, sha(1), %{"cr" => cr.number, "door" => door})

      digest =
        ctx.sk_conn
        |> post_json(
          cr_path(ctx.slug, cr.number, "/scenario-sets"),
          set_body(intent_fm("add-export"))
        )
        |> json_response(201)
        |> get_in(["data", "digest"])

      _ =
        ctx.sk_conn
        |> post_json(cr_path(ctx.slug, cr.number, "/scenario-sets/intent/approvals"), %{
          "digest" => digest
        })
        |> json_response(201)

      run!(ctx, digest, [result("S1"), result("S2", "not_run")], "2026-11-20T10:00:00Z")
      {cr, digest}
    end

    defp run!(ctx, digest, results, finished_at) do
      doc = run_doc(digest, "intent", sha(1), results, finished_at: finished_at)

      _ =
        ctx.sk_conn
        |> post_json("/api/v1/projects/#{ctx.slug}/verify-runs", doc)
        |> json_response(201)
    end

    test "a verify run that changes the verdict", ctx do
      {cr, digest} = graded!(ctx, "two_way")
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))
      assert has_element?(view, "#header-verdict", "Needs review")

      run!(ctx, digest, [result("S1"), result("S2")], "2026-11-20T11:00:00Z")
      _ = project_event(view, ctx)
      assert has_element?(view, "#header-verdict", "Mergeable")
    end

    test "a verify run that changes the reasons but not the state", ctx do
      {cr, digest} = graded!(ctx, "one_way")
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))
      assert has_element?(view, "#summary-not_run")

      run!(ctx, digest, [result("S1"), result("S2")], "2026-11-20T11:00:00Z")
      _ = project_event(view, ctx)
      assert has_element?(view, "#header-verdict", "Needs review")
      assert has_element?(view, "#summary-one_way_door")
      refute has_element?(view, "#summary-not_run")
    end

    test "a retarget", ctx do
      cr = create!(ctx)
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      _ = ctx.sk_conn |> retarget(ctx.slug, cr.number, "release/2") |> json_response(200)
      _ = project_event(view, ctx)
      assert has_element?(view, "#target-branch", "release/2")
    end

    test "a completed task", ctx do
      cr = create!(ctx)
      one_way!(ctx, cr.number, sha(1))
      door = item!(packet(ctx.sk_conn, ctx.slug, cr.number), "one_way_door")
      body = %{"head" => sha(1), "answer" => "request_change", "note" => "split it"}
      _ = ctx.sk_conn |> answer(ctx.slug, cr.number, door["id"], body) |> json_response(201)

      [task] =
        ctx.sk_conn
        |> get(cr_path(ctx.slug, cr.number, "/tasks"))
        |> json_response(200)
        |> Map.fetch!("data")

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))
      assert has_element?(view, "#task-#{task["id"]}", "split it")

      _ =
        ctx.sk_conn
        |> post(cr_path(ctx.slug, cr.number, "/tasks/#{task["id"]}/done"))
        |> json_response(200)

      _ = project_event(view, ctx)
      refute has_element?(view, "#task-#{task["id"]}")
    end
  end

  describe "answers" do
    # Four unmapped files and one sensitive path at head sha(1).
    defp unmapped!(ctx, head \\ sha(1)) do
      policy!(ctx.sk_conn, ctx.slug, %{
        "paths" => [%{"glob" => "priv/**", "outcome" => "needs_review"}],
        "coverage" => %{"unmapped_areas" => "needs_review"}
      })

      _ =
        ctx.sk_conn
        |> post_json("/api/v1/projects/#{ctx.slug}/feature-index", %{
          "features" => [feature("lib", ["lib/**"]), feature("db", ["priv/**"])]
        })
        |> json_response(201)

      cr = create!(ctx)
      files = for(n <- 1..4, do: file("scripts/#{n}.sh")) ++ [file("priv/a.sql")]
      facts!(ctx.sk_conn, ctx.slug, cr.number, head, files: files)
      claims!(ctx.sk_conn, ctx.slug, cr.number, head, %{"cr" => cr.number})

      items =
        for item <- packet(ctx.sk_conn, ctx.slug, cr.number)["items"],
            item["kind"] == "unmapped_area",
            into: %{},
            do: {hd(item["subject"]), item["id"]}

      {cr, items}
    end

    test "bulk approve approves only the unanswered unmapped files, once", ctx do
      {cr, items} = unmapped!(ctx)
      body = &Map.merge(%{"head" => sha(1)}, &1)

      _ =
        ctx.sk_conn
        |> answer(ctx.slug, cr.number, items["scripts/1.sh"], body.(%{"answer" => "approve"}))
        |> json_response(201)

      _ =
        ctx.sk_conn
        |> answer(
          ctx.slug,
          cr.number,
          items["scripts/2.sh"],
          body.(%{"answer" => "request_change", "note" => "move it"})
        )
        |> json_response(201)

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))
      refute has_element?(view, "#bulk-sensitive_path")

      states =
        view
        |> element("#review-group-unmapped_area")
        |> render()
        |> LazyHTML.from_fragment()
        |> LazyHTML.query("li[data-state]")
        |> LazyHTML.attribute("data-state")

      assert states == ["open", "open", "cleared", "changes"]

      view |> element("#bulk-unmapped_area", "Approve all 2") |> render_click()

      assert has_element?(view, "#bulk-items li", "scripts/3.sh")
      assert has_element?(view, "#bulk-items li", "scripts/4.sh")
      refute has_element?(view, "#bulk-items", "scripts/1.sh")
      refute has_element?(view, "#bulk-items", "scripts/2.sh")

      view |> form("#bulk-form", bulk: %{note: "scripts only"}) |> render_submit()
      refute has_element?(view, "#bulk-dialog")

      bulk =
        Repo.all(from a in Answer, where: is_nil(a.superseded_at) and a.channel == "dashboard")

      assert Enum.sort(Enum.map(bulk, & &1.item_id)) ==
               Enum.sort([items["scripts/3.sh"], items["scripts/4.sh"]])

      assert Enum.all?(bulk, &(&1.answer == "approve" and &1.note == "scripts only"))
      assert Enum.all?(bulk, &(&1.head == sha(1) and &1.account_user_id == ctx.membership.id))

      assert %Answer{answer: "request_change"} =
               Repo.one(
                 from a in Answer,
                   where: a.item_id == ^items["scripts/2.sh"] and is_nil(a.superseded_at)
               )

      assert has_element?(view, "#review-group-unmapped_area-cleared", "3 of 4 cleared")
      assert has_element?(view, "#review-cleared", "3 of 5 cleared")

      events =
        Repo.all(
          from e in GoodFlows.ProjectEvents.Event,
            where: e.type == "answer_recorded" and is_nil(e.actor_key_id)
        )

      assert length(events) == 2
    end

    test "bulk approve stores nothing when the head moved or a listed item was answered", ctx do
      {cr, items} = unmapped!(ctx)
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))
      view |> element("#bulk-unmapped_area") |> render_click()

      _ =
        ctx.sk_conn
        |> answer(ctx.slug, cr.number, items["scripts/3.sh"], %{
          "head" => sha(1),
          "answer" => "request_change",
          "note" => "not this one"
        })
        |> json_response(201)

      _ = project_event(view, ctx)
      assert has_element?(view, "#bulk-items li", "scripts/3.sh")
      view |> form("#bulk-form", bulk: %{note: ""}) |> render_submit()

      assert render(view) =~ "answered meanwhile"
      assert Repo.aggregate(from(a in Answer, where: a.answer == "approve"), :count) == 0

      view |> element("#bulk-unmapped_area", "Approve all 3") |> render_click()
      facts!(ctx.sk_conn, ctx.slug, cr.number, sha(2), files: [file("scripts/1.sh")])
      view |> form("#bulk-form", bulk: %{note: ""}) |> render_submit()

      assert render(view) =~ "A new head was reported"
      assert Repo.aggregate(from(a in Answer, where: a.answer == "approve"), :count) == 0
    end

    test "approve stores the member's answer at the head the page showed", ctx do
      cr = create!(ctx)
      one_way!(ctx, cr.number, sha(1))
      door_id = item_id(ctx, cr.number, "one_way_door")
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))
      assert has_element?(view, "#review-cleared", "0 of 1 cleared")

      view |> element("##{door_id}-approve-note") |> render_click()
      assert has_element?(view, "#answer-dialog #answer-confirm", "Approve")

      _ = project_event(view, ctx)
      assert has_element?(view, "#answer-dialog")

      view |> form("#answer-form", answer: %{note: ""}) |> render_submit()

      refute has_element?(view, "#answer-dialog")
      assert has_element?(view, "##{door_id}-answer", "by #{ctx.user.email}")
      assert has_element?(view, "##{door_id}-state", "Approved")
      assert has_element?(view, "#review-cleared", "1 of 1 cleared")
      assert has_element?(view, "#header-verdict", "Mergeable")

      assert [%Answer{answer: "approve", channel: "dashboard", api_key_id: nil} = stored] =
               Repo.all(Answer)

      assert stored.account_user_id == ctx.membership.id
      assert stored.head == sha(1)
    end

    test "approve is one click and unapprove withdraws it, whoever approved", ctx do
      cr = create!(ctx)
      one_way!(ctx, cr.number, sha(1))
      door_id = item_id(ctx, cr.number, "one_way_door")
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      view |> element("##{door_id}-approve") |> render_click()

      refute has_element?(view, "#answer-dialog")
      assert has_element?(view, "##{door_id}-state", "Approved")
      assert has_element?(view, "#header-verdict", "Mergeable")
      refute has_element?(view, "##{door_id}-approve")
      assert has_element?(view, "##{door_id}-request_change")

      # Another member's approval at the head replaces this member's.
      _ =
        ctx.member_sk_conn
        |> answer(
          ctx.slug,
          cr.number,
          item!(packet(ctx.sk_conn, ctx.slug, cr.number), "one_way_door")["id"],
          %{
            "head" => sha(1),
            "answer" => "approve"
          }
        )
        |> json_response(201)

      _ = project_event(view, ctx)
      view |> element("##{door_id}-unapprove") |> render_click()

      refute has_element?(view, "#answer-dialog")
      assert has_element?(view, "##{door_id}-state", "Needs an answer")
      assert has_element?(view, "##{door_id}-approve")
      assert has_element?(view, "#review-cleared", "0 of 1 cleared")
      assert has_element?(view, "#header-verdict", "Needs review")
      assert Repo.all(from a in Answer, where: is_nil(a.superseded_at)) == []

      assert [%{data: data, actor_membership_id: actor, actor_key_id: nil}] =
               Repo.all(
                 from e in GoodFlows.ProjectEvents.Event, where: e.type == "answer_withdrawn"
               )

      assert actor == ctx.membership.id
      assert data["head"] == sha(1) and data["answer"] == "approve"
      assert data["kind"] == "one_way_door"
    end

    test "approve with note from the menu stores the note", ctx do
      cr = create!(ctx)
      one_way!(ctx, cr.number, sha(1))
      door_id = item_id(ctx, cr.number, "one_way_door")
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      view |> element("##{door_id}-approve-note") |> render_click()
      view |> form("#answer-form", answer: %{note: "ok for v1"}) |> render_submit()

      assert [%Answer{answer: "approve", note: "ok for v1"}] = Repo.all(Answer)
      assert has_element?(view, "##{door_id}-unapprove")
    end

    test "unapprove stores nothing when the head moved or the answer changed", ctx do
      cr = create!(ctx)
      one_way!(ctx, cr.number, sha(1))
      door_id = item_id(ctx, cr.number, "one_way_door")
      raw_id = item!(packet(ctx.sk_conn, ctx.slug, cr.number), "one_way_door")["id"]
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))
      view |> element("##{door_id}-approve") |> render_click()

      _ =
        ctx.member_sk_conn
        |> answer(ctx.slug, cr.number, raw_id, %{
          "head" => sha(1),
          "answer" => "request_change",
          "note" => "not yet"
        })
        |> json_response(201)

      view |> element("##{door_id}-unapprove") |> render_click()

      assert render(view) =~ "answer changed meanwhile"
      assert has_element?(view, "##{door_id}-state", "Change requested")

      assert [%Answer{answer: "request_change"}] =
               Repo.all(from a in Answer, where: is_nil(a.superseded_at))

      view |> element("##{door_id}-approve") |> render_click()
      one_way!(ctx, cr.number, sha(2))
      view |> element("##{door_id}-unapprove") |> render_click()

      assert render(view) =~ "A new head was reported"

      assert %Answer{answer: "approve"} =
               Repo.one(from a in Answer, where: is_nil(a.superseded_at) and a.head == ^sha(1))

      assert Repo.all(
               from e in GoodFlows.ProjectEvents.Event, where: e.type == "answer_withdrawn"
             ) ==
               []
    end

    test "set approvals approve in one click and cannot be withdrawn", ctx do
      policy!(ctx.sk_conn, ctx.slug, %{
        "scenarios" => %{"require_approved_intent" => true, "approver" => "any"}
      })

      number = create_cr(ctx.sk_conn, ctx.slug, %{"change_id" => "add-export"})["number"]

      _ =
        ctx.sk_conn
        |> post_json(
          cr_path(ctx.slug, number, "/scenario-sets"),
          set_body(intent_fm("add-export"))
        )
        |> json_response(201)

      set_id = item_id(ctx, number, "scenario_set_approval")
      raw_id = item!(packet(ctx.sk_conn, ctx.slug, number), "scenario_set_approval")["id"]
      cr = Repo.get_by!(GoodFlows.ChangeRequests.ChangeRequest, number: number)

      assert {:error, :not_found} =
               Review.withdraw(cr, Review.dashboard_actor(ctx.membership), raw_id, cr.head)

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, number))
      view |> element("##{set_id}-approve") |> render_click()

      refute has_element?(view, "#answer-dialog")
      refute has_element?(view, "##{set_id}")
      assert [%Answer{answer: "approve", channel: "dashboard"}] = Repo.all(Answer)
    end

    test "choose drop stores choose with option drop, then Withdraw choice clears it", ctx do
      cr = create!(ctx)

      one_way!(ctx, cr.number, sha(1), %{
        "door" => "two_way",
        "questions" => [
          %{
            "id" => "q1",
            "text" => "Keep it?",
            "options" => ["keep", "drop"],
            "recommendation" => "keep"
          }
        ]
      })

      question_id = item_id(ctx, cr.number, "question")
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      view |> element("##{question_id}-choose") |> render_click()
      view |> form("#answer-form", answer: %{option: "drop", note: ""}) |> render_submit()

      assert [%Answer{answer: "choose", option: "drop", channel: "dashboard"}] = Repo.all(Answer)
      assert has_element?(view, "##{question_id}-answer", "Option drop")
      refute has_element?(view, "##{question_id}-choose")
      assert has_element?(view, "##{question_id}-request_change")
      assert has_element?(view, "##{question_id}-unapprove[aria-label^='Withdraw choice']")

      view |> element("##{question_id}-unapprove") |> render_click()

      assert [%Answer{superseded_at: %DateTime{}}] = Repo.all(Answer)
      refute has_element?(view, "##{question_id}-answer")
      assert has_element?(view, "##{question_id}-choose")
    end

    test "request change with an empty note shows the field error and stores nothing", ctx do
      cr = create!(ctx)
      one_way!(ctx, cr.number, sha(1))
      door_id = item_id(ctx, cr.number, "one_way_door")
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      view |> element("##{door_id}-request_change") |> render_click()
      assert has_element?(view, "#answer-confirm", "Request change")
      view |> form("#answer-form", answer: %{note: ""}) |> render_submit()

      assert has_element?(view, "#answer-dialog #answer_note-error-0", "Write a note")
      assert Repo.aggregate(Answer, :count) == 0
    end

    test "a new head between opening the dialog and confirming stores nothing", ctx do
      cr = create!(ctx)
      one_way!(ctx, cr.number, sha(1))
      door_id = item_id(ctx, cr.number, "one_way_door")
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      view |> element("##{door_id}-approve-note") |> render_click()
      one_way!(ctx, cr.number, sha(2))
      view |> form("#answer-form", answer: %{note: ""}) |> render_submit()

      assert Repo.aggregate(Answer, :count) == 0
      assert render(view) =~ "A new head was reported. Review the items at the new head."
      refute has_element?(view, "#answer-dialog")
      assert has_element?(view, "#details-panel", String.slice(sha(2), 0, 7))
      assert has_element?(view, "##{door_id}-state", "Needs an answer")
    end

    test "the author under other_member sees no actions on the set approval", ctx do
      policy!(ctx.sk_conn, ctx.slug, %{
        "scenarios" => %{"require_approved_intent" => true, "approver" => "other_member"}
      })

      {_key, token} = api_key_fixture(ctx.membership, %{type: :private})
      author = api_conn(token)
      GoodFlows.StoredChangeFixtures.approved_change!(ctx.project, ctx.sk_key, "add-export")
      number = create_cr(author, ctx.slug, %{"change_id" => "add-export"})["number"]

      _ =
        author
        |> post_json(
          cr_path(ctx.slug, number, "/scenario-sets"),
          set_body(intent_fm("add-export"))
        )
        |> json_response(201)

      set_id = item_id(ctx, number, "scenario_set_approval")
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, number))

      assert has_element?(view, "##{set_id}")
      refute has_element?(view, "##{set_id}-approve")
      assert has_element?(view, "##{set_id}-who", "Another member must approve this set")
    end

    test "a plain member under admin sees no actions on the set approval", ctx do
      policy!(ctx.sk_conn, ctx.slug, %{
        "scenarios" => %{"require_approved_intent" => true, "approver" => "admin"}
      })

      number = create_cr(ctx.sk_conn, ctx.slug, %{"change_id" => "add-export"})["number"]

      _ =
        ctx.sk_conn
        |> post_json(
          cr_path(ctx.slug, number, "/scenario-sets"),
          set_body(intent_fm("add-export"))
        )
        |> json_response(201)

      set_id = item_id(ctx, number, "scenario_set_approval")
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, number))

      refute has_element?(view, "##{set_id}-approve")
      refute has_element?(view, "##{set_id}-reject")
      assert has_element?(view, "##{set_id}-who", "An owner or admin must approve this set")

      render_click(view, "open_answer", %{
        "item" => item!(packet(ctx.sk_conn, ctx.slug, number), "scenario_set_approval")["id"],
        "answer" => "approve"
      })

      refute has_element?(view, "#answer-dialog")
      assert Repo.aggregate(Answer, :count) == 0
    end

    test "a policy change to admin between opening the dialog and confirming is refused", ctx do
      policy!(ctx.sk_conn, ctx.slug, %{
        "scenarios" => %{"require_approved_intent" => true, "approver" => "any"}
      })

      number = create_cr(ctx.sk_conn, ctx.slug, %{"change_id" => "add-export"})["number"]

      _ =
        ctx.sk_conn
        |> post_json(
          cr_path(ctx.slug, number, "/scenario-sets"),
          set_body(intent_fm("add-export"))
        )
        |> json_response(201)

      set_id = item_id(ctx, number, "scenario_set_approval")
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, number))
      view |> element("##{set_id}-approve-note") |> render_click()

      policy!(
        ctx.sk_conn,
        ctx.slug,
        %{"scenarios" => %{"require_approved_intent" => true, "approver" => "admin"}},
        1
      )

      view |> form("#answer-form", answer: %{note: ""}) |> render_submit()

      assert render(view) =~ "You can&#39;t answer this item"
      refute has_element?(view, "#answer-dialog")
      assert has_element?(view, "##{set_id}-who", "An owner or admin must approve this set")
      assert Repo.aggregate(Answer, :count) == 0
    end

    test "a close between opening the dialog and confirming stores nothing", ctx do
      cr = create!(ctx)
      one_way!(ctx, cr.number, sha(1))
      door_id = item_id(ctx, cr.number, "one_way_door")
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      view |> element("##{door_id}-approve-note") |> render_click()
      close!(ctx, cr.number)
      view |> form("#answer-form", answer: %{note: ""}) |> render_submit()

      assert render(view) =~ "This change request is no longer open"
      refute has_element?(view, "#answer-dialog")
      refute has_element?(view, "#review-panel")
      assert Repo.aggregate(Answer, :count) == 0
    end

    test "an item gone at the same head gets its own flash and stores nothing", ctx do
      policy!(ctx.sk_conn, ctx.slug, %{
        "paths" => [%{"glob" => "priv/**", "outcome" => "needs_review"}]
      })

      cr = create!(ctx)
      facts!(ctx.sk_conn, ctx.slug, cr.number, sha(1), files: [file("priv/a.sql")])
      claims!(ctx.sk_conn, ctx.slug, cr.number, sha(1), %{"cr" => cr.number})
      path_id = item_id(ctx, cr.number, "sensitive_path")
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      view |> element("##{path_id}-approve-note") |> render_click()
      policy!(ctx.sk_conn, ctx.slug, %{"paths" => []}, 1)
      view |> form("#answer-form", answer: %{note: ""}) |> render_submit()

      html = render(view)
      assert html =~ "This item no longer needs an answer at this head."
      refute html =~ "A new head was reported"
      refute has_element?(view, "#answer-dialog")
      refute has_element?(view, "##{path_id}")
      assert has_element?(view, "#details-panel", String.slice(sha(1), 0, 7))
      assert Repo.aggregate(Answer, :count) == 0
    end
  end

  describe "evidence panels" do
    defp head!(ctx, attrs \\ %{}) do
      cr = create!(ctx, attrs)
      facts!(ctx.sk_conn, ctx.slug, cr.number, sha(1))
      claims!(ctx.sk_conn, ctx.slug, cr.number, sha(1), %{"cr" => cr.number})
      cr
    end

    defp set!(ctx, number, body) do
      ctx.sk_conn
      |> post_json(cr_path(ctx.slug, number, "/scenario-sets"), body)
      |> json_response(201)
      |> get_in(["data", "digest"])
    end

    defp approve_set!(ctx, number, digest) do
      ctx.sk_conn
      |> post_json(cr_path(ctx.slug, number, "/scenario-sets/intent/approvals"), %{
        "digest" => digest
      })
      |> json_response(201)
    end

    defp verify!(ctx, digest, source, results, opts \\ []) do
      doc = run_doc(digest, source, sha(1), results, opts)

      _ =
        ctx.sk_conn
        |> post_json("/api/v1/projects/#{ctx.slug}/verify-runs", doc)
        |> json_response(201)

      doc["run_id"]
    end

    defp workflow!(ctx, workflow, outcome, started_at, extra \\ %{}, opts \\ []) do
      doc =
        sha(1)
        |> run_document(outcome, [workflow: workflow, started_at: started_at] ++ opts)
        |> Map.merge(extra)

      _ =
        ctx.sk_conn
        |> post_json("/api/v1/projects/#{ctx.slug}/workflow-runs", doc)
        |> json_response(201)

      doc["run_id"]
    end

    defp short_id(id), do: String.slice(id, 0, 7)

    test "graded sets show status, revision, baseline, the run and each result", ctx do
      policy!(ctx.sk_conn, ctx.slug, %{
        "scenarios" => %{"require_approved_intent" => true, "approver" => "any"}
      })

      cr = head!(ctx, %{"change_id" => "add-export"})
      intent = set!(ctx, cr.number, set_body(intent_fm("add-export", [scenario("S1")])))
      approve_set!(ctx, cr.number, intent)

      diff =
        set!(
          ctx,
          cr.number,
          set_body(diff_fm(sha(1), [scenario("retry-backoff"), scenario("D2", "should")]))
        )

      intent_run = verify!(ctx, intent, "intent", [result("S1")])
      diff_run = verify!(ctx, diff, "diff", [result("retry-backoff", "failed"), result("D2")])

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      assert has_element?(view, "#qa-set-intent-status", "Approved")
      refute has_element?(view, "#qa-set-intent-not-graded")
      assert has_element?(view, "#qa-set-intent-version", "v1")
      assert has_element?(view, "#qa-set-intent-run", short_id(intent_run))
      assert has_element?(view, "#qa-set-intent-uploaded", "Key #{ctx.sk_key.name}")
      assert has_element?(view, "#qa-set-diff-status", "Not accepted")
      assert has_element?(view, "#qa-set-diff-revision", "Names the head")
      assert has_element?(view, "#qa-set-diff-revision", "baseline v1")
      assert has_element?(view, "#qa-set-diff-run", short_id(diff_run))
      assert has_element?(view, "#qa-set-diff", "Must 0/1")
      assert has_element?(view, "#scenario-diff-retry-backoff", "Scenario retry-backoff")
      assert has_element?(view, "#scenario-diff-retry-backoff", "Must")
      assert has_element?(view, "#scenario-diff-retry-backoff", "Failed")
      assert has_element?(view, "#scenario-diff-D2", "Passed")
      assert has_element?(view, "#qa-set-diff-decisions", "No decisions on this version.")

      for run_id <- [intent_run, diff_run] do
        assert has_element?(view, "#verify-run-#{run_id} [data-mark=counts]", "Counts")
      end
    end

    test "an unapproved intent set is not graded and lists a dashboard rejection", ctx do
      policy!(ctx.sk_conn, ctx.slug, %{"scenarios" => %{"require_approved_intent" => true}})
      cr = head!(ctx, %{"change_id" => "add-export"})
      digest = set!(ctx, cr.number, set_body(intent_fm("add-export", [scenario("S1")])))
      run_id = verify!(ctx, digest, "intent", [result("S1")])

      {:ok, {:created, _decision}} =
        Repo.transaction(fn ->
          ScenarioSets.record_decision(
            ChangeRequests.lock_active(cr),
            Review.dashboard_actor(ctx.membership),
            %{decision: "reject", digest: digest, note: "Check Retry-After"}
          )
        end)

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      assert has_element?(view, "#qa-set-intent-status", "Not approved")
      assert has_element?(view, "#qa-set-intent-not-graded", "Not graded")
      assert has_element?(view, "#qa-set-intent-not-graded-note", "approved")
      assert has_element?(view, "#scenario-intent-S1", "No result")
      assert has_element?(view, "#qa-set-intent-run", "No counted run")
      assert has_element?(view, "#verify-run-#{run_id}", "Intent set not approved")

      decisions = "#qa-set-intent-decisions"
      assert has_element?(view, decisions, "Rejected by #{ctx.user.email}")
      assert has_element?(view, decisions, "dashboard")
      assert has_element?(view, decisions, "Check Retry-After")
    end

    test "an approval with the change names the change version and the member who moved it",
         ctx do
      policy!(ctx.sk_conn, ctx.slug, %{"scenarios" => %{"require_approved_intent" => true}})
      {key, _token} = api_key_fixture(ctx.membership, %{type: :private})
      pusher = user_fixture()

      {pusher_key, _token} =
        api_key_fixture(account_user_fixture(ctx.account, pusher), %{type: :private})

      body =
        set_body(intent_fm("add-export", [scenario("S1")]),
          body: "# QA scenarios\n\n## Scenarios\n\n### S1. Scenario S1\n"
        )

      GoodFlows.StoredChangeFixtures.store_change!(ctx.project, pusher_key, "add-export",
        files: %{
          "change.md" => GoodFlows.StoredChangeFixtures.change_md("add-export"),
          "qa-scenarios.md" => body["content"]
        }
      )

      {:ok, _change} =
        GoodFlows.StoredChanges.move(ctx.project, key, "add-export", %{
          "to" => "ready_for_agent",
          "version" => 1
        })

      cr = head!(ctx, %{"change_id" => "add-export"})
      digest = set!(ctx, cr.number, Map.put(body, "approval", "change"))
      assert [decision] = ScenarioSets.decisions(cr, digest)
      assert decision.channel == "change"

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      line = "#qa-set-intent-decisions #decision-#{decision.id}"
      assert has_element?(view, line, "Approved with change add-export v1")
      assert has_element?(view, line, "moved to Ready for agent by #{ctx.user.email}")
      refute has_element?(view, "#qa-set-intent-decisions", pusher.email)
      refute has_element?(view, "#qa-set-intent-decisions", "pushed by")
      assert has_element?(view, "#decision-#{decision.id}-channel", "· change ·")
      refute has_element?(view, "#qa-set-intent-decisions", "Approved by")
      assert has_element?(view, "#qa-set-intent-status", "Approved")

      Repo.update_all(
        from(d in ScenarioSets.Decision, where: d.id == ^decision.id),
        set: [change_id: nil, change_version: nil]
      )

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      assert has_element?(
               view,
               line,
               "Approved with the change, moved to Ready for agent by #{ctx.user.email}"
             )

      refute has_element?(view, "#qa-set-intent-decisions", pusher.email)
      refute has_element?(view, "#qa-set-intent-decisions", "Approved by")

      Repo.update_all(
        from(d in ScenarioSets.Decision, where: d.id == ^decision.id),
        set: [change_id: "add-export", change_version: nil]
      )

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      assert has_element?(
               view,
               line,
               "Approved with the change, moved to Ready for agent by #{ctx.user.email}"
             )

      refute has_element?(view, line, " v")
    end

    # accept-covering-scenarios-after-approval, QA scenario 12.
    test "a change approval lists the scenarios added after the approval, and one with none lists none",
         ctx do
      policy!(ctx.sk_conn, ctx.slug, %{"scenarios" => %{"require_approved_intent" => true}})
      {key, _token} = api_key_fixture(ctx.membership, %{type: :private})

      ctx.sk_conn
      |> put_json("/api/v1/projects/#{ctx.slug}/specs", %{
        "commit" => String.duplicate("a", 40),
        "files" => %{
          "goodflows/specs/exports/spec.md" =>
            "# exports Specification\n\n## Purpose\n\nExports.\n\n## Requirements\n"
        },
        "archived" => []
      })
      |> json_response(201)

      entry = fn id, name ->
        ~s(  - id: #{id}\n    name: "#{name}"\n    priority: must\n) <>
          ~s(    covers:\n      - capability: "exports"\n        requirement: "Export is audited"\n) <>
          "        implied: true\n"
      end

      s1 = "### 1. Export writes an audit entry (Must)\n\n1. Export a list.\n"
      s3 = "### 3. Export of a deleted user (Must)\n\n1. Export a deleted user's list.\n"

      qa = fn entries, sections ->
        "---\nformat: qa-scenarios/2\nsource: intent\nchange: \"add-x\"\nspecs: uncommitted\n" <>
          "review: null\nscenarios:\n" <>
          Enum.join(entries) <> "---\n\n# QA: add-x\n\n## Scenarios\n\n" <> Enum.join(sections)
      end

      f = qa.([entry.(1, "Export writes an audit entry")], [s1])

      f3 =
        qa.(
          [entry.(1, "Export writes an audit entry"), entry.(3, "Export of a deleted user")],
          [s1 <> "\n", s3]
        )

      GoodFlows.StoredChangeFixtures.store_change!(ctx.project, ctx.sk_key, "add-x",
        files: %{
          "change.md" =>
            GoodFlows.StoredChangeFixtures.change_md(
              "add-x",
              "capabilities: [exports]\n" <>
                "decisions:\n" <>
                "  - {id: D1, question: \"Audit?\", answer: \"Yes\", by: user, why: \"Asked\"}\n"
            ),
          "qa-scenarios.md" => f,
          "specs/exports/spec.md" => """
          ## ADDED Requirements

          ### Requirement: Export is audited
          Refs: D1
          Every export SHALL write an audit entry.

          #### Scenario: Audit entry written
          - **WHEN** a member exports a list
          - **THEN** an audit entry names the member
          """
        }
      )

      {:ok, _change} =
        GoodFlows.StoredChanges.move(ctx.project, key, "add-x", %{
          "to" => "ready_for_agent",
          "version" => 1
        })

      cr = head!(ctx, %{"change_id" => "add-x"})
      digest = fn text -> :sha256 |> :crypto.hash(text) |> Base.encode16(case: :lower) end

      upload = fn content, sections ->
        set!(ctx, cr.number, %{
          "content" => content,
          "sections" => for({id, text} <- sections, do: %{"id" => id, "sha256" => digest.(text)}),
          "approval" => "change"
        })
      end

      f_digest = upload.(f, [{"1", s1}])
      f3_digest = upload.(f3, [{"1", s1 <> "\n"}, {"3", s3}])
      assert [exact] = ScenarioSets.decisions(cr, f_digest)
      assert [added] = ScenarioSets.decisions(cr, f3_digest)
      assert added.added_scenarios == ["3"]

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      line = "#qa-set-intent-decisions #decision-#{added.id}"
      assert has_element?(view, line, "Approved with change add-x v1")
      assert has_element?(view, line, "moved to Ready for agent by #{ctx.user.email}")
      assert has_element?(view, "#decision-#{added.id}-added", "Added after the approval")
      assert has_element?(view, "#decision-#{added.id}-added", "3")
      refute has_element?(view, "#decision-#{added.id}-added", "1")

      ^f_digest = upload.(f, [{"1", s1}])
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      assert has_element?(view, "#qa-set-intent-decisions #decision-#{exact.id}", "add-x v1")
      refute has_element?(view, "#decision-#{exact.id}-added")
      refute has_element?(view, "#qa-set-intent-decisions", "Added after the approval")
    end

    test "without require_approved_intent, the intent set shows no approval state", ctx do
      cr = head!(ctx, %{"change_id" => "add-export"})
      _v1 = set!(ctx, cr.number, set_body(intent_fm("add-export", [scenario("S1")])))
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      assert has_element?(view, "#qa-set-intent")
      refute has_element?(view, "#qa-set-intent-status")
      refute has_element?(view, "#qa-set-intent-not-graded")
      refute has_element?(view, "#qa-set-intent-decide")
      refute has_element?(view, "#qa-set-intent-who")
      refute has_element?(view, "#scenario-set-intent", "approved")
    end

    test "a member approves the intent set version shown, and a new version asks again", ctx do
      policy!(ctx.sk_conn, ctx.slug, %{"scenarios" => %{"require_approved_intent" => true}})
      cr = head!(ctx, %{"change_id" => "add-export"})
      v1 = set!(ctx, cr.number, set_body(intent_fm("add-export", [scenario("S1")])))
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      assert has_element?(view, "#qa-set-intent-decide-trigger", "Decide on v1")
      assert has_element?(view, "#qa-set-intent-decide", "1 must scenario")
      assert has_element?(view, "#qa-set-intent-decide", short_id(v1))

      view
      |> form("#qa-set-intent-decision-form")
      |> render_submit(%{"answer" => "approve"})

      assert has_element?(view, "#qa-set-intent-status", "Approved")
      refute has_element?(view, "#qa-set-intent-decide")
      assert has_element?(view, "#qa-set-intent-decisions", "Approved by #{ctx.user.email}")
      assert has_element?(view, "#qa-set-intent-decisions", "dashboard")
      assert [%{decision: "approve", channel: "dashboard"}] = ScenarioSets.decisions(cr, v1)

      _v2 =
        set!(ctx, cr.number, set_body(intent_fm("add-export", [scenario("S1"), scenario("S2")])))

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))
      assert has_element?(view, "#qa-set-intent-status", "Not approved")
      assert has_element?(view, "#qa-set-intent-approve", "Approve v2")
    end

    test "rejecting needs a note, and a set replaced while open is not decided", ctx do
      policy!(ctx.sk_conn, ctx.slug, %{"scenarios" => %{"require_approved_intent" => true}})
      cr = head!(ctx, %{"change_id" => "add-export"})
      v1 = set!(ctx, cr.number, set_body(intent_fm("add-export", [scenario("S1")])))
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      view
      |> form("#qa-set-intent-decision-form", %{"set_decision" => %{"note" => " "}})
      |> render_submit(%{"answer" => "reject"})

      assert has_element?(view, "#qa-set-intent-decide", "Write a note")
      assert ScenarioSets.decisions(cr, v1) == []

      _v2 = set!(ctx, cr.number, set_body(intent_fm("add-export", [scenario("S2")])))

      # The popover still holds v1's digest, as a page that hasn't reloaded yet would.
      render_submit(view, "decide_set", %{
        "answer" => "reject",
        "digest" => v1,
        "set_decision" => %{"note" => "Too thin"}
      })

      assert has_element?(view, "#flash-error", "The scenario set changed")
      assert ScenarioSets.decisions(cr, v1) == []
      assert has_element?(view, "#qa-set-intent-approve", "Approve v2")
    end

    test "a member the approver rule excludes sees who may approve instead", ctx do
      policy!(ctx.sk_conn, ctx.slug, %{
        "scenarios" => %{"require_approved_intent" => true, "approver" => "other_member"}
      })

      {_key, token} = api_key_fixture(ctx.membership, %{type: :private})
      author = api_conn(token)
      GoodFlows.StoredChangeFixtures.approved_change!(ctx.project, ctx.sk_key, "add-export")
      number = create_cr(author, ctx.slug, %{"change_id" => "add-export"})["number"]

      _ =
        author
        |> post_json(
          cr_path(ctx.slug, number, "/scenario-sets"),
          set_body(intent_fm("add-export"))
        )
        |> json_response(201)

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, number))

      refute has_element?(view, "#qa-set-intent-decide")
      assert has_element?(view, "#qa-set-intent-who", "Another member must approve this set")
    end

    test "a graded intent set with only a dirty run shows No result", ctx do
      policy!(ctx.sk_conn, ctx.slug, %{
        "scenarios" => %{"require_approved_intent" => true, "approver" => "any"}
      })

      cr = head!(ctx, %{"change_id" => "add-export"})
      digest = set!(ctx, cr.number, set_body(intent_fm("add-export", [scenario("S1")])))
      approve_set!(ctx, cr.number, digest)
      dirty = verify!(ctx, digest, "intent", [result("S1")], dirty: true)

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      assert has_element?(view, "#qa-set-intent-status", "Approved")
      refute has_element?(view, "#qa-set-intent-not-graded")
      assert has_element?(view, "#scenario-intent-S1", "No result")
      assert has_element?(view, "#qa-set-intent-run", "No counted run")
      assert has_element?(view, "#verify-run-#{dirty}", "Dirty tree")
    end

    test "verify runs: Counts, Dirty tree and Older set version, newest first", ctx do
      cr = head!(ctx, %{"change_id" => "add-export"})
      fm = intent_fm("add-export", [scenario("S1")])
      v1 = set!(ctx, cr.number, set_body(fm))
      older = verify!(ctx, v1, "intent", [result("S1")], finished_at: "2026-11-20T09:00:00Z")
      v2 = set!(ctx, cr.number, set_body(fm, body: "edited\n"))
      counted = verify!(ctx, v2, "intent", [result("S1")], finished_at: "2026-11-20T10:00:00Z")

      dirty =
        verify!(ctx, v2, "intent", [result("S1", "failed")],
          finished_at: "2026-11-20T11:00:00Z",
          dirty: true
        )

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      assert has_element?(view, "#verify-run-#{counted} [data-mark=counts]", "Counts")
      assert has_element?(view, "#verify-run-#{dirty}", "Dirty tree")
      assert has_element?(view, "#verify-run-#{dirty}", "0 passed · 1 failed · 0 not run")
      assert has_element?(view, "#verify-run-#{older}", "Older set version")
      assert has_element?(view, "#verify-run-#{older}", "Intent v1")
      assert has_element?(view, "#verify-run-#{counted}", "Intent v2")

      ids =
        view
        |> render()
        |> LazyHTML.from_fragment()
        |> LazyHTML.query("#verify-runs tr")
        |> LazyHTML.attribute("id")

      assert ids == Enum.map([dirty, counted, older], &"verify-run-#{&1}")
    end

    test "workflow runs: required, missing and other rows, and the CI link", ctx do
      policy!(ctx.sk_conn, ctx.slug, %{
        "evidence" => %{"required_workflows" => ["ci", "e2e", "lint"]}
      })

      cr = head!(ctx)
      url = "https://github.com/acme/web/actions/runs/1"
      ci = %{"provider" => "github_actions", "event" => "push", "attempt" => 2, "url" => url}
      _failed = workflow!(ctx, "ci", "failed", "2026-11-05T10:00:00Z")
      passed = workflow!(ctx, "ci", "passed", "2026-11-05T11:00:00Z", %{"ci" => ci})
      _dirty = workflow!(ctx, "ci", "failed", "2026-11-05T12:00:00Z", %{}, dirty: true)
      _lint = workflow!(ctx, "lint", "passed", "2026-11-05T10:00:00Z")

      _perf =
        workflow!(ctx, "nightly-perf", "passed", "2026-11-05T10:00:00Z", %{
          "ci" => %{"provider" => "github_actions", "event" => "schedule"}
        })

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      ids =
        view
        |> render()
        |> LazyHTML.from_fragment()
        |> LazyHTML.query("#workflow-runs tr")
        |> LazyHTML.attribute("id")

      assert ids ==
               ~w(workflow-run-ci workflow-run-e2e workflow-run-lint workflow-run-nightly-perf)

      assert has_element?(view, "#workflow-run-ci", "Required")
      assert has_element?(view, "#workflow-run-ci", "Passed")
      assert has_element?(view, "#workflow-run-ci", "push · attempt 2")
      assert has_element?(view, ~s(#workflow-run-ci-ci[href="#{url}"]))
      assert has_element?(view, "#workflow-run-e2e", "Required")
      assert has_element?(view, "#workflow-run-e2e", "Missing")
      assert has_element?(view, "#workflow-run-e2e-missing", "No clean run of this workflow")
      refute has_element?(view, "#workflow-run-e2e", "None")
      assert has_element?(view, "#workflow-runs-summary", "2 of 3 required passed")
      assert has_element?(view, "#workflow-runs-summary", String.slice(sha(1), 0, 7))
      assert has_element?(view, "#workflow-run-lint", "Local run")
      assert has_element?(view, "#workflow-run-nightly-perf", "Not required")
      assert has_element?(view, "#workflow-run-nightly-perf", "No CI link")
      assert passed in (ChangeRequests.verdict(cr).inputs["required_workflows"] |> Map.values())

      run_path = "/dashboard/accounts/#{ctx.account.slug}/projects/#{ctx.slug}/runs/#{passed}"
      assert has_element?(view, ~s(#workflow-run-ci-link[href="#{run_path}"]))
    end

    test "the slug breadcrumb links to the project overview on both pages", ctx do
      cr = create!(ctx)
      overview = "/dashboard/accounts/#{ctx.account.slug}/projects/#{ctx.slug}"

      for path <- [list_path(ctx), show_path(ctx, cr.number)] do
        {:ok, view, _html} = live(ctx.conn, path)
        assert has_element?(view, ~s(nav[aria-label="Breadcrumb"] a[href="#{overview}"]), "web")
      end
    end

    test "a merged change request shows frozen panels with Counts and Not counted", ctx do
      policy!(ctx.sk_conn, ctx.slug, %{"evidence" => %{"required_workflows" => ["ci"]}})
      cr = head!(ctx)
      diff = set!(ctx, cr.number, set_body(diff_fm(sha(1), [scenario("D1")])))
      counted = verify!(ctx, diff, "diff", [result("D1")], finished_at: "2026-11-20T10:00:00Z")

      dirty =
        verify!(ctx, diff, "diff", [result("D1")],
          finished_at: "2026-11-20T11:00:00Z",
          dirty: true
        )

      _ci = workflow!(ctx, "ci", "passed", "2026-11-05T10:00:00Z")
      merge!(ctx, cr.number)

      late = verify!(ctx, diff, "diff", [result("D1")], finished_at: "2026-11-20T12:00:00Z")
      _perf = workflow!(ctx, "nightly-perf", "passed", "2026-11-05T11:00:00Z")

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      refute has_element?(view, "#verify-run-#{late}")
      refute has_element?(view, "#workflow-run-nightly-perf")

      assert has_element?(view, "#qa-frozen", "Nothing updates it now")
      assert has_element?(view, "#workflow-runs-frozen", "Nothing updates them now")
      assert has_element?(view, "#qa-set-diff-version", "v1")
      assert has_element?(view, "#scenario-diff-D1", "Passed")
      assert has_element?(view, "#verify-run-#{counted} [data-mark=counts]", "Counts")
      assert has_element?(view, "#verify-run-#{dirty} [data-mark=not_counted]", "Not counted")
      refute has_element?(view, "#verify-runs", "Dirty tree")
      assert has_element?(view, "#workflow-run-ci", "Passed")
    end

    test "a frozen panel keeps its runs after more than 50 later runs on its digest", ctx do
      cr = head!(ctx)
      diff = set!(ctx, cr.number, set_body(diff_fm(sha(1), [scenario("D1")])))
      counted = verify!(ctx, diff, "diff", [result("D1")], finished_at: "2026-11-20T10:00:00Z")
      merge!(ctx, cr.number)

      for i <- 1..51 do
        second = String.pad_leading("#{i}", 2, "0")
        _ = verify!(ctx, diff, "diff", [result("D1")], finished_at: "2026-11-21T10:00:#{second}Z")
      end

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      assert has_element?(view, "#verify-run-#{counted} [data-mark=counts]", "Counts")
      refute has_element?(view, "#no-verify-runs")
      assert has_element?(view, "#qa-set-diff-run", "Finished")
    end

    test "a closed change request shows frozen panels with Counts and Not counted", ctx do
      cr = head!(ctx)
      diff = set!(ctx, cr.number, set_body(diff_fm(sha(1), [scenario("D1")])))
      counted = verify!(ctx, diff, "diff", [result("D1")], finished_at: "2026-11-20T10:00:00Z")

      dirty =
        verify!(ctx, diff, "diff", [result("D1")],
          finished_at: "2026-11-20T11:00:00Z",
          dirty: true
        )

      _smoke = workflow!(ctx, "smoke", "passed", "2026-11-05T10:00:00Z")
      close!(ctx, cr.number)

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      assert has_element?(view, "#qa-frozen", "closed")
      assert has_element?(view, "#workflow-runs-frozen")
      assert has_element?(view, "#scenario-diff-D1", "Passed")
      assert has_element?(view, "#verify-run-#{counted} [data-mark=counts]", "Counts")
      assert has_element?(view, "#verify-run-#{dirty} [data-mark=not_counted]", "Not counted")
      refute has_element?(view, "#verify-runs", "Dirty tree")
      assert has_element?(view, "#workflow-run-smoke", "Not required")
    end

    test "a non-required workflow run and a dirty verify run appear without a reload", ctx do
      cr = head!(ctx)
      diff = set!(ctx, cr.number, set_body(diff_fm(sha(1), [scenario("D1")])))
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))
      assert has_element?(view, "#no-workflow-runs")
      assert has_element?(view, "#no-verify-runs")

      _perf = workflow!(ctx, "nightly-perf", "passed", "2026-11-05T10:00:00Z")
      _ = project_event(view, ctx)
      assert has_element?(view, "#workflow-run-nightly-perf", "Not required")

      dirty = verify!(ctx, diff, "diff", [result("D1")], dirty: true)
      _ = project_event(view, ctx)
      assert has_element?(view, "#verify-run-#{dirty}", "Dirty tree")
    end
  end

  describe "scenario details" do
    defp set_body_with_cli_digests(fm, texts \\ %{}) do
      pieces =
        for s <- fm["scenarios"] do
          id = to_string(s["id"])
          {id, "### #{id}. #{s["name"]} (Must)\n\n#{Map.get(texts, id, "Why: #{id}.")}\n\n"}
        end

      body = "# QA\n\n## Scenarios\n\n" <> Enum.map_join(pieces, "", &elem(&1, 1))

      sections =
        for {id, piece} <- pieces,
            do: %{
              "id" => id,
              "sha256" => :sha256 |> :crypto.hash(piece) |> Base.encode16(case: :lower)
            }

      %{"content" => set_content(fm, body), "sections" => sections}
    end

    defp upload_set!(ctx, number, body) do
      ctx.sk_conn
      |> post_json(cr_path(ctx.slug, number, "/scenario-sets"), body)
      |> json_response(201)
      |> get_in(["data", "digest"])
    end

    defp head_cr!(ctx, attrs \\ %{}) do
      cr = create!(ctx, attrs)
      facts!(ctx.sk_conn, ctx.slug, cr.number, sha(1))
      claims!(ctx.sk_conn, ctx.slug, cr.number, sha(1), %{"cr" => cr.number})
      cr
    end

    defp final_run!(ctx, digest, source, results, artifacts \\ []) do
      doc = run_doc(digest, source, sha(1), results, artifacts: Enum.map(artifacts, &elem(&1, 0)))

      {:ok, %{run: run, uploads: uploads}} =
        GoodFlows.VerifyRuns.ingest(ctx.account, ctx.project, ctx.sk_key, doc)

      for {upload, {_declared, bytes}} <- Enum.zip(uploads, artifacts),
          do: :ok = Fake.put(upload.upload_url, upload.upload_headers, bytes)

      if artifacts != [],
        do: {:ok, _final} = GoodFlows.VerifyRuns.commit(ctx.project, ctx.sk_key, run.run_id)

      run
    end

    defp nested_objects(depth),
      do: String.duplicate(~s({"a":), depth) <> "1" <> String.duplicate("}", depth)

    # The page with failed scenario S1's row open. `files` are the run's
    # artifacts, `{id, path, content_type, bytes}`; `ids` is the evidence order.
    defp evidence_row!(ctx, ids, files) do
      cr = head_cr!(ctx)
      fm = diff_fm(sha(1), [scenario("S1")])
      digest = upload_set!(ctx, cr.number, set_body_with_cli_digests(fm))

      artifacts =
        for {id, path, type, bytes} <- files,
            do: {%{artifact(id, bytes, type) | "path" => path}, bytes}

      run = final_run!(ctx, digest, "diff", [result("S1", "failed", ids)], artifacts)
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))
      toggle(view, "diff", "S1")
      {view, run}
    end

    defp toggle(view, source, id),
      do: view |> element("#scenario-#{source}-#{id}-toggle") |> render_click()

    @steps """
    Why: an update that wipes the fields it was not sent would lose the title.

    1. Send `PATCH /todos/1` with `{"done":true}`.
       - Expect: status `200`.
    2. Click **Save** and enter `-1` in **Quantity**.
       - Expect: the title is kept.
    3. Send `GET /todos/1`.
       - Expect: body `{"id":1,"title":"buy milk","done":true}`.
    4. Reload the list page.
       - Expect: the todo shows as done with its title.
    """

    test "a row opens and closes, aria-expanded follows, and it stays open after a refresh",
         ctx do
      cr = head_cr!(ctx)
      fm = diff_fm(sha(1), [scenario(2), scenario(3)])
      _digest = upload_set!(ctx, cr.number, set_body_with_cli_digests(fm, %{"2" => @steps}))

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))
      toggle_2 = "#scenario-diff-2-toggle"

      refute has_element?(view, "#scenario-diff-2-details")
      assert has_element?(view, "#{toggle_2}[aria-expanded=false]", "Show details for 2")
      refute has_element?(view, "#{toggle_2}[aria-controls]")

      toggle(view, "diff", 2)
      assert has_element?(view, "#scenario-diff-2 + #scenario-diff-2-details")
      assert has_element?(view, "#{toggle_2}[aria-expanded=true]", "Hide details for 2")
      assert has_element?(view, "#{toggle_2}[aria-controls=scenario-diff-2-details]")
      refute has_element?(view, "#scenario-diff-3-details")

      _ = project_event(view, ctx)
      assert has_element?(view, "#scenario-diff-2-details")
      assert has_element?(view, "#{toggle_2}[aria-expanded=true]")

      toggle(view, "diff", 2)
      refute has_element?(view, "#scenario-diff-2-details")
      assert has_element?(view, "#{toggle_2}[aria-expanded=false]")
      refute has_element?(view, "#{toggle_2}[aria-controls]")

      render_click(view, "toggle_scenario", %{"source" => "diff", "id" => "nope"})
      refute has_element?(view, ".data-table-details")
    end

    test "a matched section shows its Why and steps rendered, without the heading", ctx do
      cr = head_cr!(ctx)
      fm = diff_fm(sha(1), [scenario(2)])
      _digest = upload_set!(ctx, cr.number, set_body_with_cli_digests(fm, %{"2" => @steps}))

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))
      toggle(view, "diff", 2)

      text = "#scenario-diff-2-text.scenario-markdown"
      assert has_element?(view, "#{text} > p", "Why: an update that wipes")
      assert has_element?(view, "#{text} > ol > li > ul > li", "Expect: status 200.")
      assert has_element?(view, "#{text} > ol > li:nth-child(2) > ul > li", "the title is kept")
      assert has_element?(view, "#{text} > ol > li:nth-child(4) > ul > li", "shows as done")
      refute has_element?(view, "#{text} > ol > li:nth-child(5)")
      assert has_element?(view, "#{text} strong", "Save")
      assert has_element?(view, "#{text} strong", "Quantity")
      assert has_element?(view, "#{text} code", "-1")
      refute has_element?(view, text, "Scenario 2")
      refute has_element?(view, "#{text} h3")
      refute has_element?(view, "#scenario-diff-2-unmatched")
    end

    test "raw HTML in a section renders no script element and no handler", ctx do
      cr = head_cr!(ctx)
      fm = diff_fm(sha(1), [scenario(2)])

      raw = """
      <script>alert(1)</script>

      Look <img src=x onerror=alert(1)> here and [docs](javascript:alert(1)).
      """

      _digest = upload_set!(ctx, cr.number, set_body_with_cli_digests(fm, %{"2" => raw}))

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))
      html = toggle(view, "diff", 2)

      assert has_element?(view, "#scenario-diff-2-text", "here and")
      refute has_element?(view, "#scenario-diff-2-details script")
      refute has_element?(view, "#scenario-diff-2-details [onerror]")
      refute has_element?(view, "#scenario-diff-2-details img")
      refute html =~ "javascript:"
    end

    test "a version whose digest does not match shows the unmatched note and no text", ctx do
      cr = head_cr!(ctx)
      fm = diff_fm(sha(1), [scenario("S1"), scenario("S2")])
      body = set_body_with_cli_digests(fm, %{"S2" => @steps})

      sections =
        for %{"id" => "S2"} = s <- body["sections"], do: %{s | "sha256" => section_sha("S2")}

      body = %{body | "sections" => [hd(body["sections"]) | sections]}
      _digest = upload_set!(ctx, cr.number, body)

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))
      toggle(view, "diff", "S1")
      toggle(view, "diff", "S2")

      assert has_element?(view, "#scenario-diff-S1-text", "Why: S1.")

      assert has_element?(
               view,
               "#scenario-diff-S2-unmatched",
               "could not be matched to the set file"
             )

      refute has_element?(view, "#scenario-diff-S2-text")
      refute has_element?(view, "#scenario-diff-S2-details", "Why: an update")
    end

    test "a failed must shows its step, reason and evidence; an expired artifact has no link",
         ctx do
      cr = head_cr!(ctx)
      fm = diff_fm(sha(1), [scenario("retry-backoff"), scenario("D2", "should")])
      digest = upload_set!(ctx, cr.number, set_body_with_cli_digests(fm))

      shot = :crypto.strong_rand_bytes(120_000)
      log = "log bytes"

      failed =
        "retry-backoff"
        |> result("failed", ["shot-3", "log-1"])
        |> Map.merge(%{"failed_step" => "3", "reason" => ~s(Banner read "Saved")})

      run =
        final_run!(ctx, digest, "diff", [failed, result("D2", "not_run")], [
          {artifact("shot-3", shot), shot},
          {artifact("log-1", log, "text/plain"), log}
        ])

      Repo.update_all(
        from(a in GoodFlows.VerifyRuns.Artifact,
          where: a.verify_run_id == ^run.id and a.artifact_id == "log-1"
        ),
        set: [expired: true]
      )

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      assert has_element?(
               view,
               "#verdict-line-blocked a[href='#scenario-diff-retry-backoff']",
               "Required scenario retry-backoff failed"
             )

      toggle(view, "diff", "retry-backoff")
      html = toggle(view, "diff", "D2")

      dom = "#scenario-diff-retry-backoff"
      assert has_element?(view, "#{dom}-failed-step", "Failed at 3")
      assert has_element?(view, "#{dom}-reason", ~s(Banner read "Saved"))

      href =
        "/dashboard/accounts/#{ctx.account.slug}/projects/#{ctx.slug}/verify-runs/#{run.run_id}/artifacts/shot-3"

      shot_item = "#{dom}-gallery > li#{dom}-evidence-shot-3"
      assert has_element?(view, "#{shot_item} img[src='#{href}']")

      assert has_element?(
               view,
               "#{shot_item} a#scenario-diff-retry-backoff-evidence-shot-3-download[href='#{href}?download=1'][aria-label='Download shots/shot-3.png']"
             )

      assert has_element?(
               view,
               "#{shot_item} .evidence-caption[title='shots/shot-3.png']",
               "shot-3.png"
             )

      refute render(view) =~ "image/png"
      refute render(view) =~ "KiB"

      log_item = "#{dom}-evidence > li#{dom}-evidence-log-1"
      assert has_element?(view, log_item, "Expired")
      refute has_element?(view, "#{log_item} button")
      refute has_element?(view, "#{log_item} a")

      assert has_element?(view, "#scenario-diff-D2-reason", "it broke")
      refute has_element?(view, "#scenario-diff-D2-failed-step")
      refute html =~ "X-Amz-Signature"
    end

    test "image evidence shows as thumbnails that open a lightbox stepping through them", ctx do
      cr = head_cr!(ctx)
      fm = diff_fm(sha(1), [scenario("retry-backoff")])
      digest = upload_set!(ctx, cr.number, set_body_with_cli_digests(fm))

      [before, after_, expired_shot, log] = ["before", "after", "gone", "log"]

      failed = result("retry-backoff", "failed", ["shot-1", "log-1", "shot-2", "shot-3"])

      run =
        final_run!(ctx, digest, "diff", [failed], [
          {artifact("shot-1", before), before},
          {artifact("log-1", log, "text/plain"), log},
          {artifact("shot-2", after_), after_},
          {artifact("shot-3", expired_shot), expired_shot}
        ])

      Repo.update_all(
        from(a in GoodFlows.VerifyRuns.Artifact,
          where: a.verify_run_id == ^run.id and a.artifact_id == "shot-3"
        ),
        set: [expired: true]
      )

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))
      toggle(view, "diff", "retry-backoff")

      dom = "#scenario-diff-retry-backoff"

      path =
        &"/dashboard/accounts/#{ctx.account.slug}/projects/#{ctx.slug}/verify-runs/#{run.run_id}/artifacts/#{&1}"

      assert has_element?(
               view,
               "#{dom}-gallery li:nth-child(1) img[src='#{path.("shot-1")}']"
             )

      assert has_element?(
               view,
               "#{dom}-gallery li:nth-child(2) img[src='#{path.("shot-2")}']"
             )

      refute has_element?(view, "#{dom}-gallery li:nth-child(3)")
      refute has_element?(view, "#{dom}-thumb-log-1")
      refute has_element?(view, "#evidence-lightbox")

      view |> element("#{dom}-thumb-shot-2") |> render_click()
      assert has_element?(view, "#evidence-lightbox-image[src='#{path.("shot-2")}']")
      assert has_element?(view, "#evidence-lightbox-position", "2 of 3")

      view |> element("#evidence-lightbox-next") |> render_click()
      render_async(view)
      assert has_element?(view, "#evidence-lightbox-text", "log")
      refute has_element?(view, "#evidence-lightbox-image")

      view |> element("#evidence-lightbox-next") |> render_click()
      assert has_element?(view, "#evidence-lightbox-image[src='#{path.("shot-1")}']")

      view
      |> element("#evidence-lightbox-stage")
      |> render_hook("evidence_key", %{"key" => "ArrowLeft"})

      view
      |> element("#evidence-lightbox-stage")
      |> render_hook("evidence_key", %{"key" => "ArrowLeft"})

      assert has_element?(view, "#evidence-lightbox-image[src='#{path.("shot-2")}']")
      assert has_element?(view, "#evidence-lightbox-original[href='#{path.("shot-2")}']")

      render_keydown(view, "close_evidence", %{"key" => "Escape"})
      refute has_element?(view, "#evidence-lightbox")
      refute render(view) =~ "X-Amz-Signature"
    end

    test "text and JSON files open as text; other files only download", ctx do
      cr = head_cr!(ctx)
      fm = diff_fm(sha(1), [scenario("S1")])
      digest = upload_set!(ctx, cr.number, set_body_with_cli_digests(fm))

      files = [
        {"rows", "text/plain", "<script>alert(1)</script>\nrow é"},
        {"api", "application/json", ~s({"b":[1,"<i>x</i>"],"a":null})},
        {"page", "text/html", "<script>window.pwned = 1</script><b>hi</b>"},
        {"notes", "text/markdown", "# Hi <b>there</b>"},
        {"broken", "application/json", ~s({"b":)},
        {"flat", "text/json", "[" <> String.duplicate("{},", 80_000) <> "1e999]"},
        {"under", "application/json", nested_objects(690)},
        {"over", "application/json", nested_objects(730)},
        {"latin", "text/plain", <<"caf", 0xE9>>},
        {"split", "text/plain", String.duplicate("a", 256 * 1024 - 1) <> "éTAIL"},
        {"nested", "application/json",
         String.duplicate("[", 50_000) <> String.duplicate("]", 50_000)},
        {"long", "text/plain", String.duplicate("a", 256 * 1024) <> "TAIL"},
        {"bytes", "text/plain", <<1, 0, 2>>},
        {"clip", "video/webm", "webm"},
        {"zip", "application/zip", "zip"}
      ]

      ids = Enum.map(files, &elem(&1, 0))

      run =
        final_run!(
          ctx,
          digest,
          "diff",
          [result("S1", "failed", ids)],
          for({id, type, bytes} <- files, do: {artifact(id, bytes, type), bytes})
        )

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))
      toggle(view, "diff", "S1")

      open = fn id ->
        view |> element("#scenario-diff-S1-view-#{id}") |> render_click()
        render_async(view)
      end

      html = open.("rows")
      assert html =~ "&lt;script&gt;alert(1)&lt;/script&gt;\nrow é</div>"
      refute html =~ "<script>alert(1)"
      refute html =~ "X-Amz-Signature"
      refute has_element?(view, "#evidence-lightbox-truncated")

      assert open.("api") =~
               ~s({\n  &quot;b&quot;: [\n    1,\n    &quot;&lt;i&gt;x&lt;/i&gt;&quot;\n  ],\n  &quot;a&quot;: null\n}</div>)

      # A patch would change the page's address.
      assert_raise ArgumentError, fn -> assert_patch(view, 0) end

      assert open.("page") =~
               ">&lt;script&gt;window.pwned = 1&lt;/script&gt;&lt;b&gt;hi&lt;/b&gt;</div>"

      assert open.("notes") =~ "># Hi &lt;b&gt;there&lt;/b&gt;</div>"
      refute has_element?(view, "#evidence-lightbox-text *")

      assert open.("flat") =~ ">[\n  {},\n  {},\n"

      # The largest indented text a preview builds is 1 MiB.
      assert 690 |> nested_objects() |> Jason.Formatter.pretty_print() |> byte_size() < 1_048_576
      assert 730 |> nested_objects() |> Jason.Formatter.pretty_print() |> byte_size() > 1_048_576
      assert open.("under") =~ ">{\n  &quot;a&quot;: {\n"
      assert open.("over") =~ ">{&quot;a&quot;:{&quot;a&quot;:"

      assert open.("latin") =~ ">caf\uFFFD</div>"
      assert open.("split") =~ "aaa</div>"
      assert has_element?(view, "#evidence-lightbox-truncated")

      assert open.("broken") =~ ~s({&quot;b&quot;:</div>)

      # Indented, this file would take about 5 GB.
      assert open.("nested") =~ ">" <> String.duplicate("[", 50_000) <> "]"

      refute open.("long") =~ "TAIL"
      assert has_element?(view, "#evidence-lightbox-truncated", "256 KB")

      open.("bytes")
      assert has_element?(view, "#evidence-lightbox-stage", "This file isn't text")
      assert has_element?(view, "#evidence-lightbox-status", "bytes.png, ")
      assert has_element?(view, "#evidence-lightbox-status", "This file isn't text")
      refute has_element?(view, "#evidence-lightbox-text")

      open.("clip")
      assert has_element?(view, "#evidence-lightbox video[src$='/#{run.run_id}/artifacts/clip']")

      refute has_element?(view, "#scenario-diff-S1-view-zip")
      assert has_element?(view, "#scenario-diff-S1-evidence-zip-download")

      Fake.fail(:read, "verify-runs/#{ctx.project.id}/")
      open.("rows")
      assert has_element?(view, "#evidence-lightbox-stage", "be loaded")
      refute has_element?(view, "#evidence-lightbox-text")

      render_keydown(view, "close_evidence", %{"key" => "Escape"})
      toggle(view, "diff", "S1")
      toggle(view, "diff", "S1")
      assert has_element?(view, "#scenario-diff-S1-evidence-rows")
    end

    test "the lightbox steps through images, then files, in evidence order", ctx do
      octets = "application/octet-stream"

      # Declared in another order than the result lists them.
      {view, run} =
        evidence_row!(ctx, ~w(rows api shot data clip zip core), [
          {"zip", "trace.zip", "application/zip", "zip"},
          {"core", "core.bin", octets, "core"},
          {"clip", "clip.webm", "video/webm", "webm"},
          {"data", "data.csv", octets, "id,name"},
          {"shot", "shot.png", "image/png", "png"},
          {"api", "logs/api.json", octets, ~s({"b":1,"a":2})},
          {"rows", "rows.txt", "text/plain", "row one"}
        ])

      for {id, path} <- [
            {"rows", "rows.txt"},
            {"api", "logs/api.json"},
            {"data", "data.csv"},
            {"clip", "clip.webm"},
            {"zip", "trace.zip"},
            {"core", "core.bin"}
          ] do
        item = "#scenario-diff-S1-evidence-#{id}"

        assert view |> element(item) |> render() |> LazyHTML.from_fragment() |> LazyHTML.text() =~
                 path

        assert has_element?(view, "#{item} a[href$='/#{run.run_id}/artifacts/#{id}?download=1']")
      end

      title = fn ->
        render_async(view)

        view
        |> element("#evidence-lightbox h2")
        |> render()
        |> LazyHTML.from_fragment()
        |> LazyHTML.text()
        |> String.trim()
      end

      next = fn -> view |> element("#evidence-lightbox-next") |> render_click() end

      view |> element("#scenario-diff-S1-thumb-shot") |> render_click()
      assert title.() == "shot.png"
      assert has_element?(view, "#evidence-lightbox-position", "1 of 5")

      next.()
      assert title.() == "rows.txt"

      next.()
      assert title.() == "logs/api.json"
      assert render(view) =~ ~s({\n  &quot;b&quot;: 1,\n  &quot;a&quot;: 2\n}</div>)

      next.()
      assert title.() == "data.csv"
      assert has_element?(view, "#evidence-lightbox-text", "id,name")

      next.()
      assert title.() == "clip.webm"
      assert has_element?(view, "#evidence-lightbox video")

      for key <- ~w(ArrowLeft ArrowRight) do
        view
        |> element("#evidence-lightbox-stage")
        |> render_hook("evidence_key", %{"key" => key})

        assert title.() == "clip.webm"
      end

      next.()
      assert title.() == "shot.png"

      view
      |> element("#evidence-lightbox-stage")
      |> render_hook("evidence_key", %{"key" => "ArrowRight"})

      assert title.() == "rows.txt"

      view |> element("#evidence-lightbox-prev") |> render_click()
      view |> element("#evidence-lightbox-prev") |> render_click()
      assert title.() == "clip.webm"

      view
      |> element("#evidence-lightbox[phx-window-keydown='close_evidence'][phx-key='Escape']")
      |> render_keydown(%{"key" => "Escape"})

      assert has_element?(view, "#scenario-diff-S1-details")

      for id <- ["zip", "core"] do
        refute has_element?(view, "#scenario-diff-S1-view-#{id}")
        assert has_element?(view, "#scenario-diff-S1-evidence-#{id}-download")
        args = %{"source" => "diff", "id" => "S1", "artifact" => id}
        render_click(view, "open_evidence", args)
        refute has_element?(view, "#evidence-lightbox")
      end
    end

    test "text that arrives after the reader moved on does not show", ctx do
      {view, _run} =
        evidence_row!(ctx, ~w(slow next), [
          {"slow", "slow.txt", "text/plain", "slow"},
          {"next", "next.txt", "text/plain", "next"}
        ])

      test = self()

      Fake.fail(:read, "verify-runs/#{ctx.project.id}/", fn key ->
        send(test, {:reading, self()})

        receive do
          :answer -> {:ok, "text of " <> Fake.body(key)}
        end
      end)

      view |> element("#scenario-diff-S1-view-slow") |> render_click()
      assert has_element?(view, "#evidence-lightbox-loading", "slow.txt")
      assert_receive {:reading, slow}

      view |> element("#evidence-lightbox-next") |> render_click()
      assert_receive {:reading, next}

      ref = Process.monitor(slow)
      send(slow, :answer)
      assert_receive {:DOWN, ^ref, :process, ^slow, _reason}
      refute render(view) =~ "text of slow"
      assert has_element?(view, "#evidence-lightbox-loading", "next.txt")

      send(next, :answer)
      assert render_async(view) =~ "text of next"

      view |> element("#evidence-lightbox-next") |> render_click()
      assert_receive {:reading, slow}
      render_keydown(view, "close_evidence", %{"key" => "Escape"})

      ref = Process.monitor(slow)
      send(slow, :answer)
      assert_receive {:DOWN, ^ref, :process, ^slow, _reason}
      refute has_element?(view, "#evidence-lightbox")
      assert has_element?(view, "#scenario-diff-S1-details")
    end

    test "text of an artifact that expired after the page loaded is not read", ctx do
      {view, run} = evidence_row!(ctx, ["rows"], [{"rows", "rows.txt", "text/plain", "row one"}])

      Repo.update_all(
        from(a in GoodFlows.VerifyRuns.Artifact, where: a.verify_run_id == ^run.id),
        set: [expired: true]
      )

      view |> element("#scenario-diff-S1-view-rows") |> render_click()
      html = render_async(view)
      assert html =~ "no longer stored"
      refute html =~ "row one"
    end

    test "a scenario with no image evidence has no thumbnails", ctx do
      cr = head_cr!(ctx)
      fm = diff_fm(sha(1), [scenario("retry-backoff")])
      digest = upload_set!(ctx, cr.number, set_body_with_cli_digests(fm))
      log = "log"

      _run =
        final_run!(ctx, digest, "diff", [result("retry-backoff", "failed", ["log-1"])], [
          {artifact("log-1", log, "text/plain"), log}
        ])

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))
      toggle(view, "diff", "retry-backoff")

      assert has_element?(view, "#scenario-diff-retry-backoff-evidence-log-1")
      refute has_element?(view, "#scenario-diff-retry-backoff-gallery")
    end

    test "every account link on a detail page with evidence carries the slug, never the id",
         ctx do
      cr = head_cr!(ctx, %{"change_id" => "add-login"})
      fm = diff_fm(sha(1), [scenario("retry-backoff")])
      digest = upload_set!(ctx, cr.number, set_body_with_cli_digests(fm))
      shot = :crypto.strong_rand_bytes(2_000)

      run =
        final_run!(ctx, digest, "diff", [result("retry-backoff", "failed", ["shot-3"])], [
          {artifact("shot-3", shot), shot}
        ])

      ci_run = workflow!(ctx, "ci", "passed", "2026-11-05T11:00:00Z")

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))
      html = toggle(view, "diff", "retry-backoff")

      project = "/dashboard/accounts/#{ctx.account.slug}/projects/#{ctx.slug}"

      links =
        ~r/(?:href|src)="([^"]*)"/
        |> Regex.scan(html, capture: :all_but_first)
        |> List.flatten()
        |> Enum.filter(&String.starts_with?(&1, "/dashboard/accounts/"))

      for expected <- [
            "#{project}/changes/add-login",
            "#{project}/verify-runs/#{run.run_id}/artifacts/shot-3",
            "#{project}/runs/#{ci_run}",
            "#{project}/change-requests"
          ],
          do: assert(expected in links, "#{expected} is not linked")

      accounts =
        for {account, _role} <- GoodFlows.Accounts.list_user_accounts(ctx.user), do: account

      switcher = Enum.map(accounts, &"/dashboard/accounts/#{&1.slug}")

      for link <- links do
        for account <- accounts,
            do: refute(link =~ account.id, "#{link} carries an account id")

        assert link in switcher or String.starts_with?(link, project) or
                 String.starts_with?(link, "/dashboard/accounts/#{ctx.account.slug}/"),
               "#{link} does not carry the slug"
      end
    end

    test "a set with no counted run shows the text and says there is no result", ctx do
      policy!(ctx.sk_conn, ctx.slug, %{"scenarios" => %{"require_approved_intent" => true}})
      cr = head_cr!(ctx, %{"change_id" => "add-export"})
      fm = intent_fm("add-export", [scenario("S1")])
      digest = upload_set!(ctx, cr.number, set_body_with_cli_digests(fm))
      _run = final_run!(ctx, digest, "intent", [result("S1")])

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))
      toggle(view, "intent", "S1")

      assert has_element?(view, "#qa-set-intent-run", "No counted run")
      assert has_element?(view, "#scenario-intent-S1-text", "Why: S1.")
      assert has_element?(view, "#scenario-intent-S1-no-result", "No verification run result")
    end

    test "a merged change request shows the same details from its stored verdict", ctx do
      cr = head_cr!(ctx)
      fm = diff_fm(sha(1), [scenario("D1")])
      digest = upload_set!(ctx, cr.number, set_body_with_cli_digests(fm, %{"D1" => @steps}))
      shot = "shot bytes"

      failed =
        result("D1", "failed", ["shot-1"])
        |> Map.merge(%{"failed_step" => "2", "reason" => "Title was wiped"})

      run = final_run!(ctx, digest, "diff", [failed], [{artifact("shot-1", shot), shot}])
      merge!(ctx, cr.number)

      _later = final_run!(ctx, digest, "diff", [result("D1")])

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))
      assert has_element?(view, "#qa-frozen")
      toggle(view, "diff", "D1")

      assert has_element?(view, "#scenario-diff-D1-text > ol > li", "Send PATCH /todos/1")
      assert has_element?(view, "#scenario-diff-D1-failed-step", "Failed at 2")
      assert has_element?(view, "#scenario-diff-D1-reason", "Title was wiped")

      assert has_element?(
               view,
               "#scenario-diff-D1-thumb-shot-1 img[src$='/verify-runs/#{run.run_id}/artifacts/shot-1']"
             )
    end
  end

  describe "requested changes in the verdict panel" do
    test "a request for changes made in the dashboard explains the block and links to the item",
         ctx do
      cr = create!(ctx)
      one_way!(ctx, cr.number, sha(1))
      door_id = item_id(ctx, cr.number, "one_way_door")
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))
      refute has_element?(view, "#requested-changes")

      view |> element("##{door_id}-request_change") |> render_click()
      view |> form("#answer-form", answer: %{note: "add a down migration"}) |> render_submit()

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))
      assert has_element?(view, "#header-verdict", "Blocked")
      assert has_element?(view, "#verdict-panel #requested-changes", "Blocked")

      assert has_element?(
               view,
               "#requested-changes",
               "A reviewer asked for changes on 1 item"
             )

      assert has_element?(view, "#requested-changes a[href='##{door_id}']")

      [task] =
        ctx.sk_conn
        |> get(cr_path(ctx.slug, cr.number, "/tasks"))
        |> json_response(200)
        |> Map.fetch!("data")

      _ =
        ctx.sk_conn
        |> post(cr_path(ctx.slug, cr.number, "/tasks/#{task["id"]}/done"))
        |> json_response(200)

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))
      assert has_element?(view, "#requested-changes a[href='##{door_id}']")
      assert has_element?(view, "##{door_id}-state", "Change requested")
    end

    test "two requested items are counted and each is linked", ctx do
      cr = create!(ctx)

      one_way!(ctx, cr.number, sha(1), %{
        "questions" => [
          %{
            "id" => "q1",
            "text" => "Keep the old route?",
            "options" => ["keep", "drop"],
            "recommendation" => "keep"
          }
        ]
      })

      packet = packet(ctx.sk_conn, ctx.slug, cr.number)

      for {kind, body} <- [
            {"one_way_door", %{"answer" => "request_change", "note" => "add a down migration"}},
            {"question", %{"answer" => "request_change", "note" => "neither option"}}
          ] do
        ctx.sk_conn
        |> answer(ctx.slug, cr.number, item!(packet, kind)["id"], Map.put(body, "head", sha(1)))
        |> json_response(201)
      end

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))
      assert has_element?(view, "#requested-changes", "A reviewer asked for changes on 2 items")

      assert has_element?(
               view,
               "#requested-changes a[href='##{item_id(ctx, cr.number, "one_way_door")}']"
             )

      assert has_element?(
               view,
               "#requested-changes a[href='##{item_id(ctx, cr.number, "question")}']"
             )
    end

    test "a change request blocked only by a failing rule shows no requested-changes line",
         ctx do
      policy!(ctx.sk_conn, ctx.slug, %{"evidence" => %{"required_workflows" => ["ci"]}})
      cr = create!(ctx)
      one_way!(ctx, cr.number, sha(1))

      _ =
        ctx.sk_conn
        |> post_json("/api/v1/projects/#{ctx.slug}/workflow-runs", run_document(sha(1), "failed"))
        |> json_response(201)

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))
      assert has_element?(view, "#header-verdict", "Blocked")
      refute has_element?(view, "#requested-changes")
    end
  end

  describe "diff-only and claim items" do
    @pointed %{
      "fact" => "Control keeps the old flags",
      "location" => "scripts/control:216",
      "proof" => "pointed"
    }
    @walked %{
      "fact" => "Retries stop after three tries",
      "location" => "lib/retry.ex:40",
      "proof" => "walked",
      "evidence" => ["docs/retry.md", "test/retry_test.exs:12"]
    }

    defp rework_files,
      do: [
        file("lib/a.ex"),
        file("scripts/run", %{status: "renamed", old_path: "scripts/run.sh"}),
        file("tools/x.sh"),
        file("tools/y.sh", %{status: "copied", old_path: "tools/x.sh"})
      ]

    defp rework_policy!(ctx, min, previous \\ 0) do
      policy!(
        ctx.sk_conn,
        ctx.slug,
        %{
          "scenarios" => %{"require_approved_intent" => true, "diff_only" => "needs_review"},
          "claims" => %{"min_proof_level" => min},
          "coverage" => %{"unmapped_areas" => "needs_review"}
        },
        previous
      )
    end

    # A change request at sha(1) with a diff set and no intent set, two
    # claims below `ran` and two changed files outside every feature.
    defp rework_cr!(ctx, scenarios \\ [scenario("D1"), scenario("D2", "should")]) do
      rework_policy!(ctx, "ran")

      _ =
        ctx.sk_conn
        |> post_json("/api/v1/projects/#{ctx.slug}/feature-index", %{
          "features" => [feature("lib", ["lib/**"])]
        })
        |> json_response(201)

      cr = create!(ctx)
      facts!(ctx.sk_conn, ctx.slug, cr.number, sha(1), files: rework_files())

      claims!(ctx.sk_conn, ctx.slug, cr.number, sha(1), %{
        "cr" => cr.number,
        "safe_because" => [@pointed, @walked]
      })

      digest = rework_set!(ctx, cr.number, scenarios)
      {cr, digest}
    end

    defp rework_set!(ctx, number, scenarios) do
      ctx.sk_conn
      |> post_json(
        cr_path(ctx.slug, number, "/scenario-sets"),
        set_body(diff_fm(sha(1), scenarios))
      )
      |> json_response(201)
      |> get_in(["data", "digest"])
    end

    defp dom(ctx, number, kind), do: item_id(ctx, number, kind)

    defp api_item(ctx, number, kind), do: item!(packet(ctx.sk_conn, ctx.slug, number), kind)

    defp html_of(view, selector),
      do: view |> element(selector) |> render()

    defp text_of(view, selector),
      do: view |> html_of(selector) |> LazyHTML.from_fragment() |> LazyHTML.text()

    test "unanswered items of every kind need an answer, in the neutral style", ctx do
      {cr, _digest} = rework_cr!(ctx)
      items = packet(ctx.sk_conn, ctx.slug, cr.number)["items"]
      kinds = items |> Enum.map(& &1["kind"]) |> Enum.uniq()
      assert "diff_only_set" in kinds and "unproven_claim" in kinds and "unmapped_area" in kinds

      {:ok, view, html} = live(ctx.conn, show_path(ctx, cr.number))
      refute html =~ "No answer"

      for item <- items do
        id = "item-" <> String.replace(item["id"], ":", "-")
        assert has_element?(view, "##{id}[data-state=open]")
        assert has_element?(view, "##{id}-state .status-badge-neutral", "Needs an answer")
      end

      [first | rest] = items(packet(ctx.sk_conn, ctx.slug, cr.number), "unmapped_area")
      first_id = "item-" <> String.replace(first["id"], ":", "-")
      view |> element("##{first_id}-approve") |> render_click()

      assert has_element?(view, "##{first_id}-state", "Approved")

      for item <- rest ++ [api_item(ctx, cr.number, "diff_only_set")] do
        id = "item-" <> String.replace(item["id"], ":", "-")
        assert has_element?(view, "##{id}-state .status-badge-neutral", "Needs an answer")
      end
    end

    test "the diff-only item explains the decision and confirms without accepting the set",
         ctx do
      scenarios = for n <- 1..12, do: scenario("D#{n}", if(n <= 9, do: "must", else: "should"))
      {cr, _digest} = rework_cr!(ctx, scenarios)
      id = dom(ctx, cr.number, "diff_only_set")
      group = "#review-group-diff_only_set"

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      assert has_element?(view, "#{group} h3", "Confirm scenarios written with the change")
      explanation = html_of(view, "##{id}-explanation")
      assert explanation =~ "No scenarios were approved before this change was built"
      assert explanation =~ "12 scenarios"
      assert explanation =~ "written with the change"
      assert explanation =~ "grade it"
      assert explanation =~ "enough"
      refute text_of(view, group) =~ ~r/diff-only/i
      refute html_of(view, group) =~ api_item(ctx, cr.number, "diff_only_set")["message"]

      assert has_element?(view, "##{id}-approve", "Confirm these scenarios")
      assert has_element?(view, "##{id}-approve[aria-label^='Confirm these scenarios']")
      assert has_element?(view, "##{id}-request_change", "Ask for more scenarios")
      assert has_element?(view, "##{id}-request_change[aria-label^='Ask for more scenarios']")
      refute has_element?(view, "#{group} button", "Approve")

      view |> element("##{id}-approve") |> render_click()

      refute has_element?(view, "#answer-dialog")
      assert %{"answer" => %{"answer" => "approve"}} = api_item(ctx, cr.number, "diff_only_set")
      assert has_element?(view, "##{id}-state", "Scenarios confirmed")
      refute has_element?(view, "##{id}-state", "Approved")
      assert has_element?(view, "#summary-diff_only_set", "1 scenario set check")
      refute text_of(view, "#verdict-line-needs_review") =~ "to confirm"
      assert has_element?(view, "##{id}-unapprove", "Withdraw confirmation")
      assert has_element?(view, "##{id}-unapprove[aria-label^='Withdraw confirmation']")
      refute has_element?(view, "#{group} button", "Unapprove")

      assert has_element?(view, "#qa-set-diff-status", "Not accepted")
      refute verdict(ctx.sk_conn, ctx.slug, cr.number)["scenarios"]["diff"]["accepted"]

      view |> element("##{id}-unapprove") |> render_click()

      assert %{"answer" => nil} = api_item(ctx, cr.number, "diff_only_set")
      assert has_element?(view, "##{id}-state", "Needs an answer")

      assert has_element?(view, "##{id}-approve-note", "Confirm with note")
      refute has_element?(view, "##{id}-approve-note", "Approve")
      view |> element("##{id}-approve-note") |> render_click()

      assert has_element?(view, "#answer-dialog", "Confirm these scenarios")
      assert has_element?(view, "#answer-confirm", "Confirm these scenarios")
      refute has_element?(view, "#answer-dialog", "Approve")
      assert has_element?(view, "#answer-form", "No scenarios were approved before")
      refute has_element?(view, "#answer-form", "No approved scenarios came before")

      view |> form("#answer-form", answer: %{note: "Read all twelve"}) |> render_submit()

      assert %{"answer" => %{"answer" => "approve", "note" => "Read all twelve"}} =
               api_item(ctx, cr.number, "diff_only_set")

      assert has_element?(view, "#qa-set-diff-status", "Not accepted")
      refute verdict(ctx.sk_conn, ctx.slug, cr.number)["scenarios"]["diff"]["accepted"]
    end

    test "the diff-only item shows the set version, counts, results and link", ctx do
      scenarios = for n <- 1..12, do: scenario("D#{n}", if(n <= 9, do: "must", else: "should"))
      {cr, _v1} = rework_cr!(ctx, Enum.take(scenarios, 2))
      digest = rework_set!(ctx, cr.number, scenarios)
      id = dom(ctx, cr.number, "diff_only_set")

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))
      assert has_element?(view, "##{id}-subject", "Diff set v2")
      assert has_element?(view, "##{id}-subject", String.slice(digest, 0, 7))
      assert has_element?(view, "##{id}-set-counts", "12 scenarios, 9 Must")
      assert has_element?(view, "##{id}-set-results", "0 passed · 0 failed · 12 not run")
      assert has_element?(view, "##{id}-set-link[href='#qa-set-diff']")
      assert has_element?(view, "#qa-set-diff")

      results =
        for(n <- 1..10, do: result("D#{n}")) ++
          [result("D11", "failed"), result("D12", "not_run")]

      doc = run_doc(digest, "diff", sha(1), results)

      _ =
        ctx.sk_conn
        |> post_json("/api/v1/projects/#{ctx.slug}/verify-runs", doc)
        |> json_response(201)

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))
      assert has_element?(view, "##{id}-set-counts", "12 scenarios, 9 Must")
      assert has_element?(view, "##{id}-set-results", "10 passed · 1 failed · 1 not run")
    end

    test "a diff-only set that does not name the head shows no results", ctx do
      {cr, digest} = rework_cr!(ctx)
      facts!(ctx.sk_conn, ctx.slug, cr.number, sha(2), files: rework_files())
      assert %{"graded" => false} = api_item(ctx, cr.number, "diff_only_set")["data"]
      id = dom(ctx, cr.number, "diff_only_set")

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))
      assert has_element?(view, "##{id}-subject", "Diff set v1")
      assert has_element?(view, "##{id}-subject", String.slice(digest, 0, 7))
      assert has_element?(view, "##{id}-set-counts", "2 scenarios, 1 Must")
      assert has_element?(view, "##{id}-set-link[href='#qa-set-diff']")
      assert has_element?(view, "##{id}-not-graded", "does not name the head")
      refute has_element?(view, "##{id}-set-results")
      refute text_of(view, "##{id}") =~ ~r/passed|not run|grade it|grades it/
    end

    test "the claim item explains the decision with the policy's level", ctx do
      {cr, _digest} = rework_cr!(ctx)
      id = dom(ctx, cr.number, "unproven_claim")
      group = "#review-group-unproven_claim"

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))
      assert has_element?(view, "#{group} h3", "Check a claim yourself")
      explanation = html_of(view, "##{id}-explanation")

      assert explanation =~
               "2 claims about why the change is safe have less proof than the policy asks for"

      assert explanation =~ "a command or test"
      assert explanation =~ "one answer covers"
      refute text_of(view, group) =~ ~r/safe-because|unproven|false/i
      assert has_element?(view, "##{id}-approve", "Confirm the claims")
      assert has_element?(view, "##{id}-approve[aria-label^='Confirm the claims']")
      assert has_element?(view, "##{id}-request_change", "Ask for stronger proof")
      refute has_element?(view, "#{group} button", "Approve")

      view |> element("##{id}-request_change") |> render_click()
      assert has_element?(view, "#answer-confirm", "Ask for stronger proof")
      assert has_element?(view, "#answer-form", "2 claims about why the change is safe")
      view |> form("#answer-form", answer: %{note: "Run it"}) |> render_submit()

      assert %{"answer" => %{"answer" => "request_change", "note" => "Run it"}} =
               api_item(ctx, cr.number, "unproven_claim")

      assert has_element?(view, "##{id}-state", "Asked for proof")
      refute has_element?(view, "##{id}-state", "Change requested")
      refute has_element?(view, "##{id}-state", "Rejected")
      assert has_element?(view, "#open-tasks", "Check a claim yourself")
      assert has_element?(view, "#open-tasks", "Stronger proof requested")

      rework_policy!(ctx, "walked", 1)
      id = dom(ctx, cr.number, "unproven_claim")

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))
      explanation = html_of(view, "##{id}-explanation")

      assert explanation =~
               "1 claim about why the change is safe has less proof than the policy asks for"

      assert explanation =~ "why the failure cannot happen"
      refute explanation =~ "command or test"
      assert has_element?(view, "##{id}-approve", "Confirm the claim")
      refute has_element?(view, "##{id}-approve", "claims")
    end

    test "each claim shows its proof, the wanted proof, what it points at and one legend", ctx do
      {cr, _digest} = rework_cr!(ctx)
      id = dom(ctx, cr.number, "unproven_claim")
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      assert has_element?(view, "##{id}-claim-0", "Control keeps the old flags")
      assert has_element?(view, "##{id}-claim-0-has", "cites a line to read")
      assert has_element?(view, "##{id}-claim-0-wants", "a command or test showed it")
      assert has_element?(view, "##{id}-claim-0-location", "Points at")
      assert has_element?(view, "##{id}-claim-0-location code", "scripts/control:216")
      refute has_element?(view, "##{id}-claim-0-evidence")

      assert has_element?(
               view,
               "##{id}-claim-1-has",
               "steps through why the failure cannot happen"
             )

      assert has_element?(view, "##{id}-claim-1-evidence", "docs/retry.md")
      assert has_element?(view, "##{id}-claim-1-evidence", "test/retry_test.exs:12")

      legend =
        view
        |> render()
        |> LazyHTML.from_fragment()
        |> LazyHTML.query("##{id} [data-role=proof-levels]")

      assert Enum.count(legend) == 1

      assert LazyHTML.text(legend) =~
               ~r/stated \(only said\).*pointed \(cites a line to read\).*walked \(steps through why the failure cannot happen\).*ran \(a command or test showed it\)/s
    end

    test "the claim item's changed files list is closed, opens and stays open", ctx do
      {cr, _digest} = rework_cr!(ctx)
      id = dom(ctx, cr.number, "unproven_claim")
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      assert has_element?(view, "##{id}-files-toggle[aria-expanded=false]")
      refute has_element?(view, "##{id}-files")
      item_html = html_of(view, "##{id}")
      refute item_html =~ "lib/a.ex"
      refute item_html =~ "scripts/run"
      refute item_html =~ "tools/x.sh"

      view |> element("##{id}-files-toggle") |> render_click()
      assert has_element?(view, "##{id}-files-toggle[aria-expanded=true]")

      paths =
        view
        |> render()
        |> LazyHTML.from_fragment()
        |> LazyHTML.query("##{id}-files li")

      assert Enum.count(paths) == 4
      assert has_element?(view, "##{id}-files li", "lib/a.ex")
      assert has_element?(view, "##{id}-files li", "tools/x.sh")
      assert has_element?(view, "##{id}-files li[data-old-path='scripts/run.sh']", "scripts/run")
      assert has_element?(view, "##{id}-files li", "scripts/run.sh")
      assert has_element?(view, "##{id}-files li[data-old-path='tools/x.sh']", "tools/y.sh")

      assert has_element?(
               view,
               "##{id}-files li[data-old-path='tools/x.sh']",
               "(from tools/x.sh)"
             )

      _ = project_event(view, ctx)
      assert has_element?(view, "##{id}-files")
      assert has_element?(view, "##{id}-files-toggle[aria-expanded=true]")

      view |> element("##{id}-files-toggle") |> render_click()
      refute has_element?(view, "##{id}-files")
    end
  end

  describe "earlier answers" do
    # Heads whose short forms differ, so the page's short heads can be told apart.
    @h1 "a1b2c3d" <> String.duplicate("1", 33)
    @h2 "d4e5f6a" <> String.duplicate("2", 33)
    @h3 "f00ba47" <> String.duplicate("3", 33)
    @patch1 String.duplicate("a1", 20)
    @patch2 String.duplicate("b2", 20)
    @patch3 String.duplicate("c3", 20)

    @left_open [
      %{"risk" => "slow", "location" => "app/a.py:10", "affected" => "ops"},
      %{"risk" => "racy", "location" => "app/b.py:20", "affected" => "ops"}
    ]

    @h1_files [file("app/a.py"), file("app/b.py")]

    # Member T with an `sk_` key; the signed-in user is M.
    defp member_t(ctx) do
      user = user_fixture()
      membership = account_user_fixture(ctx.account, user, :member)
      {_key, sk} = api_key_fixture(membership, %{type: :private})
      %{email: user.email, membership: membership, conn: api_conn(sk)}
    end

    defp open_claims(number, left_open \\ @left_open),
      do: %{"cr" => number, "left_open" => left_open}

    # Change request with both open items approved by T at H1, the first
    # with a note. Returns the change request, T and the two item ids.
    defp approved_at_h1!(ctx) do
      t = member_t(ctx)
      cr = create!(ctx)
      facts!(ctx.sk_conn, ctx.slug, cr.number, @h1, files: @h1_files, patch_id: @patch1)
      claims!(ctx.sk_conn, ctx.slug, cr.number, @h1, open_claims(cr.number))
      [first, second] = items(packet(ctx.sk_conn, ctx.slug, cr.number), "open_item")

      for {id, note} <- [{first["id"], "first looks fine"}, {second["id"], nil}] do
        body = %{"head" => @h1, "answer" => "approve"}
        body = if note, do: Map.put(body, "note", note), else: body
        _ = t.conn |> answer(ctx.slug, cr.number, id, body) |> json_response(201)
      end

      {cr, t, first["id"], second["id"]}
    end

    # Git facts of `head` whose commits are `before` then one commit changing `changed`.
    defp next_facts(head, changed, opts) do
      changed_files = Enum.map(changed, &file/1)
      extra = Enum.map(Keyword.get(opts, :extra, []), &file/1)
      files = Enum.uniq_by(@h1_files ++ changed_files ++ extra, & &1["path"])
      doc = git_facts(head, files: files, patch_id: Keyword.get(opts, :patch_id, @patch2))
      from = Keyword.get(opts, :from, @h1)

      before =
        Keyword.get(opts, :before, [
          %{"sha" => @h1, "parents" => [sha(0)], "changed_files" => @h1_files}
        ])

      %{
        doc
        | "commits" =>
            before ++ [%{"sha" => head, "parents" => [from], "changed_files" => changed_files}]
      }
    end

    defp report!(ctx, cr, doc) do
      ctx.sk_conn
      |> post_json(cr_path(ctx.slug, cr.number, "/git-facts"), doc)
      |> json_response(201)
    end

    defp at_h2!(ctx, cr, changed, left_open \\ @left_open, opts \\ []) do
      report!(ctx, cr, next_facts(@h2, changed, opts))
      claims!(ctx.sk_conn, ctx.slug, cr.number, @h2, open_claims(cr.number, left_open))
    end

    defp dom(id), do: "item-" <> String.replace(id, ":", "-")

    defp current_answer(id),
      do:
        Repo.one(
          from a in Answer,
            where: a.item_id == ^id and a.head == ^@h2 and is_nil(a.superseded_at)
        )

    defp answers_at(head), do: Repo.aggregate(from(a in Answer, where: a.head == ^head), :count)

    test "QA 1: each item shows T's earlier answer apart from the current answer, counting 0",
         ctx do
      {cr, t, first, second} = approved_at_h1!(ctx)
      at_h2!(ctx, cr, ["app/other.py"])
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      assert has_element?(view, "#review-cleared", "0 of 2 cleared")

      for id <- [first, second] do
        refute has_element?(view, "##{dom(id)}-answer")
        assert has_element?(view, "##{dom(id)}-state", "Needs an answer")
        assert has_element?(view, "##{dom(id)}-earlier", "Approved")
        assert has_element?(view, "##{dom(id)}-earlier", t.email)
        assert has_element?(view, "##{dom(id)}-earlier", "a1b2c3d")
        assert has_element?(view, "##{dom(id)}-changed-since", "unchanged")
        assert has_element?(view, "##{dom(id)}-changed-since", "1 commit")
        refute has_element?(view, "##{dom(id)}-content-changed")
      end

      assert has_element?(view, "##{dom(first)}-earlier", "first looks fine")
      refute has_element?(view, "##{dom(second)}-earlier", "first looks fine")
    end

    test "QA 5: the bulk re-apply covers only the unchanged item and stores M's answer", ctx do
      {cr, t, first, second} = approved_at_h1!(ctx)
      at_h2!(ctx, cr, ["app/a.py"])
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      assert has_element?(view, "##{dom(first)}-changed-since", "changed")
      assert has_element?(view, "##{dom(second)}-changed-since", "unchanged")
      assert has_element?(view, "##{dom(first)}-reapply")
      assert has_element?(view, "#bulk-reapply", "1")

      view |> element("#bulk-reapply") |> render_click()
      assert has_element?(view, "#reapply-dialog")

      assert [_one] =
               view
               |> render()
               |> LazyHTML.from_fragment()
               |> LazyHTML.query("#reapply-items li")
               |> Enum.to_list()

      assert has_element?(view, "#reapply-items li", "app/b.py:20")
      assert has_element?(view, "#reapply-items li", t.email)
      assert has_element?(view, "#reapply-items li", "a1b2c3d")
      refute has_element?(view, "#reapply-items", "app/a.py")
      assert answers_at(@h2) == 0

      view |> form("#reapply-form") |> render_submit()
      refute has_element?(view, "#reapply-dialog")

      assert current_answer(first) == nil

      assert %Answer{answer: "approve", head: @h2, channel: "dashboard"} =
               stored = current_answer(second)

      assert stored.account_user_id == ctx.membership.id
      assert stored.reapplied_from["head"] == @h1
      assert stored.reapplied_from["answered_by"]["user_id"] == t.membership.user_id

      assert has_element?(view, "##{dom(second)}-answer", ctx.user.email)
      assert has_element?(view, "##{dom(second)}-answer", "re-applied from #{t.email}")
      assert has_element?(view, "##{dom(second)}-answer", "a1b2c3d")
      refute has_element?(view, "##{dom(first)}-answer")
      assert has_element?(view, "#review-cleared", "1 of 2 cleared")
      refute has_element?(view, "#bulk-reapply")
      refute has_element?(view, "##{dom(second)}-reapply")

      assert [event] =
               Repo.all(
                 from e in GoodFlows.ProjectEvents.Event,
                   where: e.type == "answer_recorded" and fragment("?->>'head'", e.data) == ^@h2
               )

      assert event.data["reapplied_from_head"] == @h1
      assert event.data["item_id"] == second
    end

    test "QA 6: a re-apply after the head moved stores nothing and says why", ctx do
      {cr, _t, first, _second} = approved_at_h1!(ctx)
      at_h2!(ctx, cr, ["app/other.py"])
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      view |> element("##{dom(first)}-reapply") |> render_click()
      assert has_element?(view, "#reapply-items li", "app/a.py:10")
      assert has_element?(view, "#reapply-dialog", "d4e5f6a")

      doc =
        next_facts(@h3, ["app/other.py"],
          from: @h2,
          patch_id: @patch3,
          before: [
            %{"sha" => @h1, "parents" => [sha(0)], "changed_files" => @h1_files},
            %{"sha" => @h2, "parents" => [@h1], "changed_files" => [file("app/other.py")]}
          ]
        )

      report!(ctx, cr, doc)
      view |> form("#reapply-form") |> render_submit()

      assert render(view) =~ "A new head was reported. Review the items at the new head."
      assert answers_at(@h2) == 0
      assert answers_at(@h3) == 0
      refute has_element?(view, "#reapply-dialog")
    end

    test "the listed items stay fixed while the dialog is open and a stale item stores nothing",
         ctx do
      {cr, t, first, second} = approved_at_h1!(ctx)
      at_h2!(ctx, cr, ["app/other.py"])
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      view |> element("#bulk-reapply", "2") |> render_click()

      _ =
        t.conn
        |> answer(ctx.slug, cr.number, first, %{"head" => @h2, "answer" => "approve"})
        |> json_response(201)

      _ = project_event(view, ctx)
      assert has_element?(view, "#reapply-items li", "app/a.py:10")
      assert has_element?(view, "#reapply-items li", "app/b.py:20")

      view |> form("#reapply-form") |> render_submit()
      assert has_element?(view, "#flash-error", "Nothing was re-applied")
      assert has_element?(view, "#flash-error", "app/a.py:10 was answered")
      refute has_element?(view, "#flash-error", "app/b.py:20")
      assert has_element?(view, "#flash-error", "Review the items again")
      assert current_answer(second) == nil
      assert current_answer(first).channel == "cli"
    end

    test "a re-apply on a closed change request stores nothing and says why", ctx do
      {cr, _t, first, _second} = approved_at_h1!(ctx)
      at_h2!(ctx, cr, ["app/other.py"])
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      view |> element("##{dom(first)}-reapply") |> render_click()
      close!(ctx, cr.number)
      view |> form("#reapply-form") |> render_submit()

      assert has_element?(view, "#flash-error", "This change request is no longer open")
      assert has_element?(view, "#flash-error", "nothing was re-applied")
      assert has_element?(view, "#flash-error", "once it is reopened")
      assert answers_at(@h2) == 0
    end

    test "a re-applicable question, whose paths are unknown, is left out of the bulk re-apply",
         ctx do
      t = member_t(ctx)
      cr = create!(ctx)

      claims = fn head_claims ->
        Map.put(head_claims, "questions", [
          %{
            "id" => "q1",
            "text" => "Keep the cache?",
            "options" => ["keep", "drop"],
            "recommendation" => "keep"
          }
        ])
      end

      facts!(ctx.sk_conn, ctx.slug, cr.number, @h1, files: @h1_files, patch_id: @patch1)
      claims!(ctx.sk_conn, ctx.slug, cr.number, @h1, claims.(open_claims(cr.number)))
      packet = packet(ctx.sk_conn, ctx.slug, cr.number)

      for item <- items(packet, "open_item") do
        _ =
          t.conn
          |> answer(ctx.slug, cr.number, item["id"], %{"head" => @h1, "answer" => "approve"})
          |> json_response(201)
      end

      question = item!(packet, "question")["id"]

      _ =
        t.conn
        |> answer(ctx.slug, cr.number, question, %{
          "head" => @h1,
          "answer" => "choose",
          "option" => "keep"
        })
        |> json_response(201)

      report!(ctx, cr, next_facts(@h2, ["app/other.py"], []))
      claims!(ctx.sk_conn, ctx.slug, cr.number, @h2, claims.(open_claims(cr.number)))

      earlier = item!(packet(ctx.sk_conn, ctx.slug, cr.number), "question")["earlier_answer"]
      assert earlier["reapplicable"] == true
      assert %{"commits" => 1, "item_paths_changed" => nil} = earlier["changed_since"]

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))
      assert has_element?(view, "##{dom(question)}-reapply")
      assert has_element?(view, "#bulk-reapply", "Re-apply 2 unchanged")

      view |> element("#bulk-reapply") |> render_click()
      assert has_element?(view, "#reapply-items li", "app/a.py:10")
      assert has_element?(view, "#reapply-items li", "app/b.py:20")
      refute has_element?(view, "#reapply-items", "Keep the cache?")
    end

    test "an item whose earlier answer has no recorded content is left out of the bulk re-apply",
         ctx do
      {cr, _t, first, second} = approved_at_h1!(ctx)

      Repo.update_all(from(a in Answer, where: a.item_id == ^first),
        set: [content_digest: nil]
      )

      at_h2!(ctx, cr, ["app/other.py"])

      assert %{"content_changed" => nil, "changed_since" => %{"item_paths_changed" => false}} =
               packet(ctx.sk_conn, ctx.slug, cr.number)["items"]
               |> Enum.find(&(&1["id"] == first))
               |> Map.fetch!("earlier_answer")

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))
      assert has_element?(view, "##{dom(first)}-reapply")
      assert has_element?(view, "##{dom(second)}-reapply")
      assert has_element?(view, "#bulk-reapply", "Re-apply 1 unchanged")

      view |> element("#bulk-reapply") |> render_click()
      assert has_element?(view, "#reapply-items li", "app/b.py:20")
      refute has_element?(view, "#reapply-items", "app/a.py:10")
    end

    test "QA 9: a moved open item is left out of the bulk re-apply and says it changed", ctx do
      {cr, _t, first, second} = approved_at_h1!(ctx)
      [entry, other] = @left_open

      h1_commit = %{
        "sha" => @h1,
        "parents" => [sha(0)],
        "changed_files" => @h1_files ++ [file("app/c.py")]
      }

      at_h2!(ctx, cr, ["app/other.py"], [%{entry | "location" => "app/c.py:5"}, other],
        before: [h1_commit]
      )

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      assert has_element?(view, "##{dom(first)}-content-changed")
      refute has_element?(view, "##{dom(second)}-content-changed")
      assert has_element?(view, "##{dom(first)}-reapply")
      assert has_element?(view, "#bulk-reapply", "1")

      view |> element("#bulk-reapply") |> render_click()
      assert has_element?(view, "#reapply-items li", "app/b.py:20")
      refute has_element?(view, "#reapply-items", "app/c.py")
    end

    test "QA 8: after a rebase the item says it cannot tell what changed, outside the bulk",
         ctx do
      {cr, _t, first, _second} = approved_at_h1!(ctx)
      rebased = "e0e0e0e" <> String.duplicate("4", 33)

      doc =
        next_facts(@h2, ["app/other.py"],
          from: rebased,
          before: [%{"sha" => rebased, "parents" => [sha(0)], "changed_files" => @h1_files}]
        )

      report!(ctx, cr, doc)
      claims!(ctx.sk_conn, ctx.slug, cr.number, @h2, open_claims(cr.number))
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      assert has_element?(view, "##{dom(first)}-changed-since", "Can't tell what changed")
      assert has_element?(view, "##{dom(first)}-reapply")
      refute has_element?(view, "#bulk-reapply")
    end

    test "QA 7: a carried item offers no re-apply", ctx do
      {cr, _t, first, second} = approved_at_h1!(ctx)
      report!(ctx, cr, next_facts(@h2, [], patch_id: @patch1))
      claims!(ctx.sk_conn, ctx.slug, cr.number, @h2, open_claims(cr.number))
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      for id <- [first, second] do
        assert has_element?(view, "##{dom(id)}-answer", "carried from a1b2c3d")
        refute has_element?(view, "##{dom(id)}-reapply")
      end

      refute has_element?(view, "#bulk-reapply")
    end

    test "QA 10: a withdrawn re-apply offers no re-apply, and the item can still be approved",
         ctx do
      {cr, _t, first, _second} = approved_at_h1!(ctx)
      at_h2!(ctx, cr, ["app/other.py"])
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, cr.number))

      view |> element("##{dom(first)}-reapply") |> render_click()
      view |> form("#reapply-form") |> render_submit()
      assert has_element?(view, "##{dom(first)}-answer", "re-applied from")

      view |> element("##{dom(first)}-unapprove") |> render_click()
      assert current_answer(first) == nil
      refute has_element?(view, "##{dom(first)}-reapply")
      assert has_element?(view, "##{dom(first)}-earlier", "a1b2c3d")

      view |> element("##{dom(first)}-approve") |> render_click()
      assert %Answer{answer: "approve", reapplied_from: nil} = current_answer(first)
    end
  end

  describe "merge conflict resolutions" do
    @migration "app/priv/repo/migrations/1_x.exs"
    @plain "app/lib/y.ex"

    defp resolution_ci!(ctx, commit, outcome) do
      ctx.sk_conn
      |> post_json("/api/v1/projects/#{ctx.slug}/workflow-runs", run_document(commit, outcome))
      |> json_response(201)
    end

    defp resolved!(ctx, paths, glob_outcome \\ "needs_review") do
      policy!(ctx.sk_conn, ctx.slug, %{
        "paths" => [%{"glob" => "app/priv/repo/**", "outcome" => glob_outcome}],
        "evidence" => %{"required_workflows" => ["ci"]}
      })

      number = mergeable!(ctx.sk_conn, ctx.slug, sha(1))
      resolution_ci!(ctx, sha(1), "passed")
      lease = acquire!(ctx.sk_conn, ctx.slug, number, sha(1), sha(200))

      ctx.sk_conn
      |> put_json(lease_path(ctx.slug, lease["id"], "/resolution"), %{
        "commit" => sha(900),
        "paths" => paths,
        "patch_id" => sha(77)
      })
      |> json_response(200)

      number
    end

    test "the evidence panel shows the merge resolution's workflows on their own row", ctx do
      number = resolved!(ctx, [@plain])
      resolution_ci!(ctx, sha(900), "passed")
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, number))

      assert has_element?(view, "#workflow-ci[data-state=passed]", "Passed")
      assert has_element?(view, "#evidence-panel", "On the merge resolution")
      assert has_element?(view, "#resolution-workflow-ci[data-state=passed]", "Passed")
      assert has_element?(view, "#resolution-workflow-ci-run", "Judged run")
    end

    test "QA 3: a resolved migration path is a review item with its glob, path and commit",
         ctx do
      number = resolved!(ctx, [@migration, @plain])
      resolution_ci!(ctx, sha(900), "passed")
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, number))

      assert has_element?(view, "#header-verdict", "Needs review")

      assert has_element?(
               view,
               "#summary-merge_conflict_resolved[href='#review-group-merge_conflict_resolved']",
               "1 resolved merge conflict"
             )

      group = "#review-group-merge_conflict_resolved"
      assert has_element?(view, "#{group} h3", "Resolved merge conflict")
      assert has_element?(view, "#{group}-cleared", "0 of 1 cleared")
      assert has_element?(view, "#{group}-explainer", "request a change")

      dom = item_id(ctx, number, "merge_conflict_resolved")
      subject = "#{group} ##{dom}-subject"
      assert has_element?(view, subject, "app/priv/repo/**")
      assert has_element?(view, subject, @migration)
      assert has_element?(view, subject, String.slice(sha(900), 0, 7))
      refute has_element?(view, subject, @plain)
      refute has_element?(view, "#verdict-panel", @plain)

      assert has_element?(view, "##{dom}-approve")
      assert has_element?(view, "##{dom}-request_change")

      view |> element("##{dom}-approve") |> render_click()
      assert has_element?(view, "#{group}-cleared", "1 of 1 cleared")
    end

    test "a resolved path in a driven feature shows the feature and its resolved paths", ctx do
      policy!(ctx.sk_conn, ctx.slug, %{
        "evidence" => %{"required_workflows" => []},
        "coverage" => %{"unmapped_areas" => "ignore", "undriven_features" => "ignore"}
      })

      number = mergeable!(ctx.sk_conn, ctx.slug, sha(1), attrs: %{"change_id" => "add-export"})

      ctx.sk_conn
      |> post_json("/api/v1/projects/#{ctx.slug}/feature-index", %{
        "features" => [feature("checkout", ["app/lib/checkout/**"])]
      })
      |> json_response(201)

      digest =
        ctx.sk_conn
        |> post_json(
          cr_path(ctx.slug, number, "/scenario-sets"),
          set_body(intent_fm("add-export"))
        )
        |> json_response(201)
        |> get_in(["data", "digest"])

      ctx.sk_conn
      |> post_json(
        "/api/v1/projects/#{ctx.slug}/verify-runs",
        run_doc(digest, "intent", sha(1), [result("S1"), result("S2")],
          features: [%{"id" => "checkout", "entry_point" => nil, "result" => "passed"}]
        )
      )
      |> json_response(201)

      lease = acquire!(ctx.sk_conn, ctx.slug, number, sha(1), sha(200))

      ctx.sk_conn
      |> put_json(lease_path(ctx.slug, lease["id"], "/resolution"), %{
        "commit" => sha(900),
        "paths" => ["app/lib/checkout/a.ex"],
        "patch_id" => nil
      })
      |> json_response(200)

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, number))

      subject = "##{item_id(ctx, number, "merge_conflict_resolved")}-subject"
      assert has_element?(view, subject, "Feature checkout")
      assert has_element?(view, subject, "checkout")
      assert has_element?(view, subject, "app/lib/checkout/a.ex")
      assert has_element?(view, subject, String.slice(sha(900), 0, 7))
    end

    test "merge-result workflow reasons name the workflow and the merge commit", ctx do
      number = resolved!(ctx, [@plain])
      short = String.slice(sha(900), 0, 7)
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, number))

      assert has_element?(view, "#header-verdict", "Pending")

      assert has_element?(
               view,
               "#verdict-line-pending",
               "The ci workflow has not finished on the resolved merge commit"
             )

      assert has_element?(
               view,
               "#reasons li[data-rule=merge_result_workflow_missing]",
               "The ci workflow has not finished a run on the resolved merge commit, #{short}."
             )

      assert has_element?(
               view,
               "#reasons li[data-rule=merge_result_workflow_missing]",
               "Run ci on that commit"
             )

      refute has_element?(view, "#verdict-panel", "merge_result_workflow_missing")

      lease = Repo.get_by!(GoodFlows.MergeLeases.Lease, state: "active")
      assert ctx.sk_conn |> release(ctx.slug, lease.id) |> response(204)
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, number))

      assert has_element?(
               view,
               "#reasons li[data-rule=merge_result_workflow_missing]",
               "Acquire the merge lease again to merge afresh; the resolution is dropped and must be reported again."
             )

      refute has_element?(view, "#reasons", "Run ci on that commit")

      lease = acquire!(ctx.sk_conn, ctx.slug, number, sha(1), sha(200))

      ctx.sk_conn
      |> put_json(lease_path(ctx.slug, lease["id"], "/resolution"), %{
        "commit" => sha(900),
        "paths" => [@plain],
        "patch_id" => sha(77)
      })
      |> json_response(200)

      resolution_ci!(ctx, sha(900), "failed")
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, number))

      assert has_element?(
               view,
               "#verdict-line-blocked",
               "The ci workflow failed on the resolved merge commit"
             )

      assert has_element?(
               view,
               "#reasons li[data-rule=merge_result_workflow_failed]",
               "The ci workflow failed on the resolved merge commit, #{short}."
             )

      assert has_element?(
               view,
               "#reasons li[data-rule=merge_result_workflow_failed]",
               "Fix the resolution"
             )

      refute has_element?(view, "#reasons", "Acquire the merge lease again")

      assert ctx.sk_conn |> release(ctx.slug, lease["id"]) |> response(204)
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, number))

      assert has_element?(
               view,
               "#reasons li[data-rule=merge_result_workflow_failed]",
               "Acquire the merge lease again, fix the resolution in a new merge commit and report it again."
             )

      refute has_element?(view, "#reasons", "run ci on it and report the resolution again")
    end

    test "a resolution on a blocked glob names the glob, the paths and the next step", ctx do
      number = resolved!(ctx, [@migration], "blocked")
      resolution_ci!(ctx, sha(900), "passed")
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, number))

      assert has_element?(view, "#header-verdict", "Blocked")
      assert has_element?(view, "#verdict-line-blocked", "1 resolved merge conflict")

      line = "#reasons li[data-rule=merge_conflict_resolved]"
      assert has_element?(view, line, "app/priv/repo/**")
      assert has_element?(view, line, @migration)
      assert has_element?(view, line, "merge main into the branch and push")
      refute has_element?(view, "#review-group-merge_conflict_resolved")
    end
  end
end
