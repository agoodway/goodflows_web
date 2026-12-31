defmodule GoodFlowsWeb.Api.V1.CodeReviewEventsTest do
  @moduledoc """
  The project-events side of code reviews: one `code_review_posted` event
  per stored review, without any review content, and its webhook delivery.
  """
  # Not async: the webhook dispatcher and its delivery tasks use the
  # shared sandbox connection, and one test alters project_events.
  use GoodFlowsWeb.ConnCase, async: false

  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.CodeReviewFixtures
  import GoodFlows.SpryFixtures
  import OpenApiSpex.TestAssertions

  alias GoodFlows.Repo
  alias GoodFlows.WebhookReceiver
  alias GoodFlows.Webhooks.Dispatcher
  alias GoodFlowsWeb.ApiSpec

  @type_name "code_review_posted"

  setup :api_setup

  setup ctx do
    slug = project_fixture(ctx.account).slug
    # The posting change request is not the project's first.
    create_cr(ctx.sk_conn, slug)
    %{slug: slug, number: create_cr(ctx.sk_conn, slug)["number"]}
  end

  defp marked(overrides \\ %{}) do
    code_review(
      sha(1),
      Map.merge(
        %{
          "dirty" => true,
          "outcome" => "fix_first",
          "reviewer" => %{"name" => "MARKER-name", "model" => "MARKER-model"},
          "report" => "MARKER report",
          "findings" => [
            finding("should_fix", %{
              "title" => "MARKER title",
              "description" => "MARKER description",
              "path" => "lib/MARKER.ex",
              "suggested_fix" => "MARKER fix"
            }),
            finding("should_fix"),
            finding("note")
          ]
        },
        overrides
      )
    )
  end

  defp post_review(ctx, review, status),
    do:
      ctx.sk_conn
      |> post_json(code_reviews_path(ctx.slug, ctx.number), review)
      |> json_response(status)

  # The project's events of the type, checked against the OpenAPI document.
  defp feed!(conn, ctx) do
    body = conn |> get("/api/v1/projects/#{ctx.slug}/events") |> json_response(200)
    assert_schema(body, "ProjectEventListResponse", ApiSpec.spec())
    Enum.filter(body["data"], &(&1["type"] == @type_name))
  end

  test "a stored review is one event with no content; a retry and refusals add none", ctx do
    review = marked()
    posted = post_review(ctx, review, 201)["data"]
    post_review(ctx, review, 200)
    post_review(ctx, %{review | "outcome" => "ship"}, 409)
    post_review(ctx, marked(%{"outcome" => "approved"}), 422)

    assert [event] = feed!(ctx.sk_conn, ctx)
    assert event["number"] == ctx.number

    assert event["actor"] == %{
             "user_id" => posted["posted_by"]["user_id"],
             "key_id" => ctx.sk_key.id,
             "channel" => "cli"
           }

    assert event["data"] == %{
             "review_id" => review["review_id"],
             "commit" => sha(1),
             "dirty" => true,
             "outcome" => "fix_first",
             "finding_counts" => %{"blocker" => 0, "should_fix" => 2, "note" => 1}
           }

    # A public key gets the same event without the actor.
    assert feed!(ctx.pk_conn, ctx) == [%{event | "actor" => nil}]

    ctx.sk_conn |> post(cr_path(ctx.slug, ctx.number, "/close")) |> json_response(200)
    post_review(ctx, marked(), 409)
    post_review(ctx, review, 200)
    assert feed!(ctx.sk_conn, ctx) == [event]
  end

  test "a review whose event cannot be stored is not stored either", ctx do
    Repo.query!(
      "ALTER TABLE project_events ADD CONSTRAINT no_reviews " <>
        "CHECK (type <> '#{@type_name}') NOT VALID"
    )

    assert_raise Ecto.ConstraintError, fn -> post_review(ctx, marked(), 201) end
    assert code_reviews(ctx.sk_conn, ctx.slug, ctx.number) == []
  end

  test "a webhook for the type gets one delivery, as the feed shows the event", ctx do
    start_supervised!({Dispatcher, interval_ms: 20, name: nil})
    receiver = WebhookReceiver.start!()

    ctx.sk_conn
    |> post_json("/api/v1/projects/#{ctx.slug}/webhooks", %{
      "url" => receiver.url,
      "types" => [@type_name]
    })
    |> json_response(201)

    review = marked()
    post_review(ctx, review, 201)
    post_review(ctx, review, 200)
    post_review(ctx, %{review | "outcome" => "ship"}, 409)

    assert [event] = feed!(ctx.sk_conn, ctx)
    ref = receiver.ref
    assert_receive {:webhook_request, ^ref, request}, 3_000
    assert Jason.decode!(request.body)["event"] == event
    refute request.body =~ "MARKER"
    refute_receive {:webhook_request, _ref, _request}, 200
  end

  test "the OpenAPI document lists the type with its payload fields", ctx do
    doc = ctx.conn |> get(~p"/api/v1/openapi") |> json_response(200)
    event = doc["components"]["schemas"]["ProjectEvent"]
    assert @type_name in event["properties"]["type"]["enum"]

    assert event["description"] =~
             ~r/`code_review_posted`: `review_id`, `commit`, `dirty`, `outcome`,\s+`finding_counts`/
  end
end
