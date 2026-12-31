defmodule GoodFlowsWeb.ChangeRequestCodeReviewsLiveTest do
  @moduledoc """
  The code reviews panel of the change request page and an opened review
  (`GoodFlowsWeb.ChangeRequestLive.CodeReview`).
  """
  # Measures times and changes the global Logger level.
  use GoodFlowsWeb.ConnCase, async: false
  use Mimic

  import ExUnit.CaptureLog
  import GoodFlows.AccountsFixtures
  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.CodeReviewFixtures
  import GoodFlows.MergeFixtures
  import GoodFlows.ReviewFixtures
  import GoodFlows.SpryFixtures
  import Phoenix.LiveViewTest

  alias GoodFlows.CodeReviews.CodeReview
  alias GoodFlows.ProjectEvents
  alias GoodFlows.Repo
  alias GoodFlowsWeb.ScenarioMarkdown

  @max_report 1_048_576

  # The first formatting loads the renderer, which can outlast the time limit
  # of a large review on a busy machine.
  setup_all do
    ScenarioMarkdown.to_html("# Loaded", keep_all: true)
    :ok
  end

  # The page formats in tasks of its own.
  setup :set_mimic_global
  setup :api_setup
  setup :register_and_log_in_user

  setup %{account: account, user: user} = ctx do
    membership = account_user_fixture(account, user, :member)
    project = project_fixture(account)
    number = create_cr(ctx.sk_conn, project.slug)["number"]
    facts!(ctx.sk_conn, project.slug, number, sha(1))
    %{membership: membership, project: project, slug: project.slug, number: number}
  end

  defp post!(ctx, overrides, number \\ nil) do
    review = code_review(sha(1), overrides)
    code_review!(ctx.sk_conn, ctx.slug, number || ctx.number, review)
    review["review_id"]
  end

  defp page_path(ctx, number),
    do:
      "/dashboard/accounts/#{ctx.account.slug}/projects/#{ctx.slug}/change-requests/#{number || ctx.number}"

  defp open_page(ctx, number \\ nil) do
    {:ok, view, _html} = live(ctx.conn, page_path(ctx, number))
    view
  end

  defp close!(ctx),
    do:
      ctx.sk_conn |> post_json(cr_path(ctx.slug, ctx.number, "/close"), "") |> json_response(200)

  defp toggle(view, id), do: view |> element("#code-review-#{id}-toggle") |> render_click()

  # The opened review's own LiveView, once it has loaded.
  defp open_review(view, id) do
    toggle(view, id)
    child = find_live_child(view, "code-review-#{id}-content")
    render(child)
    child
  end

  # What the Listener broadcasts after a commit, which the SQL sandbox
  # never does.
  defp project_event(ctx) do
    Phoenix.PubSub.broadcast(
      GoodFlows.PubSub,
      ProjectEvents.topic(ctx.project.id),
      {:project_event, ctx.project.id}
    )
  end

  defp eventually(fun, deadline) do
    cond do
      fun.() ->
        true

      System.monotonic_time(:millisecond) > deadline ->
        false

      true ->
        receive after: (20 -> eventually(fun, deadline))
    end
  end

  defp within(ms, fun), do: eventually(fun, System.monotonic_time(:millisecond) + ms)

  defp row_ids(view) do
    view
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query("#code-reviews > tr:not(.hidden)")
    |> LazyHTML.attribute("id")
  end

  defp text(view, selector), do: view |> element(selector) |> render() |> text_of()

  defp text_of(html),
    do: html |> LazyHTML.from_fragment() |> LazyHTML.text() |> String.replace(~r/\s+/, " ")

  defp state(view),
    do: inspect(:sys.get_state(view.pid), limit: :infinity, printable_limit: :infinity)

  describe "verdict reasons about code reviews" do
    setup ctx do
      claims!(ctx.sk_conn, ctx.slug, ctx.number, sha(1))
      settings = %{"required" => true, "failed_outcome" => "blocked", "max_failed" => 2}
      policy!(ctx.sk_conn, ctx.slug, %{"code_review" => settings})
      :ok
    end

    test "say what is missing or failed and link to the reviews", ctx do
      view = open_page(ctx)
      missing = "#reasons li[data-rule=code_review_missing]"
      assert text(view, missing) =~ "Review the newest commit and post the review."
      assert has_element?(view, "#{missing} a[href='#code-reviews-panel']")

      failed = post!(ctx, %{"outcome" => "fix_first"})
      post!(ctx, %{"dirty" => true})
      view = open_page(ctx)
      link = "a[href='#code-review-#{failed}']"

      assert has_element?(
               view,
               "#verdict-line-blocked #{link}",
               "The newest review of committed code failed"
             )

      sentence = "#reasons li[data-rule=code_review_failed]"
      assert text(view, sentence) =~ "The newest review of committed code said not to merge"
      assert text(view, sentence) =~ "post a new review"
      assert has_element?(view, "#{sentence} #{link}")
      assert has_element?(view, "tr#code-review-#{failed}")
    end

    test "that were open at merge ask for nothing more", ctx do
      ctx.sk_conn |> merged(ctx.slug, ctx.number, sha(100)) |> json_response(200)
      view = open_page(ctx)
      missing = text(view, "#reasons li[data-rule=code_review_missing]")
      assert missing =~ "The policy asked for a code review, and nobody had posted one"
      refute missing =~ "Review the newest commit"
    end

    test "that need a person show as a review item, and after merge in words", ctx do
      for _n <- 1..2, do: post!(ctx, %{"outcome" => "fix_first"})
      view = open_page(ctx)
      assert has_element?(view, "#summary-code_review", "1 code review decision")
      assert has_element?(view, "#review-group-code_review", "2 code reviews")

      ctx.sk_conn |> merged(ctx.slug, ctx.number, sha(100)) |> json_response(200)
      view = open_page(ctx)

      assert has_element?(
               view,
               "#reasons li[data-rule=code_review_needs_person]",
               "had to decide"
             )
    end
  end

  describe "the review item (require-code-reviews QA 7)" do
    setup ctx do
      claims!(ctx.sk_conn, ctx.slug, ctx.number, sha(1))
      review_policy!(ctx, %{"failed_outcome" => "needs_review"}, 0)
      :ok
    end

    defp review_policy!(ctx, settings, previous),
      do: policy!(ctx.sk_conn, ctx.slug, %{"code_review" => settings}, previous)

    defp item_id(ctx) do
      item = ctx.sk_conn |> packet(ctx.slug, ctx.number) |> item!("code_review")
      "item-" <> String.replace(item["id"], ":", "-")
    end

    test "shows what the reviewer said, opens the review and takes the approval", ctx do
      id =
        post!(ctx, %{
          "outcome" => "dont_ship",
          "reviewer" => %{"name" => "gs-review", "model" => "opus"},
          "findings" => [finding("blocker", %{"title" => "Loses data"}), finding("note")]
        })

      view = open_page(ctx)
      item = item_id(ctx)
      assert has_element?(view, "#review-group-code_review h3", "Code review")

      shown = text(view, "##{item}-subject")

      for part <-
            ["Don't ship", String.slice(sha(1), 0, 7), "1 blocker", "0 should fix"] ++
              ["1 note", "gs-review", "opus", "self-reported"],
          do: assert(shown =~ part)

      refute shown =~ "uncommitted"
      refute shown =~ "Loses data"
      assert has_element?(view, "##{item}-approve")
      assert has_element?(view, "##{item}-request_change", "Request change")

      for _n <- 1..2 do
        view |> element("##{item}-review[href='#code-review-#{id}']") |> render_click()
        assert has_element?(view, "#code-review-#{id}-toggle[aria-expanded=true]")
      end

      child = find_live_child(view, "code-review-#{id}-content")
      assert text(child, "#code-review-#{id}-finding-1") =~ "Loses data"
      assert has_element?(child, "#code-review-#{id}-report", "Nothing to fix.")

      view |> element("##{item}-approve") |> render_click()
      assert has_element?(view, "##{item}[data-state=cleared]", "Approved")
      assert has_element?(view, "#header-verdict", "Mergeable")
    end

    test "names the review in the re-apply dialog after the code changed", ctx do
      post!(ctx, %{"outcome" => "fix_first"})
      view = open_page(ctx)
      item = item_id(ctx)
      view |> element("##{item}-approve") |> render_click()

      facts!(ctx.sk_conn, ctx.slug, ctx.number, sha(2))
      claims!(ctx.sk_conn, ctx.slug, ctx.number, sha(2))
      view = open_page(ctx)
      assert has_element?(view, "##{item}[data-state=open]")
      view |> element("##{item}-reapply") |> render_click()

      assert text(view, "#reapply-items") =~
               "Fix first · #{String.slice(sha(1), 0, 7)} · gs-review"
    end

    test "says that a review read uncommitted code", ctx do
      review_policy!(ctx, %{"required" => true}, 1)
      for _n <- 1..100, do: post!(ctx, %{"dirty" => true})
      view = open_page(ctx)
      assert text(view, "##{item_id(ctx)}-subject") =~ "Read uncommitted code"
      assert has_element?(view, "#review-group-code_review", "100 code reviews")
    end
  end

  describe "the list (QA scenario 12)" do
    test "shows new reviews live, newest first, and the same after merge", ctx do
      view = open_page(ctx)
      assert has_element?(view, "#no-code-reviews", "No code review has been posted")

      head =
        post!(ctx, %{
          "reviewer" => %{"name" => "gs-review", "model" => "opus"},
          "findings" => [finding("blocker"), finding("note"), finding("note")]
        })

      # Its first seven characters differ from those of the head.
      other_commit = String.duplicate("9", 40)
      older = post!(ctx, %{"commit" => other_commit, "outcome" => "fix_first"})
      older_ship = post!(ctx, %{"commit" => other_commit})
      dirty = post!(ctx, %{"dirty" => true, "outcome" => "dont_ship"})
      project_event(ctx)

      newest_first = for id <- [dirty, older_ship, older, head], do: "code-review-#{id}"
      assert within(2_000, fn -> row_ids(view) == newest_first end)

      assert_listed = fn view ->
        assert row_ids(view) == newest_first
        assert text(view, "#code-review-#{head}-outcome") =~ "Ship"
        assert text(view, "#code-review-#{older}-outcome") =~ "Fix first"
        assert text(view, "#code-review-#{dirty}-outcome") =~ "Don't ship"

        for {id, kind} <- [{head, "primary"}, {older_ship, "neutral"}, {dirty, "neutral"}],
            do: assert(has_element?(view, "#code-review-#{id}-outcome .status-badge-#{kind}"))

        covers = "#code-review-#{head}-covers"
        assert text(view, covers) =~ String.slice(sha(1), 0, 7)
        assert text(view, covers) =~ "Covers the current head"
        assert text(view, "#code-review-#{older}-covers") =~ "9999999 Covers another commit only"
        assert text(view, "#code-review-#{dirty}-covers") =~ "Read uncommitted code"
        refute text(view, "#code-review-#{dirty}-covers") =~ "Covers"

        reviewer = text(view, "#code-review-#{head}-reviewer")
        for shown <- ["gs-review", "opus", "Self-reported"], do: assert(reviewer =~ shown)
        assert text(view, "#code-review-#{older}-reviewer") =~ "Self-reported"

        assert text(view, "#code-review-#{head}-counts") =~ ~r/1 blocker 0 should fix 2 notes/
        assert text(view, "#code-review-#{head}-stored") =~ ~r/\d{4}-\d\d-\d\d \d\d:\d\d UTC/
      end

      assert_listed.(view)
      ctx.sk_conn |> merged(ctx.slug, ctx.number, sha(0xC1)) |> json_response(200)
      assert_listed.(open_page(ctx))
    end

    test "is the same on a closed change request", ctx do
      id = post!(ctx, %{})
      close!(ctx)
      view = open_page(ctx)

      assert row_ids(view) == ["code-review-#{id}"]
      assert text(view, "#code-review-#{id}-covers") =~ "Covers the current head"

      assert view
             |> open_review(id)
             |> has_element?("#code-review-#{id}-report", "Nothing to fix.")
    end
  end

  describe "a change stored while the page loads" do
    @change_request ~r/FROM "change_requests".*"number" = \$2/

    # Runs `fun` each time a page has made a query like `read`, before the page
    # goes on. What `fun` itself reads does not count.
    defp after_page_reads(read, fun) do
      ref = make_ref()

      store = fn ->
        Process.put(ref, :storing)
        fun.()
      end

      handler = fn _event, _measurements, %{query: query}, _config ->
        if query =~ read and Process.get(ref) == nil,
          do: store |> Task.async() |> Task.await(30_000)
      end

      :telemetry.attach(ref, [:good_flows, :repo, :query], handler, nil)
      on_exit(fn -> :telemetry.detach(ref) end)
      ref
    end

    defp first_time(fun) do
      calls = :counters.new(1, [])

      fn ->
        :counters.add(calls, 1, 1)
        if :counters.get(calls, 1) == 1, do: fun.()
      end
    end

    defp move_head!(ctx, head) do
      facts!(ctx.sk_conn, ctx.slug, ctx.number, head)
      claims!(ctx.sk_conn, ctx.slug, ctx.number, head)
      post!(ctx, %{"commit" => head})
    end

    # The covered commits, the head in Details and the verdict's head are
    # `head`, and claims are shown, which the head of the setup has none of.
    defp assert_at_head(html, head) do
      page = LazyHTML.from_document(html)
      shown = &(page |> LazyHTML.query(&1) |> LazyHTML.text() |> String.replace(~r/\s+/, " "))
      short = String.slice(head, 0, 7)

      assert Regex.scan(~r/(\w{7}) Covers the current head/, shown.("#code-reviews"),
               capture: :all_but_first
             ) == [[short]]

      assert shown.("#details-panel") =~ ~r/Head ?#{short}/
      assert shown.("#workflow-runs-summary") =~ short
      refute shown.("#claims-summary") =~ "No claims"
    end

    test "leaves the whole page at the head it read, until the new head's event", ctx do
      [first, second, third] = for digit <- ~w(b c d), do: String.duplicate(digit, 40)
      move_head!(ctx, first)

      moving = after_page_reads(@change_request, first_time(fn -> move_head!(ctx, second) end))
      conn = get(ctx.conn, page_path(ctx, nil))
      :telemetry.detach(moving)
      assert_at_head(html_response(conn, 200), first)

      moving = after_page_reads(@change_request, first_time(fn -> move_head!(ctx, third) end))
      {:ok, view, html} = live(conn)
      :telemetry.detach(moving)
      assert_at_head(html, second)

      covers = "#code-reviews tr:first-child [id$=-covers]"
      assert text(view, covers) =~ "ddddddd Covers another commit only"
      project_event(ctx)
      assert within(2_000, fn -> text(view, covers) =~ "ddddddd Covers the current head" end)
      assert_at_head(render(view), third)
    end

    # A review of the commit before the head, which changes only `path`.
    defp earlier_review!(ctx, path) do
      earlier = %{"sha" => sha(1), "parents" => [sha(0)], "changed_files" => [file("lib/a.ex")]}
      last = %{"sha" => sha(2), "parents" => [sha(1)], "changed_files" => [file(path)]}

      facts =
        Map.put(git_facts(sha(2), files: [file("lib/a.ex"), file(path)]), "commits", [
          earlier,
          last
        ])

      ctx.sk_conn
      |> post_json(cr_path(ctx.slug, ctx.number, "/git-facts"), facts)
      |> json_response(201)

      post!(ctx, %{})
    end

    # `change` is stored while the first HTML is made, which shows the text
    # `before` in `selector` and coverage that agrees with it. The page that
    # then connects shows `later` and the coverage that goes with that.
    defp assert_agrees(ctx, id, change, selector, {before, covers_before}, {later, covers_later}) do
      after_page_reads(@change_request, first_time(change))
      conn = get(ctx.conn, page_path(ctx, nil))
      page = conn |> html_response(200) |> LazyHTML.from_document()
      covers = "#code-review-#{id}-covers"
      assert page |> LazyHTML.query(selector) |> LazyHTML.text() =~ before
      assert page |> LazyHTML.query(covers) |> LazyHTML.text() =~ covers_before

      {:ok, view, _html} = live(conn)
      assert text(view, selector) =~ later
      assert text(view, covers) =~ covers_later
    end

    test "leaves the coverage at the target branch it shows", ctx do
      id = earlier_review!(ctx, "docs/a.txt")
      # Without Git facts for its new target, no earlier commit counts.
      retarget = fn ->
        ctx.sk_conn |> retarget(ctx.slug, ctx.number, "dev") |> json_response(200)
      end

      before = {"main", "Covers the current head"}
      later = {"dev", "Covers another commit only"}
      assert_agrees(ctx, id, retarget, "#target-branch", before, later)
    end

    test "leaves the coverage at the policy version it shows", ctx do
      id = earlier_review!(ctx, "notes/a.txt")
      ignore = %{"evidence" => %{"ignore_paths" => ["notes/**"]}}
      write = fn -> policy!(ctx.sk_conn, ctx.slug, ignore) end
      before = {"Policy version 0", "Covers another commit only"}
      later = {"Policy version 1", "Covers the current head"}
      assert_agrees(ctx, id, write, "#verdict-policy-link", before, later)
    end

    test "is shown when its event comes before the page has loaded", ctx do
      conn = get(ctx.conn, page_path(ctx, nil))

      after_page_reads(
        @change_request,
        first_time(fn ->
          close!(ctx)
          project_event(ctx)
        end)
      )

      {:ok, view, _html} = live(conn)
      closed = "A closed change request has no current verdict."
      assert within(2_000, fn -> has_element?(view, "#verdict-panel", closed) end)
    end
  end

  describe "an opened review (QA scenario 13)" do
    @attacks ~s|<script>window.pwned = 1</script> <img src=x onerror="window.pwned = 1"> \n\n[go](javascript:window.pwned=1)|

    test "is complete and safe", ctx do
      report = """
      # Summary

      | Check | Result |
      |---|---|
      | tests | ok |

      <details>
      <summary>Checks</summary>
      12 passed, 1 FAILED
      </details>

      Returns Vec<String>.

      <script>window.pwned = 1</script>

      #{@attacks}
      """

      finding =
        finding("should_fix", %{
          "confidence" => "plausible",
          "title" => "Title <b>as sent</b>",
          "description" => "Described. " <> @attacks,
          "path" => "lib/a.ex",
          "line" => 42,
          "suggested_fix" => "Fix **it**. " <> @attacks
        })

      id = post!(ctx, %{"report" => report, "findings" => [finding, finding("note")]})
      child = ctx |> open_page() |> open_review(id)

      assert has_element?(child, "#code-review-#{id}-report h1", "Summary")
      assert has_element?(child, "#code-review-#{id}-report td", "tests")
      shown = text(child, "#code-review-#{id}-report")

      for kept <- ["12 passed, 1 FAILED", "<details>", "Vec<String>", "<script>window.pwned"],
          do: assert(shown =~ kept)

      first = text(child, "#code-review-#{id}-finding-1")

      for kept <- ["Should fix", "Plausible", "Title <b>as sent</b>", "Described.", "lib/a.ex:42"],
          do: assert(first =~ kept)

      assert has_element?(child, "#code-review-#{id}-finding-1-fix strong", "it")
      assert text(child, "#code-review-#{id}-finding-1-fix") =~ "<img src=x onerror="
      assert has_element?(child, "#code-review-#{id}-finding-2", "What goes wrong.")
      refute has_element?(child, "#code-review-#{id}-finding-2-fix")

      for attack <- ["script", "img", "[onerror]", "[href*='javascript' i]"],
          do: refute(has_element?(child, attack))
    end

    test "lets the keyboard scroll a report over 20,000 bytes, and only that", ctx do
      view = open_page(ctx)

      for {bytes, attributes} <- [{20_001, {["region"], ["0"]}}, {20_000, {[], []}}] do
        id = post!(ctx, %{"report" => String.duplicate("a", bytes)})
        send(view.pid, :refresh)
        report = view |> open_review(id) |> element("#code-review-#{id}-report") |> render()
        box = report |> LazyHTML.from_fragment() |> LazyHTML.query("#code-review-#{id}-report")
        shown = {LazyHTML.attribute(box, "role"), LazyHTML.attribute(box, "tabindex")}
        assert {bytes, shown} == {bytes, attributes}
      end
    end

    test "says when a review has no findings", ctx do
      id = post!(ctx, %{})
      child = ctx |> open_page() |> open_review(id)
      assert has_element?(child, "#code-review-#{id}-no-findings")
      assert has_element?(child, "#code-review-#{id}-report", "Nothing to fix.")
    end

    test "stays open when another review arrives, until it is closed", ctx do
      id = post!(ctx, %{})
      view = open_page(ctx)
      child = open_review(view, id)

      new = post!(ctx, %{})
      project_event(ctx)
      assert within(2_000, fn -> has_element?(view, "#code-review-#{new}") end)

      assert find_live_child(view, "code-review-#{id}-content").pid == child.pid
      assert has_element?(child, "#code-review-#{id}-report", "Nothing to fix.")

      toggle(view, id)
      refute find_live_child(view, "code-review-#{id}-content")
      refute "code-review-#{id}-details" in row_ids(view)
      assert view |> open_review(id) |> has_element?("#code-review-#{id}-report")
    end

    # Moving a row in the browser drops keyboard focus and scrolls an open
    # report to its top. A stream never moves the rows it has.
    test "keeps its row in place, directly above its details, when others arrive", ctx do
      [oldest, middle, newest] = for _ <- 1..3, do: post!(ctx, %{})
      view = open_page(ctx)
      for id <- [oldest, newest, middle], do: open_review(view, id)

      added = for _ <- 1..2, do: post!(ctx, %{})
      project_event(ctx)

      open = for id <- [newest, middle, oldest], part <- ["", "-details"], do: "#{id}#{part}"
      expected = for id <- Enum.reverse(added) ++ open, do: "code-review-#{id}"
      assert within(2_000, fn -> row_ids(view) == expected end)
      assert has_element?(view, "#code-reviews[phx-update=stream]")
    end

    test "says that its coverage changed when a new head arrives", ctx do
      id = post!(ctx, %{})
      view = open_page(ctx)
      child = open_review(view, id)
      assert text(view, "#code-review-#{id}-covers") =~ "Covers the current head"

      facts!(ctx.sk_conn, ctx.slug, ctx.number, sha(2))
      project_event(ctx)

      assert within(2_000, fn ->
               text(view, "#code-review-#{id}-covers") =~ "Covers another commit only"
             end)

      assert has_element?(view, "#code-review-#{id}-toggle[aria-expanded=true]")
      assert find_live_child(view, "code-review-#{id}-content").pid == child.pid
    end

    test "is not loaded for someone who has left the account", ctx do
      id = post!(ctx, %{"report" => "MARKERreport"})
      view = open_page(ctx)
      Repo.delete!(ctx.membership)
      child = open_review(view, id)
      assert has_element?(child, "#code-review-#{id}-unavailable")
      refute render(child) =~ "MARKERreport"
    end

    test "arrives on no page left open by someone who has left the account", ctx do
      view = open_page(ctx)
      Repo.delete!(ctx.membership)
      post!(ctx, %{"reviewer" => %{"name" => "MARKERname"}})
      project_event(ctx)

      {path, flash} = assert_redirect(view, 5_000)
      assert path == "/dashboard"
      assert flash["error"] =~ "You are no longer a member of #{ctx.account.name}."
    end
  end

  describe "speed (QA scenario 14)" do
    test "the page reads no report or finding, however many reviews there are", ctx do
      full = create_cr(ctx.sk_conn, ctx.slug)["number"]
      facts!(ctx.sk_conn, ctx.slug, full, sha(1))
      findings = for _ <- 1..200, do: finding("note")
      post!(ctx, %{"report" => String.duplicate("a", @max_report), "findings" => findings}, full)
      [stored] = Repo.all(CodeReview)

      for position <- 2..100 do
        Repo.insert!(
          %{
            stored
            | id: nil,
              review_id: Ecto.UUID.generate(),
              position: position,
              __meta__: %{stored.__meta__ | state: :built}
          },
          log: false
        )
      end

      load = fn number ->
        queries =
          queries(fn ->
            view = open_page(ctx, number)
            assert length(row_ids(view)) == if(number == full, do: 100, else: 0)
            refute has_element?(view, "#code-reviews > .data-table-details")
          end)

        for query <- queries, query =~ ~s("code_reviews"), column <- ~w(report findings) do
          refute query =~ ~s("#{column}")
        end

        length(queries)
      end

      # The posters of the reviews are read in one more query, on each of the two mounts.
      assert load.(full) <= load.(ctx.number) + 2

      # QA scenario 14 measures the exact limit of 200 ms in a browser. This one
      # leaves room for a busy machine.
      median = fn number ->
        times =
          for _ <- 1..5,
              do: fn -> open_page(ctx, number) end |> :timer.tc(:millisecond) |> elem(0)

        times |> Enum.sort() |> Enum.at(2)
      end

      assert median.(full) - median.(ctx.number) < 500
    end

    test "a new review appears while another is being formatted", ctx do
      test = self()

      stub(ScenarioMarkdown, :to_html, fn _text, _opts ->
        send(test, {:formatting, self()})
        Process.sleep(:infinity)
      end)

      id = post!(ctx, %{})
      view = open_page(ctx)
      toggle(view, id)
      assert_receive {:formatting, formatter}, 1_000
      ref = Process.monitor(formatter)

      new = post!(ctx, %{})
      send(view.pid, :refresh)
      assert has_element?(view, "#code-review-#{new}")
      refute_received {:DOWN, ^ref, :process, _pid, _reason}
    end

    test "a review that is never formatted is readable as plain text and holds up nothing", ctx do
      row = "| x | yy |\n"
      head = "| first row | b |\n|---|---|\n"
      last = "| last row | b |"
      size = @max_report - byte_size(head) - byte_size(last)
      report = head <> String.duplicate(row, div(size, byte_size(row))) <> last

      stub(ScenarioMarkdown, :to_html, fn _text, _opts -> Process.sleep(:infinity) end)
      other = post!(ctx, %{})
      id = post!(ctx, %{"report" => report, "findings" => [finding("note")]})
      view = open_page(ctx)
      started = System.monotonic_time(:millisecond)
      toggle(view, id)

      # These would never return if the page waited for the formatting.
      toggle(view, other)
      assert has_element?(view, "#code-review-#{other}-toggle[aria-expanded=true]")

      child = find_live_child(view, "code-review-#{id}-content")
      shown = child |> element("#code-review-#{id}-report") |> render()

      # Half a second, and much more for a busy machine.
      assert System.monotonic_time(:millisecond) - started < 10_000
      assert shown =~ "first row"
      assert shown =~ "last row"
      assert has_element?(child, "#code-review-#{id}-plain")
      refute has_element?(child, "#code-review-#{id}-report table")
      assert has_element?(child, "#code-review-#{id}-finding-1", "What goes wrong.")
    end

    defp format_after(ms) do
      stub(ScenarioMarkdown, :to_html, fn text, opts ->
        Process.sleep(ms)
        call_original(ScenarioMarkdown, :to_html, [text, opts])
      end)
    end

    test "a review over 20,000 bytes is plain text when formatting takes 1,000 ms", ctx do
      format_after(1_000)
      id = post!(ctx, %{"report" => "# Review\n\n" <> String.duplicate("a", 20_000)})
      child = ctx |> open_page() |> open_review(id)

      assert has_element?(child, "#code-review-#{id}-plain")
      refute has_element?(child, "#code-review-#{id}-report h1")
    end

    test "the text of findings counts toward the 20,000 bytes", ctx do
      format_after(1_000)
      half = String.duplicate("a", 10_001)
      finding = finding("note", %{"description" => half, "suggested_fix" => half})
      id = post!(ctx, %{"findings" => [finding]})
      child = ctx |> open_page() |> open_review(id)

      assert has_element?(child, "#code-review-#{id}-plain")
      refute has_element?(child, "#code-review-#{id}-report h1")
    end

    test "a short review is plain text when formatting takes 2,000 ms", ctx do
      format_after(2_000)
      id = post!(ctx, %{})
      child = ctx |> open_page() |> open_review(id)

      assert has_element?(child, "#code-review-#{id}-plain")
      refute has_element?(child, "#code-review-#{id}-report h1")
    end

    test "a short review is formatted even when formatting takes 600 ms", ctx do
      format_after(600)
      finding = finding("note", %{"description" => "Goes **wrong**."})
      report = "# Review\n\n" <> String.duplicate("a", 19_000)
      id = post!(ctx, %{"report" => report, "findings" => [finding]})
      child = ctx |> open_page() |> open_review(id)

      assert has_element?(child, "#code-review-#{id}-report h1", "Review")
      assert has_element?(child, "#code-review-#{id}-finding-1 strong", "wrong")
      refute has_element?(child, "#code-review-#{id}-plain")
    end
  end

  # The SQL that `fun` runs, in this process and in the pages it opens.
  defp queries(fun) do
    test = self()
    ref = make_ref()

    :telemetry.attach(
      ref,
      [:good_flows, :repo, :query],
      fn _event, _measurements, %{query: query}, _config -> send(test, {ref, query}) end,
      nil
    )

    fun.()
    :telemetry.detach(ref)
    received(ref)
  end

  defp received(ref) do
    receive do
      {^ref, query} -> [query | received(ref)]
    after
      0 -> []
    end
  end

  describe "plain text" do
    # One code block, which the server formats well within its time limit.
    defp too_many_lines, do: ["```", "<b>x</b>"] ++ Enum.map(1..100_001, &to_string/1) ++ ["```"]

    test "keeps every line of a report with too many lines to format, escaped", ctx do
      finding = finding("note", %{"description" => "Goes **wrong**."})
      review = %{"report" => Enum.join(too_many_lines(), "\n"), "findings" => [finding]}
      id = post!(ctx, review)
      child = ctx |> open_page() |> open_review(id)

      assert has_element?(child, "#code-review-#{id}-plain")
      refute has_element?(child, "#code-review-#{id}-report b")
      assert words(child, "#code-review-#{id}-report .text-as-sent") == too_many_lines()
      assert has_element?(child, "#code-review-#{id}-finding-1 strong", "wrong")
    end

    # Chrome leaves the blocks it has not laid out out of the accessibility
    # tree, so the visible text is hidden from it and a copy holds all of it.
    test "gives screen readers every line, once", ctx do
      id = post!(ctx, %{"report" => Enum.join(too_many_lines(), "\n")})
      child = ctx |> open_page() |> open_review(id)

      report = "#code-review-#{id}-report"
      assert has_element?(child, "#{report} .text-as-sent[aria-hidden=true]")
      assert has_element?(child, "#{report} .text-as-sent-spoken.sr-only")
      refute has_element?(child, "#{report} [aria-hidden] .text-as-sent-spoken")

      copies = spoken(child, report)
      assert length(copies) > 500
      assert Enum.flat_map(copies, &String.split(&1, "\u2028")) == too_many_lines()
    end

    # What the copy for screen readers holds, one text for each of its blocks.
    defp spoken(child, selector) do
      child
      |> element("#{selector} > .relative > .text-as-sent-spoken")
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.query("p")
      |> LazyHTML.attribute("data-text")
    end

    test "gives screen readers the line ends of a review of fewer lines", ctx do
      stub(ScenarioMarkdown, :to_html, fn _text, _opts -> raise "cannot format" end)
      lines = ["- a", "", "    b \u202Ec\u2069", "\tمرحبا 11"] ++ Enum.map(1..300, &to_string/1)
      id = post!(ctx, %{"report" => Enum.join(lines, "\r\n")})
      child = ctx |> open_page() |> open_review(id)

      report = "#code-review-#{id}-report"
      assert render(element(child, "#{report} .text-as-sent")) =~ "    b \u202Ec\u2069\n"

      # A character that sets a direction would put the lines out of order.
      assert child |> spoken(report) |> Enum.flat_map(&String.split(&1, "\n")) ==
               List.replace_at(lines, 2, "    b c")
    end

    test "adds no attribute when it holds a quotation mark", ctx do
      stub(ScenarioMarkdown, :to_html, fn _text, _opts -> raise "cannot format" end)
      sent = ~s|say "hi" x" onmouseover="window.pwned=1|
      id = post!(ctx, %{"report" => sent})
      child = ctx |> open_page() |> open_review(id)

      refute has_element?(child, "[onmouseover]")
      assert spoken(child, "#code-review-#{id}-report") == [sent]
    end

    test "keeps every line of findings with too many lines to format, escaped", ctx do
      long =
        finding("blocker", %{
          "title" => "Long",
          "description" => Enum.join(too_many_lines(), "\n"),
          "suggested_fix" => "Fix **it**."
        })

      id = post!(ctx, %{"findings" => [long, finding("note")]})
      child = ctx |> open_page() |> open_review(id)

      assert has_element?(child, "#code-review-#{id}-plain")
      refute has_element?(child, "#code-review-#{id}-findings b")

      assert words(child, "#code-review-#{id}-finding-1 > .relative > .text-as-sent") ==
               too_many_lines()

      assert child
             |> spoken("#code-review-#{id}-finding-1")
             |> Enum.flat_map(&String.split(&1, "\u2028")) == too_many_lines()

      assert spoken(child, "#code-review-#{id}-finding-1-fix") == ["Fix **it**."]
      assert text(child, "#code-review-#{id}-finding-1-fix") =~ "Fix **it**."
      assert has_element?(child, "#code-review-#{id}-finding-2", "What goes wrong.")
      assert has_element?(child, "#code-review-#{id}-report h1", "Review")
    end

    test "counts the lines of all findings together", ctx do
      half = "```\n" <> String.duplicate("x\n", 50_000) <> "```"

      id =
        post!(ctx, %{"findings" => List.duplicate(finding("note", %{"description" => half}), 2)})

      child = ctx |> open_page() |> open_review(id)

      assert has_element?(child, "#code-review-#{id}-plain")

      for n <- 1..2,
          do: assert(has_element?(child, "#code-review-#{id}-finding-#{n} .text-as-sent"))

      assert has_element?(child, "#code-review-#{id}-report h1", "Review")
    end

    test "does not replace 60,000 lines that end in CRLF", ctx do
      id = post!(ctx, %{"report" => "```\r\n" <> String.duplicate("x\r\n", 60_000) <> "```"})
      child = ctx |> open_page() |> open_review(id)

      assert has_element?(child, "#code-review-#{id}-report pre")
      refute has_element?(child, "#code-review-#{id}-plain")
    end

    test "counts and cuts lines that end in a carriage return", ctx do
      id = post!(ctx, %{"report" => Enum.join(too_many_lines(), "\r")})
      child = ctx |> open_page() |> open_review(id)

      assert has_element?(child, "#code-review-#{id}-plain")
      refute has_element?(child, "#code-review-#{id}-report pre")
      assert has_element?(child, "#code-review-#{id}-report .text-as-sent > div:nth-child(2)")
      assert words(child, "#code-review-#{id}-report .text-as-sent") == too_many_lines()
    end

    test "stands in for text that cannot be formatted, and no log quotes it", ctx do
      stub(ScenarioMarkdown, :to_html, fn text, _opts -> raise "cannot format #{text}" end)

      review = %{
        "report" => "MARKERreport **bold**",
        "findings" => [finding("note", %{"description" => "MARKERdescription"})]
      }

      id = post!(ctx, review)

      log =
        at_debug(fn ->
          child = ctx |> open_page() |> open_review(id)
          assert has_element?(child, "#code-review-#{id}-plain")
          assert has_element?(child, "#code-review-#{id}-report", "MARKERreport **bold**")
          assert has_element?(child, "#code-review-#{id}-finding-1", "MARKERdescription")
        end)

      assert log =~ "code_reviews"
      refute log =~ "MARKER"
    end
  end

  defp words(view, selector) do
    view
    |> element(selector)
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.text()
    |> String.split()
  end

  defp at_debug(fun) do
    previous = Logger.level()
    Logger.configure(level: :debug)
    on_exit(fn -> Logger.configure(level: previous) end)
    capture_log([level: :debug], fun)
  end

  describe "logs (QA scenario 9)" do
    test "neither process of the page keeps or logs a review's content", ctx do
      assert_not_kept(ctx, fn child, id ->
        assert has_element?(child, "#code-review-#{id}-report strong", "bold")
      end)
    end

    test "nor the content of a review shown as plain text", ctx do
      stub(ScenarioMarkdown, :to_html, fn _text, _opts -> raise "cannot format" end)

      assert_not_kept(ctx, fn child, id ->
        assert has_element?(child, "#code-review-#{id}-plain")
      end)
    end

    defp crash(view) do
      ref = Process.monitor(view.pid)
      catch_exit(render_hook(view, "no-such-event", %{}))
      assert_receive {:DOWN, ^ref, :process, _pid, _reason}
    end

    defp assert_not_kept(ctx, assert_shown) do
      id =
        post!(ctx, %{
          "report" => "MARKERreport **bold**",
          "findings" => [
            finding("blocker", %{
              "title" => "MARKERtitle",
              "description" => "MARKERdescription",
              "path" => "lib/MARKERpath.ex",
              "suggested_fix" => "MARKERfix"
            })
          ]
        })

      Process.flag(:trap_exit, true)

      log =
        at_debug(fn ->
          for target <- [:page, :review] do
            view = open_page(ctx)
            child = open_review(view, id)
            assert_shown.(child, id)
            html = render(child)
            markers = ~w(report title description path fix)
            assert Enum.reject(markers, &(html =~ "MARKER" <> &1)) == []

            refute state(view) =~ "MARKER"
            refute state(child) =~ "MARKER"
            crash(Map.fetch!(%{page: view, review: child}, target))
          end
        end)

      assert log =~ "no-such-event"
      assert log =~ "GenServer"
      refute log =~ "MARKER"
    end
  end
end
