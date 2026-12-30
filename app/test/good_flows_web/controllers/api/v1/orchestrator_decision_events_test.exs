defmodule GoodFlowsWeb.Api.V1.OrchestratorDecisionEventsTest do
  @moduledoc """
  The project-events side of the orchestrator's decisions:
  `question_asked`, `question_answered` and `merge_approved`, once per
  stored record, without any text, and their webhook delivery.
  """
  # Not async: the webhook dispatcher and its delivery tasks use the
  # shared sandbox connection, and one test alters project_events.
  use GoodFlowsWeb.ConnCase, async: false

  import GoodFlows.AccountsFixtures
  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.ReviewFixtures
  import GoodFlows.SpryFixtures
  import OpenApiSpex.TestAssertions

  alias GoodFlows.ChangeRequests.ChangeRequest
  alias GoodFlows.OrchestratorDecisions
  alias GoodFlows.Repo
  alias GoodFlows.Review
  alias GoodFlows.StoredChangeFixtures
  alias GoodFlows.WebhookReceiver
  alias GoodFlows.Webhooks.Dispatcher
  alias GoodFlowsWeb.ApiSpec

  @types ~w(question_asked question_answered merge_approved)
  @question %{
    "question" => "SECRET question?",
    "recommendation" => "SECRET recommendation",
    "risk" => "ordinary"
  }
  @answer %{"answer" => "SECRET answer", "note" => "SECRET note"}
  @approval %{"note" => "SECRET approval"}

  setup :api_setup

  # `sk_conn` is an owner's key; the orchestrator (`bot`) and the builder
  # are plain members. The change request links a two-way change.
  setup ctx do
    bot = member(ctx.account)
    builder = member(ctx.account)
    project = project_fixture(ctx.account)
    ctx = Map.merge(ctx, %{project: project, slug: project.slug, bot: bot, builder: builder})
    orchestrate!(ctx, %{}, 0)

    StoredChangeFixtures.store_change!(project, ctx.sk_key, "add-x",
      files: %{"change.md" => StoredChangeFixtures.change_md("add-x", "door: two_way\n")},
      state: "ready_for_agent",
      approved: true
    )

    number = create_cr(builder.conn, project.slug, %{"change_id" => "add-x"})["number"]
    Map.put(ctx, :number, number)
  end

  defp member(account) do
    account_user = account_user_fixture(account, user_fixture(), :member)
    {key, token} = api_key_fixture(account_user, %{type: :private})
    %{account_user: account_user, key: key, conn: api_conn(token)}
  end

  defp orchestrate!(ctx, limits, previous) do
    section = Map.put(limits, "user_id", ctx.bot.account_user.user_id)
    policy!(ctx.sk_conn, ctx.slug, %{"orchestrator" => section}, previous)
  end

  defp actor(member) do
    %{"user_id" => member.account_user.user_id, "key_id" => member.key.id, "channel" => "cli"}
  end

  defp write(member, ctx, path, body, status, number \\ nil) do
    member.conn
    |> post_json(cr_path(ctx.slug, number || ctx.number, path), body)
    |> json_response(status)
  end

  defp ask!(ctx, body, status \\ 201),
    do: write(ctx.builder, ctx, "/questions", body, status)["data"]["id"]

  # The project's events of the three types, checked against the OpenAPI
  # document.
  defp feed!(conn, ctx) do
    body =
      conn |> get("/api/v1/projects/#{ctx.slug}/events", %{"limit" => 200}) |> json_response(200)

    assert_schema(body, "ProjectEventListResponse", ApiSpec.spec())
    Enum.filter(body["data"], &(&1["type"] in @types))
  end

  test "each stored record is one event with ids and labels, repeats none", ctx do
    id = ask!(ctx, @question)
    write(ctx.bot, ctx, "/questions/#{id}/answer", @answer, 201)
    write(ctx.bot, ctx, "/merge-approval", @approval, 201)

    assert ask!(ctx, @question, 200) == id
    write(ctx.bot, ctx, "/questions/#{id}/answer", @answer, 200)
    write(ctx.bot, ctx, "/merge-approval", @approval, 200)

    events = feed!(ctx.sk_conn, ctx)

    assert Enum.map(events, &{&1["type"], &1["number"], &1["actor"], &1["data"]}) == [
             {"question_asked", ctx.number, actor(ctx.builder),
              %{"question_id" => id, "risk" => "ordinary"}},
             {"question_answered", ctx.number, actor(ctx.bot),
              %{"question_id" => id, "by_orchestrator" => true}},
             {"merge_approved", ctx.number, actor(ctx.bot), %{"change_id" => "add-x"}}
           ]

    refute inspect(events) =~ "SECRET"

    # A public key gets the same events without the actor.
    assert feed!(ctx.pk_conn, ctx) == Enum.map(events, &%{&1 | "actor" => nil})
  end

  test "an unlabeled question, a person's answer and an unlinked change request", ctx do
    id = ask!(ctx, %{"question" => "Which?"})
    write(ctx.builder, ctx, "/questions/#{id}/answer", %{"answer" => "x"}, 201)

    orchestrate!(ctx, %{"merge" => "any"}, 1)
    unlinked = create_cr(ctx.builder.conn, ctx.slug)["number"]
    write(ctx.bot, ctx, "/merge-approval", %{}, 201, unlinked)

    assert [asked, answered, approved] = feed!(ctx.sk_conn, ctx)
    assert asked["data"] == %{"question_id" => id, "risk" => "risky"}
    assert answered["data"] == %{"question_id" => id, "by_orchestrator" => false}
    assert {approved["number"], approved["data"]} == {unlinked, %{"change_id" => nil}}
  end

  test "a refused request records nothing", ctx do
    risky = ask!(ctx, %{"question" => "Drop it?"})
    ordinary = ask!(ctx, @question)
    write(ctx.bot, ctx, "/questions/#{ordinary}/answer", @answer, 201)
    before = feed!(ctx.sk_conn, ctx)
    assert length(before) == 3

    write(ctx.builder, ctx, "/questions", %{"question" => " "}, 422)
    write(ctx.bot, ctx, "/questions/#{risky}/answer", @answer, 403)
    write(ctx.builder, ctx, "/questions/#{ordinary}/answer", @answer, 409)
    write(ctx.builder, ctx, "/merge-approval", %{}, 403)
    orchestrate!(ctx, %{"merge" => "none"}, 1)
    write(ctx.bot, ctx, "/merge-approval", %{}, 403)
    ctx.builder.conn |> post(cr_path(ctx.slug, ctx.number, "/close")) |> json_response(200)
    write(ctx.builder, ctx, "/questions", %{"question" => "Late?"}, 409)

    assert feed!(ctx.sk_conn, ctx) == before
  end

  test "a record whose event cannot be stored is not stored either", ctx do
    id = ask!(ctx, @question)
    change_request = Repo.get_by!(ChangeRequest, project_id: ctx.project.id, number: ctx.number)
    bot = Review.cli_actor(ctx.bot.account_user, ctx.bot.key)

    Repo.query!(
      "ALTER TABLE project_events ADD CONSTRAINT no_decisions " <>
        "CHECK (type NOT IN ('question_asked', 'question_answered', 'merge_approved')) NOT VALID"
    )

    for write <- [
          fn -> OrchestratorDecisions.ask(change_request, bot, %{"question" => "New?"}) end,
          fn -> OrchestratorDecisions.answer(change_request, bot, id, @answer) end,
          fn -> OrchestratorDecisions.approve_merge(change_request, bot, %{}) end
        ],
        do: assert_raise(Ecto.ConstraintError, write)

    assert [%{id: ^id, answered_at: nil}] = OrchestratorDecisions.questions(change_request)
    assert OrchestratorDecisions.merge_approval(change_request) == nil
  end

  test "a webhook for each type gets one delivery of its event as the feed shows it", ctx do
    on_exit(fn -> Application.put_env(:good_flows, :webhooks_allow_loopback, true) end)
    start_supervised!({Dispatcher, interval_ms: 20, name: nil})

    receivers =
      for type <- @types, into: %{} do
        receiver = WebhookReceiver.start!()

        hook =
          ctx.sk_conn
          |> post_json("/api/v1/projects/#{ctx.slug}/webhooks", %{
            "url" => receiver.url,
            "types" => [type]
          })
          |> json_response(201)

        assert hook["data"]["types"] == [type]
        {type, receiver.ref}
      end

    id = ask!(ctx, @question)
    ask!(ctx, @question, 200)
    write(ctx.bot, ctx, "/questions/#{id}/answer", @answer, 201)
    write(ctx.bot, ctx, "/merge-approval", @approval, 201)

    events = feed!(ctx.sk_conn, ctx)
    assert Enum.map(events, & &1["type"]) == @types

    for event <- events do
      ref = receivers[event["type"]]
      assert_receive {:webhook_request, ^ref, request}, 3_000
      assert Jason.decode!(request.body)["event"] == event
      refute request.body =~ "SECRET"
    end

    refute_receive {:webhook_request, _ref, _request}, 200
  end

  test "the OpenAPI document describes the types and their data", ctx do
    doc = ctx.conn |> get(~p"/api/v1/openapi") |> json_response(200)
    event = doc["components"]["schemas"]["ProjectEvent"]
    assert @types -- event["properties"]["type"]["enum"] == []

    for line <- [
          "`question_asked`: `question_id`, `risk`",
          "`question_answered`: `question_id`, `by_orchestrator`",
          "`merge_approved`: `change_id`"
        ],
        do: assert(event["description"] =~ line)
  end
end
