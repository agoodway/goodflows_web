defmodule GoodFlowsWeb.Api.V1.OrchestratorReviewAnswersTest do
  @moduledoc """
  What `orchestrator.answer_reviews` lets the project's orchestrator answer
  (change-request-review "Who may answer"), on every path that records a
  review answer. The `merge_conflict_resolved` item is in
  `MergeResolutionTest`, and the MCP tool in `GoodFlows.MCPToolsTest`.
  """
  use GoodFlowsWeb.ConnCase, async: true

  import Ecto.Query
  import GoodFlows.AccountsFixtures
  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.GradingFixtures
  import GoodFlows.ReviewFixtures
  import GoodFlows.SpryFixtures

  alias GoodFlows.Accounts
  alias GoodFlows.ChangeRequests.ChangeRequest
  alias GoodFlows.Repo
  alias GoodFlows.Review
  alias GoodFlows.Review.{Answer, Task}
  alias GoodFlows.ScenarioSets.Decision

  @patch String.duplicate("a1", 20)

  @question %{
    "id" => "q1",
    "text" => "Keep?",
    "options" => ["keep", "drop"],
    "recommendation" => "keep"
  }

  setup :api_setup

  # `sk_conn` is an owner's key, which writes policies; `bot` is the plain
  # member the policy names.
  setup ctx do
    bot = account_user_fixture(ctx.account, user_fixture(), :member)
    {_key, token} = api_key_fixture(bot, %{type: :private})
    %{bot: bot, bot_conn: api_conn(token), slug: project_fixture(ctx.account).slug}
  end

  defp orchestrate!(ctx, limits \\ %{}, previous \\ 0) do
    policy!(
      ctx.sk_conn,
      ctx.slug,
      %{
        "orchestrator" => Map.put(limits, "user_id", ctx.bot.user_id),
        "paths" => [%{"glob" => "priv/**", "outcome" => "needs_review"}],
        "size" => %{"max_changed_files" => 1}
      },
      previous
    )
  end

  # Change request 1 at `head` with a `size`, a `sensitive_path`, a
  # `question` and a `one_way_door` item.
  defp four_items!(ctx, head \\ sha(1)) do
    facts!(ctx.sk_conn, ctx.slug, 1, head,
      files: [file("lib/a.ex"), file("priv/b.sql")],
      patch_id: @patch
    )

    claims!(ctx.sk_conn, ctx.slug, 1, head, %{
      "cr" => 1,
      "door" => "one_way",
      "questions" => [@question]
    })

    packet = packet(ctx.sk_conn, ctx.slug, 1)
    for kind <- ~w(size sensitive_path question one_way_door), do: item!(packet, kind)
  end

  defp give(conn, ctx, item, body \\ %{}) do
    body = Map.merge(%{"head" => sha(1), "answer" => "approve"}, body)
    answer(conn, ctx.slug, 1, item["id"], body)
  end

  defp reapply(conn, ctx, head, items) do
    body = %{"head" => head, "item_ids" => Enum.map(items, & &1["id"])}
    post_json(conn, cr_path(ctx.slug, 1, "/review/reapply"), body)
  end

  defp assert_limited(conn, value) do
    assert %{"error" => "orchestrator_forbidden", "detail" => detail} =
             json_response(conn, 403)["errors"]

    assert detail =~ "orchestrator.answer_reviews is #{value}"
  end

  defp stored(head \\ sha(1)),
    do: Repo.all(from a in Answer, where: a.head == ^head, select: a.kind) |> Enum.sort()

  describe "the answer route" do
    setup ctx do
      _ = create_cr(ctx.sk_conn, ctx.slug)
      :ok
    end

    test "by default the orchestrator answers ordinary items only, and any lifts it", ctx do
      orchestrate!(ctx)
      [size, path, question, door] = four_items!(ctx)

      assert ctx.bot_conn |> give(ctx, size) |> json_response(201)
      before = events(ctx.sk_conn, ctx.slug)["data"]

      choose = %{"answer" => "choose", "option" => "keep"}
      change = %{"answer" => "request_change", "note" => "redo"}

      for {item, body} <- [{path, %{}}, {question, choose}, {door, %{}}, {path, change}] do
        ctx.bot_conn |> give(ctx, item, body) |> assert_limited("ordinary")
      end

      assert stored() == ["size"]
      assert Repo.aggregate(Task, :count) == 0
      assert events(ctx.sk_conn, ctx.slug)["data"] == before

      # The limit binds no other member.
      assert ctx.member_sk_conn |> give(ctx, door) |> json_response(201)

      orchestrate!(ctx, %{"answer_reviews" => "any"}, 1)
      assert ctx.bot_conn |> give(ctx, path) |> json_response(201)
      assert ctx.bot_conn |> give(ctx, question, choose) |> json_response(201)
      assert verdict(ctx.sk_conn, ctx.slug, 1)["state"] == "mergeable"
    end

    test "none refuses an ordinary item, after the item and the answer are checked", ctx do
      orchestrate!(ctx, %{"answer_reviews" => "none"})
      [size | _] = four_items!(ctx)

      ctx.bot_conn |> give(ctx, size) |> assert_limited("none")

      assert ctx.bot_conn |> give(ctx, %{"id" => "size:none"}) |> json_response(404)

      assert %{"errors" => %{"answer" => _}} =
               ctx.bot_conn
               |> give(ctx, size, %{"answer" => "reject", "note" => "x"})
               |> json_response(422)

      assert stored() == []
    end

    test "an orchestrator that became an admin answers nothing", ctx do
      orchestrate!(ctx, %{"answer_reviews" => "any"})
      [size | _] = four_items!(ctx)
      {:ok, _promoted} = Accounts.update_account_user_role(ctx.bot, :admin)

      assert %{"error" => "orchestrator_forbidden", "detail" => detail} =
               (ctx.bot_conn |> give(ctx, size) |> json_response(403))["errors"]

      assert detail =~ "owner or admin"
      assert stored() == []
    end
  end

  describe "a scenario_set_approval item" do
    defp set_item!(ctx, conn) do
      _ = create_cr(conn, ctx.slug, %{"change_id" => "add-export"})

      ctx.sk_conn
      |> post_json(cr_path(ctx.slug, 1, "/scenario-sets"), set_body(intent_fm("add-export")))
      |> json_response(201)

      item!(packet(ctx.sk_conn, ctx.slug, 1), "scenario_set_approval")
    end

    defp set_policy!(ctx, answer_reviews, approver, previous \\ 0) do
      settings = %{
        "orchestrator" => %{"user_id" => ctx.bot.user_id, "answer_reviews" => answer_reviews},
        "scenarios" => %{"require_approved_intent" => true, "approver" => approver}
      }

      policy!(ctx.sk_conn, ctx.slug, settings, previous)
    end

    test "is ordinary, and none refuses it without a decision", ctx do
      set_policy!(ctx, "none", "any")
      item = set_item!(ctx, ctx.sk_conn)

      ctx.bot_conn |> give(ctx, item, %{"head" => nil}) |> assert_limited("none")
      assert Repo.aggregate(Decision, :count) == 0
      assert Repo.aggregate(Answer, :count) == 0

      set_policy!(ctx, "ordinary", "any", 1)
      assert ctx.bot_conn |> give(ctx, item, %{"head" => nil}) |> json_response(201)
      assert Repo.aggregate(Decision, :count) == 1
    end

    test "scenarios.approver refuses first when both refuse", ctx do
      set_policy!(ctx, "none", "any")
      item = set_item!(ctx, ctx.bot_conn)
      set_policy!(ctx, "none", "other_member", 1)

      errors = (ctx.bot_conn |> give(ctx, item, %{"head" => nil}) |> json_response(403))["errors"]
      refute Map.has_key?(errors, "error")
      assert Repo.aggregate(Answer, :count) == 0
    end
  end

  describe "the reapply route" do
    # Every item answered by another member at H1, then H2 with another diff.
    setup ctx do
      _ = create_cr(ctx.sk_conn, ctx.slug)
      orchestrate!(ctx)
      [size, path, question, door] = four_items!(ctx)
      choose = %{"answer" => "choose", "option" => "keep"}

      for {item, body} <- [{size, %{}}, {path, %{}}, {question, choose}],
          do: assert(ctx.member_sk_conn |> give(ctx, item, body) |> json_response(201))

      facts!(ctx.sk_conn, ctx.slug, 1, sha(2), files: [file("lib/a.ex"), file("priv/b.sql")])

      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), %{
        "cr" => 1,
        "door" => "one_way",
        "questions" => [@question]
      })

      %{size: size, path: path, question: question, door: door}
    end

    test "refuses all of them when the limit refuses one", ctx do
      for refused <- [ctx.path, ctx.question] do
        ctx.bot_conn |> reapply(ctx, sha(2), [ctx.size, refused]) |> assert_limited("ordinary")
      end

      assert stored(sha(2)) == []

      # An id that cannot be re-applied is still the 422 everyone gets.
      assert %{"errors" => %{"item_ids[1]" => _}} =
               ctx.bot_conn |> reapply(ctx, sha(2), [ctx.path, ctx.door]) |> json_response(422)

      assert ctx.bot_conn |> reapply(ctx, sha(2), [ctx.size]) |> json_response(201)
      assert stored(sha(2)) == ["size"]
    end

    test "any allows risky items and none refuses ordinary ones", ctx do
      orchestrate!(ctx, %{"answer_reviews" => "none"}, 1)
      ctx.bot_conn |> reapply(ctx, sha(2), [ctx.size]) |> assert_limited("none")
      assert stored(sha(2)) == []

      orchestrate!(ctx, %{"answer_reviews" => "any"}, 2)

      assert ctx.bot_conn
             |> reapply(ctx, sha(2), [ctx.size, ctx.path, ctx.question])
             |> json_response(201)
    end
  end

  test "answers the orchestrator gave still carry after its limit is tightened", ctx do
    _ = create_cr(ctx.sk_conn, ctx.slug)
    orchestrate!(ctx, %{"answer_reviews" => "any"})
    [size, path | _] = four_items!(ctx)
    for item <- [size, path], do: assert(ctx.bot_conn |> give(ctx, item) |> json_response(201))

    orchestrate!(ctx, %{"answer_reviews" => "none"}, 1)
    [size, path | _] = four_items!(ctx, sha(2))

    for item <- [size, path] do
      assert %{"answer" => "approve", "channel" => "carried", "answered_by" => by} =
               item["answer"]

      assert by["user_id"] == ctx.bot.user_id
    end
  end

  describe "dashboard answers" do
    setup ctx do
      _ = create_cr(ctx.sk_conn, ctx.slug)
      %{change_request: Repo.one!(ChangeRequest), actor: Review.dashboard_actor(ctx.bot)}
    end

    test "one answer is limited", ctx do
      orchestrate!(ctx)
      [size, path | _] = four_items!(ctx)
      change_request = Repo.reload!(ctx.change_request)
      body = %{"head" => sha(1), "answer" => "approve"}

      assert Review.answer(change_request, ctx.actor, path["id"], body) ==
               {:error, {:orchestrator_forbidden, {:answer_reviews, "ordinary"}}}

      assert {:ok, _} = Review.answer(change_request, ctx.actor, size["id"], body)
    end

    test "approving several items at once is limited", ctx do
      settings = fn limit ->
        %{
          "orchestrator" => %{"user_id" => ctx.bot.user_id, "answer_reviews" => limit},
          "coverage" => %{"unmapped_areas" => "needs_review"}
        }
      end

      policy!(ctx.sk_conn, ctx.slug, settings.("none"))

      ctx.sk_conn
      |> post_json("/api/v1/projects/#{ctx.slug}/feature-index", %{
        "features" => [feature("docs", ["docs/**"])]
      })
      |> json_response(201)

      facts!(ctx.sk_conn, ctx.slug, 1, sha(1), files: [file("lib/a.ex")])
      claims!(ctx.sk_conn, ctx.slug, 1, sha(1), %{"cr" => 1})
      item = item!(packet(ctx.sk_conn, ctx.slug, 1), "unmapped_area")
      change_request = Repo.reload!(ctx.change_request)
      approve = fn -> Review.approve_all(change_request, ctx.actor, sha(1), [item["id"]], nil) end

      assert approve.() == {:error, {:orchestrator_forbidden, {:answer_reviews, "none"}}}
      assert stored() == []

      policy!(ctx.sk_conn, ctx.slug, settings.("ordinary"), 1)
      assert {:ok, [_answer]} = approve.()
    end
  end
end
