defmodule GoodFlowsWeb.CodeReviewHygieneTest do
  @moduledoc """
  Review content stays out of the server's logs at every level, crash
  reports included, out of Sentry's request context and out of errors.
  """
  # Changes the global Logger level.
  use GoodFlowsWeb.ConnCase, async: false

  import ExUnit.CaptureLog
  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.CodeReviewFixtures
  import GoodFlows.SpryFixtures

  alias GoodFlows.CodeReviews.{CodeReview, StorageError}
  alias GoodFlows.Repo

  setup :api_setup

  setup ctx do
    slug = project_fixture(ctx.account).slug
    %{slug: slug, number: create_cr(ctx.sk_conn, slug)["number"]}
  end

  defp marked do
    code_review(sha(1), %{
      "reviewer" => %{"name" => "MARKERname", "model" => "MARKERmodel"},
      "report" => "MARKERreport",
      "findings" => [
        finding("blocker", %{
          "title" => "MARKERtitle",
          "description" => "MARKERdescription",
          "path" => "lib/MARKERpath.ex",
          "suggested_fix" => "MARKERfix"
        })
      ]
    })
  end

  defp at_debug(fun) do
    previous = Logger.level()
    Logger.configure(level: :debug)

    try do
      capture_log([level: :debug], fun)
    after
      Logger.configure(level: previous)
    end
  end

  test "posting, reading and every refusal log and echo no content", ctx do
    review = marked()
    path = code_reviews_path(ctx.slug, ctx.number)

    log =
      at_debug(fn ->
        code_review!(ctx.sk_conn, ctx.slug, ctx.number, review)
        code_review!(ctx.sk_conn, ctx.slug, ctx.number, review, 200)
        code_reviews(ctx.sk_conn, ctx.slug, ctx.number)
        shown = read_code_review(ctx.sk_conn, ctx.slug, ctx.number, review["review_id"])
        assert shown["report"] == "MARKERreport"

        [finding] = review["findings"]

        refusals = [
          {Map.put(review, "outcome", "fix_first"), 409},
          {%{marked() | "findings" => [%{finding | "severity" => "MARKERseverity"}]}, 422},
          {%{marked() | "reviewer" => %{"name" => "MARKER\n"}}, 422},
          {Map.put(marked(), "MARKERkey", "MARKER"), 422},
          {%{marked() | "report" => "MARKER\0"}, 422},
          {Jason.encode!(marked()) <> "MARKER", 400}
        ]

        for {body, status} <- refusals do
          conn = post_json(ctx.sk_conn, path, body)
          assert json_response(conn, status)["errors"]
          refute conn.resp_body =~ "MARKER"
        end

        send(self(), {:sentry, Sentry.Context.get_all()})
      end)

    assert log =~ "POST #{path}"
    refute log =~ "MARKER"
    assert_received {:sentry, sentry}
    refute inspect(sentry, limit: :infinity, printable_limit: :infinity) =~ "MARKER"
  end

  test "a review sent to a URL that has no route leaves nothing for Sentry", ctx do
    review = marked()
    path = code_reviews_path(ctx.slug, ctx.number, "/" <> review["review_id"])

    log =
      at_debug(fn ->
        assert ctx.sk_conn |> put_json(path, review) |> json_response(404)
        send(self(), {:sentry, Sentry.Context.get_all()})
      end)

    refute log =~ "MARKER"
    assert_received {:sentry, sentry}
    refute inspect(sentry, limit: :infinity, printable_limit: :infinity) =~ "MARKER"
  end

  test "a percent-encoded path is refused, logged and reported like the plain one", ctx do
    plain = code_reviews_path(ctx.slug, ctx.number)
    review_path = "/" <> Ecto.UUID.generate()

    for path <- [
          String.replace(plain, "code-reviews", "code%2Dreviews"),
          String.replace(plain, "code-reviews", "%63ode-reviews"),
          String.replace(plain, "change-requests", "change%2drequests"),
          String.replace(plain, "/api/v1/projects/", "/%61pi/v1/project%73/")
        ] do
      log =
        at_debug(fn ->
          assert build_conn() |> post_json(path, marked()) |> json_response(401)
          stored = ctx.sk_conn |> post_json(path, marked()) |> json_response(201)
          assert stored["data"]["report"] == "MARKERreport"
          send(self(), {:sentry, Sentry.Context.get_all()})
          assert ctx.sk_conn |> put_json(path <> review_path, marked()) |> json_response(404)
          send(self(), {:sentry, Sentry.Context.get_all()})
        end)

      assert log =~ "POST #{path}"
      refute log =~ "MARKER"

      for _ <- 1..2 do
        assert_received {:sentry, sentry}
        assert sentry.request.url =~ path
        refute inspect(sentry, limit: :infinity, printable_limit: :infinity) =~ "MARKER"
      end
    end
  end

  # Postgres quotes the whole row in the error of a NOT NULL violation.
  test "a database error that quotes the row is raised without it", ctx do
    Repo.query!("ALTER TABLE code_reviews ADD COLUMN extra integer NOT NULL")

    log =
      at_debug(fn ->
        error =
          assert_raise StorageError, fn ->
            post_json(ctx.sk_conn, code_reviews_path(ctx.slug, ctx.number), marked())
          end

        assert error.sqlstate == "23502"
        refute inspect(error, printable_limit: :infinity) =~ "MARKER"
        refute Exception.message(error) =~ "MARKER"
      end)

    refute log =~ "MARKER"
  end

  # What a crash report of a process that holds a review prints.
  test "a stored review inspects without its content", ctx do
    code_review!(ctx.sk_conn, ctx.slug, ctx.number, marked())
    text = inspect(Repo.one!(CodeReview), limit: :infinity, printable_limit: :infinity)
    refute text =~ "MARKERreport"
    refute text =~ "MARKERtitle"
    refute text =~ "MARKERpath"
  end
end
