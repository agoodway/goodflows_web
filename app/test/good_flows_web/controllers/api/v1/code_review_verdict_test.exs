defmodule GoodFlowsWeb.Api.V1.CodeReviewVerdictTest do
  @moduledoc """
  What a code review does to the verdict under the policy's `code_review`
  section (require-code-reviews). "QA n" names the scenario of its
  qa-scenarios.md that a test drives.
  """
  use GoodFlowsWeb.ConnCase, async: true

  import GoodFlows.AccountsFixtures
  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.CodeReviewFixtures
  import GoodFlows.ReviewFixtures
  import GoodFlows.SpryFixtures
  import OpenApiSpex.TestAssertions

  alias GoodFlows.ChangeRequests
  alias GoodFlows.Repo
  alias GoodFlows.StoredChangeFixtures
  alias GoodFlowsWeb.ApiSpec

  setup :api_setup

  setup ctx do
    project = project_fixture(ctx.account)
    ctx = Map.merge(ctx, %{project: project, slug: project.slug})
    number = open_cr!(ctx)
    ctx = Map.put(ctx, :number, number)
    head!(ctx, [{sha(10), "lib/a.ex"}])
    assert verdict(ctx)["state"] == "mergeable"
    ctx
  end

  defp open_cr!(ctx, attrs \\ %{}) do
    number = create_cr(ctx.sk_conn, ctx.slug, attrs)["number"]
    ctx.sk_conn |> post(cr_path(ctx.slug, number, "/ready")) |> json_response(200)
    number
  end

  # Reports a head whose commits are `commits`, oldest first, `{sha, path}`,
  # with the `git_facts/2` options `opts`, and uploads its claims.
  defp head!(ctx, commits, opts \\ []) do
    {commits, _parent} =
      Enum.map_reduce(commits, sha(0), fn {sha, path}, parent ->
        {%{"sha" => sha, "parents" => [parent], "changed_files" => [file(path)]}, sha}
      end)

    head = List.last(commits)["sha"]
    files = commits |> Enum.flat_map(& &1["changed_files"]) |> Enum.uniq()
    facts = Map.put(git_facts(head, [files: files] ++ opts), "commits", commits)
    ctx.sk_conn |> post_json(cr_path(ctx.slug, ctx.number, "/git-facts"), facts) |> response(201)
    claims!(ctx.sk_conn, ctx.slug, ctx.number, head)
  end

  defp code_review_policy!(ctx, settings, previous \\ 0),
    do: policy!(ctx.sk_conn, ctx.slug, %{"code_review" => settings}, previous)

  defp review!(ctx, outcome, overrides \\ %{}) do
    review = code_review(sha(10), Map.merge(%{"outcome" => outcome}, overrides))
    code_review!(ctx.sk_conn, ctx.slug, ctx.number, review)
    review["review_id"]
  end

  defp verdict(ctx), do: verdict(ctx.sk_conn, ctx.slug, ctx.number)
  defp state(ctx), do: verdict(ctx)["state"]

  defp judged(ctx) do
    verdict = verdict(ctx)

    {verdict["state"], Enum.map(verdict["reasons"], &{&1["rule"], &1["outcome"], &1["subject"]})}
  end

  @missing {"pending", [{"code_review_missing", "pending", []}]}
  @mergeable {"mergeable", []}

  defp failed(id), do: {"blocked", [{"code_review_failed", "blocked", [id]}]}

  defp needs_person(id),
    do: {"needs_review", [{"code_review_needs_person", "needs_review", [id]}]}

  defp item(ctx), do: item!(packet(ctx.sk_conn, ctx.slug, ctx.number), "code_review")

  defp answer!(ctx, head, answer, note \\ nil) do
    body = %{"head" => head, "answer" => answer, "note" => note}
    ctx.sk_conn |> answer(ctx.slug, ctx.number, item(ctx)["id"], body) |> json_response(201)
  end

  defp events_of(ctx, type) do
    for event <- events(ctx.sk_conn, ctx.slug)["data"], event["type"] == type, do: event["data"]
  end

  test "QA 1: under the default policy a failed review only names itself in the inputs", ctx do
    strip = &Map.drop(&1, ["computed_at", "inputs"])
    before = {strip.(verdict(ctx)), packet(ctx.sk_conn, ctx.slug, ctx.number)}
    changes = length(events_of(ctx, "verdict_changed"))
    assert verdict(ctx)["inputs"]["code_review"] == nil
    assert Map.has_key?(verdict(ctx)["inputs"], "code_review")

    id = review!(ctx, "dont_ship", %{"findings" => [finding("blocker")]})

    assert {strip.(verdict(ctx)), packet(ctx.sk_conn, ctx.slug, ctx.number)} == before
    assert verdict(ctx)["inputs"]["code_review"] == id
    assert length(events_of(ctx, "verdict_changed")) == changes
  end

  test "QA 3: a required review holds the verdict until a clean one is posted", ctx do
    code_review_policy!(ctx, %{"required" => true})
    assert judged(ctx) == @missing
    assert verdict(ctx)["policy_version"] == 1

    review!(ctx, "ship", %{"dirty" => true})
    assert judged(ctx) == @missing
    assert verdict(ctx)["inputs"]["code_review"] == nil

    id = review!(ctx, "ship")
    assert judged(ctx) == @mergeable
    assert verdict(ctx)["inputs"]["code_review"] == id

    assert %{"from" => "pending", "to" => "mergeable"} =
             List.last(events_of(ctx, "verdict_changed"))

    head!(ctx, [{sha(10), "lib/a.ex"}, {sha(11), "lib/b.ex"}])
    assert judged(ctx) == @mergeable
  end

  test "QA 3: a review of any commit counts, and a failed one meets the requirement", ctx do
    code_review_policy!(ctx, %{"required" => true})
    assert judged(ctx) == @missing
    review!(ctx, "dont_ship", %{"commit" => sha(999)})
    assert judged(ctx) == @mergeable
  end

  test "QA 4: cover_head asks for a review of the code that merges", ctx do
    code_review_policy!(ctx, %{"required" => true, "cover_head" => true})
    first = review!(ctx, "ship")
    assert judged(ctx) == @mergeable

    head!(ctx, [{sha(10), "lib/a.ex"}, {sha(11), "docs/guide.txt"}])
    assert judged(ctx) == @mergeable

    head!(ctx, [{sha(10), "lib/a.ex"}, {sha(11), "docs/guide.txt"}, {sha(12), "lib/b.ex"}])
    assert judged(ctx) == @missing
    assert [%{"message" => message}] = verdict(ctx)["reasons"]
    assert message =~ first
    assert verdict(ctx)["inputs"]["code_review"] == first

    review!(ctx, "ship", %{"commit" => sha(12)})
    assert judged(ctx) == @mergeable
  end

  test "cover_head goes by the ignored paths of the policy being applied", ctx do
    code_review_policy!(ctx, %{"required" => true, "cover_head" => true})
    review!(ctx, "ship")
    head!(ctx, [{sha(10), "lib/a.ex"}, {sha(11), "notes/a.txt"}])
    assert judged(ctx) == @missing

    settings = %{"code_review" => %{"required" => true, "cover_head" => true}}
    ignoring = Map.put(settings, "evidence", %{"ignore_paths" => ["notes/**"]})
    policy!(ctx.sk_conn, ctx.slug, ignoring, 1)
    assert judged(ctx) == @mergeable

    policy!(ctx.sk_conn, ctx.slug, settings, 2)
    assert judged(ctx) == @missing
  end

  test "QA 5: a failed review blocks until a newer one passes", ctx do
    code_review_policy!(ctx, %{"failed_outcome" => "blocked"})
    assert judged(ctx) == @mergeable

    fix_first = review!(ctx, "fix_first")
    assert judged(ctx) == failed(fix_first)

    head!(ctx, [{sha(10), "lib/a.ex"}, {sha(11), "lib/b.ex"}])
    assert judged(ctx) == failed(fix_first)

    review!(ctx, "ship")
    assert judged(ctx) == @mergeable

    dont_ship = review!(ctx, "dont_ship")
    assert judged(ctx) == failed(dont_ship)
    assert items(packet(ctx.sk_conn, ctx.slug, ctx.number), "code_review") == []

    code_review_policy!(ctx, %{"failed_outcome" => "ignore"}, 1)
    assert judged(ctx) == @mergeable
  end

  test "QA 6: at max_failed a person takes over, and a pass restarts the count", ctx do
    code_review_policy!(ctx, %{"failed_outcome" => "blocked", "max_failed" => 3})
    review!(ctx, "fix_first")
    second = review!(ctx, "dont_ship")

    for outcome <- ["dont_ship", "ship"] do
      review!(ctx, outcome, %{"dirty" => true})
      assert judged(ctx) == failed(second)
    end

    assert items(packet(ctx.sk_conn, ctx.slug, ctx.number), "code_review") == []

    head!(ctx, [{sha(10), "lib/a.ex"}, {sha(11), "lib/b.ex"}])

    third =
      review!(ctx, "fix_first", %{
        "commit" => sha(11),
        "reviewer" => %{"name" => "gs-review", "model" => "opus"},
        "findings" => [finding("blocker"), finding("note"), finding("note")]
      })

    assert judged(ctx) == needs_person(third)

    packet = packet(ctx.sk_conn, ctx.slug, ctx.number)
    assert_schema(%{"data" => packet}, "ReviewPacketResponse", ApiSpec.spec())
    item = item!(packet, "code_review")
    assert item["subject"] == [third]
    assert item["answers"] == ["approve", "request_change"]
    assert item["message"] =~ "3 code reviews"

    assert item["data"] == %{
             "review_id" => third,
             "commit" => sha(11),
             "dirty" => false,
             "outcome" => "fix_first",
             "reviewer" => %{"name" => "gs-review", "model" => "opus"},
             "finding_counts" => %{"blocker" => 1, "should_fix" => 0, "note" => 2},
             "failed_reviews" => 3
           }

    packet = Jason.encode!(packet)
    for text <- ["What goes wrong.", "A blocker", "Nothing to fix."], do: refute(packet =~ text)

    answer!(ctx, sha(11), "request_change", "Fix it")
    assert state(ctx) == "blocked"

    head!(ctx, [{sha(10), "lib/a.ex"}, {sha(12), "lib/c.ex"}])
    fourth = review!(ctx, "fix_first")
    assert judged(ctx) == needs_person(fourth)
    item = item(ctx)
    assert {item["subject"], item["answer"]} == {[fourth], nil}
    assert item["data"]["failed_reviews"] == 4

    answer!(ctx, sha(12), "approve")
    assert state(ctx) == "mergeable"

    review!(ctx, "ship")
    assert judged(ctx) == @mergeable
    fifth = review!(ctx, "fix_first")
    assert judged(ctx) == failed(fifth)
  end

  test "QA 7: needs_review sends the first failed review to a person", ctx do
    code_review_policy!(ctx, %{"failed_outcome" => "needs_review"})
    id = review!(ctx, "dont_ship", %{"findings" => [finding("blocker")]})
    assert judged(ctx) == needs_person(id)
    refute Jason.encode!(verdict(ctx)) =~ "What goes wrong."

    answer!(ctx, sha(10), "approve")
    assert state(ctx) == "mergeable"
  end

  describe "QA 8: an approval past a failed review" do
    @needs_review %{"failed_outcome" => "needs_review"}
    @patch String.duplicate("a1", 20)

    defp carry_policy!(ctx, carry, code_review, previous) do
      settings = %{"review" => %{"carry" => carry}, "code_review" => code_review}
      policy!(ctx.sk_conn, ctx.slug, settings, previous)
    end

    # What a changed head, other findings of other reviews and other settings
    # must leave alone, or the approval would not carry.
    defp approval(ctx) do
      item = item(ctx)
      {item["answer"]["answer"], item["answer"]["channel"], item["data"], item["message"]}
    end

    test "covers one review, and with cover_head only the code it was given on", ctx do
      carry_policy!(ctx, "unchanged_items", @needs_review, 0)
      first = review!(ctx, "fix_first")
      answer!(ctx, sha(10), "approve")
      {"approve", "cli", data, message} = approval(ctx)

      head!(ctx, [{sha(10), "lib/a.ex"}, {sha(11), "lib/b.ex"}], patch_id: @patch)
      assert approval(ctx) == {"approve", "carried", data, message}
      assert state(ctx) == "mergeable"
      assert item(ctx)["subject"] == [first]

      second = review!(ctx, "dont_ship", %{"commit" => sha(11)})
      assert judged(ctx) == needs_person(second)
      assert item(ctx)["answer"] == nil

      strict = Map.merge(@needs_review, %{"required" => true, "cover_head" => true})
      carry_policy!(ctx, "unchanged_items", strict, 1)
      answer!(ctx, sha(11), "approve")

      rebased = [{sha(20), "lib/a.ex"}, {sha(21), "lib/b.ex"}]
      head!(ctx, rebased, patch_id: @patch, merge_base: sha(5))
      assert {"approve", "carried", _data, _message} = approval(ctx)
      assert state(ctx) == "mergeable"

      head!(ctx, rebased ++ [{sha(22), "lib/c.ex"}], merge_base: sha(5))
      assert item(ctx)["answer"] == nil
      assert judged(ctx) == needs_person(second)

      carry_policy!(ctx, "unchanged_items", @needs_review, 2)
      assert {"approve", "carried", _data, _message} = approval(ctx)
      assert state(ctx) == "mergeable"
    end

    test "survives a commit of ignored files with cover_head on", ctx do
      strict = Map.put(@needs_review, "cover_head", true)
      code_review_policy!(ctx, strict)
      review!(ctx, "fix_first")
      answer!(ctx, sha(10), "approve")

      head!(ctx, [{sha(10), "lib/a.ex"}, {sha(11), "docs/guide.txt"}])
      assert {"approve", "carried", _data, _message} = approval(ctx)
      assert state(ctx) == "mergeable"
    end

    test "carries whichever settings sent the review to a person", ctx do
      blocked = %{"failed_outcome" => "blocked", "max_failed" => 1}
      carry_policy!(ctx, "unchanged_items", blocked, 0)
      review!(ctx, "fix_first", %{"commit" => sha(10)})
      answer!(ctx, sha(10), "approve")
      {"approve", "cli", data, message} = approval(ctx)

      changed = Map.put(@needs_review, "max_failed", 7)
      carry_policy!(ctx, "unchanged_items", changed, 1)
      review!(ctx, "dont_ship", %{"dirty" => true})
      head!(ctx, [{sha(10), "lib/a.ex"}, {sha(11), "lib/b.ex"}])
      assert approval(ctx) == {"approve", "carried", data, message}
    end
  end

  test "QA 9: the orchestrator needs answer_reviews any to approve past a failed review", ctx do
    bot = account_user_fixture(ctx.account, user_fixture(), :member)
    {_key, token} = api_key_fixture(bot, %{type: :private})

    settings = fn limit ->
      %{
        "code_review" => %{"failed_outcome" => "needs_review"},
        "orchestrator" => %{"user_id" => bot.user_id, "answer_reviews" => limit}
      }
    end

    policy!(ctx.sk_conn, ctx.slug, settings.("ordinary"))
    review!(ctx, "fix_first")
    approve = %{"head" => sha(10), "answer" => "approve"}
    give = fn -> answer(api_conn(token), ctx.slug, ctx.number, item(ctx)["id"], approve) end

    assert json_response(give.(), 403)["errors"]["error"] == "orchestrator_forbidden"
    assert item(ctx)["answer"] == nil

    policy!(ctx.sk_conn, ctx.slug, settings.("any"), 1)
    assert json_response(give.(), 201)
    assert state(ctx) == "mergeable"
  end

  test "QA 10: a stored change is an agent's until the reviews go to a person", ctx do
    approve_change!(ctx.sk_conn, ctx.slug, "gated")
    ctx = %{ctx | number: open_cr!(ctx, %{"change_id" => "gated"})}
    head!(ctx, [{sha(20), "lib/a.ex"}])

    change_state = fn ->
      path = "/api/v1/projects/#{ctx.slug}/changes/gated"
      (ctx.sk_conn |> get(path) |> json_response(200))["data"]["state"]
    end

    assert change_state.() == "in_review"

    settings = %{"required" => true, "failed_outcome" => "blocked", "max_failed" => 2}
    code_review_policy!(ctx, settings)
    assert change_state.() == "in_progress"

    review!(ctx, "fix_first")
    assert state(ctx) == "blocked"
    assert change_state.() == "in_progress"

    review!(ctx, "fix_first")
    assert change_state.() == "in_review"
  end

  test "QA 11: a change request full of reviews that do not count goes to a person", ctx do
    code_review_policy!(ctx, %{"required" => true})
    for _n <- 1..99, do: review!(ctx, "ship", %{"dirty" => true})
    assert judged(ctx) == @missing

    last = review!(ctx, "ship", %{"dirty" => true})
    assert judged(ctx) == needs_person(last)
    assert [%{"message" => message}] = verdict(ctx)["reasons"]
    assert message =~ "100 code reviews"

    assert %{"review_id" => ^last, "dirty" => true, "outcome" => "ship", "failed_reviews" => 0} =
             item(ctx)["data"]

    answer!(ctx, sha(10), "approve")
    assert state(ctx) == "mergeable"
  end

  test "QA 12: a chore that changes only Markdown needs a review too", ctx do
    code_review_policy!(ctx, %{"required" => true})
    change!(ctx, "tidy", "type: chore\n")
    ctx = %{ctx | number: open_cr!(ctx, %{"change_id" => "tidy"})}
    head!(ctx, [{sha(20), "README.md"}])
    assert judged(ctx) == @missing

    review!(ctx, "ship")
    assert judged(ctx) == @mergeable
  end

  # Stores and approves a chore `id`, which has no QA scenarios.
  defp change!(ctx, id, front_matter) do
    path = "/api/v1/projects/#{ctx.slug}/changes"
    ctx.sk_conn |> post_json(path, %{"id" => id, "title" => id}) |> json_response(201)

    version = %{
      "files" => %{"change.md" => StoredChangeFixtures.change_md(id, front_matter)},
      "source" => %{"commit" => nil, "branch" => nil, "dirty" => false},
      "base_version" => 0
    }

    ctx.sk_conn |> post_json("#{path}/#{id}/versions", version) |> json_response(201)
    approval = %{"to" => "ready_for_agent", "version" => 1}
    ctx.member_sk_conn |> post_json("#{path}/#{id}/state", approval) |> json_response(200)
  end

  test "a review sent again recomputes nothing and records nothing", ctx do
    code_review_policy!(ctx, %{"failed_outcome" => "blocked"})
    review = code_review(sha(10), %{"outcome" => "fix_first"})
    code_review!(ctx.sk_conn, ctx.slug, ctx.number, review)
    before = {verdict(ctx), events(ctx.sk_conn, ctx.slug)["data"]}

    code_review!(ctx.sk_conn, ctx.slug, ctx.number, review, 200)
    assert {verdict(ctx), events(ctx.sk_conn, ctx.slug)["data"]} == before
  end

  test "a review posted before the Git facts is judged once they arrive", ctx do
    code_review_policy!(ctx, %{"failed_outcome" => "blocked"})
    ctx = %{ctx | number: open_cr!(ctx)}
    id = review!(ctx, "fix_first")
    assert {"pending", [{"git_facts_missing", "pending", []}]} = judged(ctx)
    assert verdict(ctx)["inputs"]["code_review"] == id

    head!(ctx, [{sha(20), "lib/a.ex"}])
    assert judged(ctx) == failed(id)
  end

  test "a verdict stored without the deciding review is served without the key", ctx do
    cr = Repo.get_by!(ChangeRequests.ChangeRequest, project_id: ctx.project.id)
    stored = ChangeRequests.verdict(cr)
    inputs = Map.delete(stored.inputs, "code_review")
    stored |> Ecto.Changeset.change(inputs: inputs) |> Repo.update!()

    refute Map.has_key?(verdict(ctx)["inputs"], "code_review")
  end

  def query_sent(_event, _measurements, %{query: query}, {test, id}) do
    if self() == test and query =~ ~s("code_reviews"), do: send(test, {id, query})
  end

  test "a policy write reads the reviews of every change request in one query, no content",
       ctx do
    others = for _n <- 1..2, do: %{ctx | number: open_cr!(ctx)}
    for ctx <- [ctx | others], do: review!(ctx, "fix_first")

    id = {__MODULE__, make_ref()}
    :telemetry.attach(id, [:good_flows, :repo, :query], &__MODULE__.query_sent/4, {self(), id})
    on_exit(fn -> :telemetry.detach(id) end)
    code_review_policy!(ctx, %{"failed_outcome" => "blocked"})

    assert_received {^id, query}
    refute_received {^id, _another}
    refute query =~ "findings"
    refute query =~ "report"
    assert state(ctx) == "blocked"
  end
end
