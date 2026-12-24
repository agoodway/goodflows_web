defmodule GoodFlowsWeb.Api.V1.EventControllerTest do
  use GoodFlowsWeb.ConnCase, async: true

  import Ecto.Query
  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.GradingFixtures
  import GoodFlows.MergeFixtures
  import GoodFlows.ReviewFixtures
  import GoodFlows.SpryFixtures
  import OpenApiSpex.TestAssertions

  alias GoodFlows.Accounts
  alias GoodFlows.AccountsFixtures
  alias GoodFlows.Caches.Keys
  alias GoodFlows.ChangeRequests
  alias GoodFlows.ProjectEvents
  alias GoodFlows.ProjectEvents.Event
  alias GoodFlows.Projects
  alias GoodFlows.Repo
  alias GoodFlows.Review
  alias GoodFlowsWeb.ApiSpec

  setup :api_setup

  setup ctx do
    %{project: project_fixture(ctx.account)}
  end

  defp path(ctx), do: "/api/v1/projects/#{ctx.project.slug}/events"

  defp types(conn, ctx),
    do: conn |> events(ctx.project.slug) |> Map.fetch!("data") |> Enum.map(& &1["type"])

  defp of_type(conn, ctx, type),
    do:
      conn |> events(ctx.project.slug) |> Map.fetch!("data") |> Enum.filter(&(&1["type"] == type))

  defp record!(ctx, n) do
    for i <- 1..n do
      ProjectEvents.record(
        ctx.project.id,
        nil,
        "policy_version_created",
        %{"version" => i, "note" => nil},
        nil
      )
    end
  end

  defp record_on!(ctx, number),
    do:
      ProjectEvents.record(
        ctx.project.id,
        number,
        "task_completed",
        %{"task_id" => Ecto.UUID.generate(), "item_id" => "x"},
        nil
      )

  describe "access and parameters" do
    test "sk_ and pk_ read, ck_ is 403, no key 401, other account 404, bad Accept 406", ctx do
      record!(ctx, 3)
      body = events(ctx.sk_conn, ctx.project.slug)
      assert_schema(body, "ProjectEventListResponse", ApiSpec.spec())
      assert length(body["data"]) == 3
      assert Enum.map(body["data"], & &1["data"]["version"]) == [1, 2, 3]
      assert length(events(ctx.pk_conn, ctx.project.slug)["data"]) == 3

      owner = Repo.preload(ctx.sk_key, :account_user).account_user
      {:ok, {_key, ck}} = Keys.mint(owner, ctx.project, %{"access" => "read_write"})
      assert api_conn(ck) |> get(path(ctx)) |> json_response(403)
      assert build_conn() |> get(path(ctx)) |> json_response(401)
      assert ctx.other_conn |> get(path(ctx)) |> json_response(404)
      assert ctx.sk_conn |> get("/api/v1/projects/Bad%20Slug/events") |> json_response(422)

      {406, _headers, _body} =
        assert_error_sent(406, fn ->
          ctx.sk_conn |> put_req_header("accept", "text/plain") |> get(path(ctx))
        end)
    end

    test "invalid after, limit and wait are 422 on the parameter", ctx do
      for {key, value} <- [
            {"after", "abc"},
            {"after", "-1"},
            {"limit", "0"},
            {"limit", "201"},
            {"wait", "31"},
            {"wait", "-1"}
          ] do
        assert %{"errors" => errors} =
                 ctx.sk_conn |> get(path(ctx), %{key => value}) |> json_response(422)

        assert Map.keys(errors) == [key]
      end
    end

    test "paging with next_cursor and an empty page", ctx do
      record!(ctx, 5)
      first = events(ctx.sk_conn, ctx.project.slug, %{"limit" => "3"})
      assert length(first["data"]) == 3
      assert first["next_cursor"] == List.last(first["data"])["id"]

      second = events(ctx.sk_conn, ctx.project.slug, %{"after" => first["next_cursor"]})
      assert length(second["data"]) == 2
      last = second["next_cursor"]

      assert %{"data" => [], "next_cursor" => ^last} =
               events(ctx.sk_conn, ctx.project.slug, %{"after" => last, "wait" => "0"})

      assert %{"data" => [], "next_cursor" => nil} =
               events(ctx.sk_conn, project_fixture(ctx.account).slug)
    end

    test "a wait with nothing new times out with an empty page", ctx do
      started = System.monotonic_time(:millisecond)
      assert %{"data" => []} = events(ctx.sk_conn, ctx.project.slug, %{"wait" => "1"})
      assert System.monotonic_time(:millisecond) - started >= 1_000
    end

    test "a cursor before swept events is 410 with latest_cursor; resuming works", ctx do
      [old, _kept] = record!(ctx, 2)
      long_ago = DateTime.add(DateTime.utc_now(), -91, :day)
      Repo.update_all(from(e in Event, where: e.id == ^old.id), set: [inserted_at: long_ago])

      assert ProjectEvents.sweep() >= 1
      refute Repo.get(Event, old.id)
      [newest] = record!(ctx, 1)

      gone = ctx.sk_conn |> get(path(ctx), %{"after" => "0"}) |> json_response(410)
      assert_schema(gone, "EventsGoneResponse", ApiSpec.spec())
      assert gone["latest_cursor"] == newest.id

      assert %{"data" => []} =
               events(ctx.sk_conn, ctx.project.slug, %{"after" => gone["latest_cursor"]})

      # Without `after`, the feed starts at the oldest kept event.
      assert length(events(ctx.sk_conn, ctx.project.slug)["data"]) == 2
    end

    test "change_request returns only that change request's events and moves the cursor past the rest",
         ctx do
      slug = ctx.project.slug
      _ = create_cr(ctx.sk_conn, slug)
      _ = create_cr(ctx.sk_conn, slug)
      [before] = record!(ctx, 1)
      on_first = record_on!(ctx, 1)
      _ = record_on!(ctx, 2)
      last_on_second = record_on!(ctx, 2)

      params = %{"change_request" => "1", "after" => before.id, "wait" => "0"}
      body = events(ctx.sk_conn, slug, params)
      assert_schema(body, "ProjectEventListResponse", ApiSpec.spec())
      assert Enum.map(body["data"], & &1["id"]) == [on_first.id]
      assert Enum.all?(body["data"], &(&1["number"] == 1))
      assert body["next_cursor"] == last_on_second.id

      # Only other change requests' events after the cursor.
      assert %{"data" => [], "next_cursor" => next} =
               events(ctx.sk_conn, slug, %{params | "after" => on_first.id})

      assert next == last_on_second.id

      # The same for a public key.
      assert %{"data" => [%{"number" => 1, "actor" => nil}], "next_cursor" => ^next} =
               events(ctx.pk_conn, slug, params)

      # Nothing after the cursor at all: next_cursor stays at `after`.
      assert %{"data" => [], "next_cursor" => ^next} =
               events(ctx.sk_conn, slug, %{params | "after" => next})

      # No cursor and no events in the project: next_cursor stays null.
      other = project_fixture(ctx.account)
      _ = create_cr(ctx.sk_conn, other.slug)
      Repo.delete_all(from e in Event, where: e.project_id == ^other.id)

      assert %{"data" => [], "next_cursor" => nil} =
               events(ctx.sk_conn, other.slug, %{"change_request" => "1"})
    end

    test "a full filtered page ends its cursor at its last event, so paging misses nothing",
         ctx do
      slug = ctx.project.slug
      _ = create_cr(ctx.sk_conn, slug)
      _ = create_cr(ctx.sk_conn, slug)
      [start] = record!(ctx, 1)
      a = record_on!(ctx, 1)
      b = record_on!(ctx, 1)
      _ = record_on!(ctx, 2)
      c = record_on!(ctx, 1)
      newest = record_on!(ctx, 2)

      first =
        events(ctx.sk_conn, slug, %{"change_request" => "1", "limit" => "2", "after" => start.id})

      assert Enum.map(first["data"], & &1["id"]) == [a.id, b.id]
      assert first["next_cursor"] == b.id

      second =
        events(ctx.sk_conn, slug, %{
          "change_request" => "1",
          "limit" => "2",
          "after" => first["next_cursor"]
        })

      assert Enum.map(second["data"], & &1["id"]) == [c.id]
      assert second["next_cursor"] == newest.id
    end

    test "a change_request that is not a positive integer or names no change request is 422",
         ctx do
      _ = create_cr(ctx.sk_conn, ctx.project.slug)
      other = project_fixture(ctx.account)
      _ = create_cr(ctx.sk_conn, other.slug)
      _ = create_cr(ctx.sk_conn, other.slug)

      for value <- ~w(abc 0 -1 1.5 2 999) do
        assert %{"errors" => errors} =
                 ctx.sk_conn
                 |> get(path(ctx), %{"change_request" => value})
                 |> json_response(422)

        assert Map.keys(errors) == ["change_request"], "change_request=#{value}"
      end

      assert %{"errors" => %{"change_request" => [message]}} =
               ctx.sk_conn |> get(path(ctx), %{"change_request" => "999"}) |> json_response(422)

      assert message =~ "names no change request of this project; send the number of one of"

      assert %{"data" => [%{"number" => 1}]} =
               events(ctx.sk_conn, ctx.project.slug, %{"change_request" => "1"})
    end

    test "a filtered cursor before swept events is 410", ctx do
      _ = create_cr(ctx.sk_conn, ctx.project.slug)
      old = record_on!(ctx, 1)
      _kept = record_on!(ctx, 1)
      long_ago = DateTime.add(DateTime.utc_now(), -91, :day)
      Repo.update_all(from(e in Event, where: e.id == ^old.id), set: [inserted_at: long_ago])
      assert ProjectEvents.sweep() >= 1

      assert %{"latest_cursor" => _latest} =
               ctx.sk_conn
               |> get(path(ctx), %{"after" => "0", "change_request" => "1"})
               |> json_response(410)
    end

    test "deleting a project with events deletes them", ctx do
      project = project_fixture(ctx.account)

      for v <- 1..2,
          do:
            ProjectEvents.record(
              project.id,
              nil,
              "policy_version_created",
              %{"version" => v},
              nil
            )

      assert :ok = Projects.delete_project(ctx.account, project)
      assert Repo.aggregate(from(e in Event, where: e.project_id == ^project.id), :count) == 0
    end
  end

  describe "emission" do
    test "state changes, merges, and nothing for a same-state request or a merge retry", ctx do
      slug = ctx.project.slug
      _ = create_cr(ctx.sk_conn, slug)
      _ = ctx.sk_conn |> post(cr_path(slug, 1, "/ready")) |> json_response(200)
      _ = ctx.sk_conn |> post(cr_path(slug, 1, "/ready")) |> json_response(200)
      _ = ctx.sk_conn |> post(cr_path(slug, 1, "/close")) |> json_response(200)
      _ = ctx.sk_conn |> post(cr_path(slug, 1, "/reopen")) |> json_response(200)
      merge = %{"merged_commit" => sha(7), "target_branch" => "main"}
      _ = ctx.sk_conn |> post_json(cr_path(slug, 1, "/merged"), merge) |> json_response(200)
      _ = ctx.sk_conn |> post_json(cr_path(slug, 1, "/merged"), merge) |> json_response(200)

      changes = of_type(ctx.sk_conn, ctx, "cr_state_changed")

      assert Enum.map(changes, & &1["data"]) == [
               %{"from" => "draft", "to" => "open"},
               %{"from" => "open", "to" => "closed"},
               %{"from" => "closed", "to" => "open"},
               %{"from" => "open", "to" => "merged"}
             ]

      assert Enum.all?(changes, &(&1["number"] == 1))
      assert hd(changes)["actor"]["key_id"] == ctx.sk_key.id
      assert hd(changes)["actor"]["user_id"]
    end

    test "verdict_changed when the reasons change under the same state, none for a retry",
         ctx do
      slug = ctx.project.slug
      _ = create_cr(ctx.sk_conn, slug, %{"change_id" => "add-export"})
      facts!(ctx.sk_conn, slug, 1, sha(1))
      claims!(ctx.sk_conn, slug, 1, sha(1), %{"cr" => 1, "door" => "one_way"})

      digest =
        ctx.sk_conn
        |> post_json(cr_path(slug, 1, "/scenario-sets"), set_body(intent_fm("add-export")))
        |> json_response(201)
        |> get_in(["data", "digest"])

      _ =
        ctx.sk_conn
        |> post_json(cr_path(slug, 1, "/scenario-sets/intent/approvals"), %{"digest" => digest})
        |> json_response(201)

      runs = "/api/v1/projects/#{slug}/verify-runs"
      not_run = run_doc(digest, "intent", sha(1), [result("S1"), result("S2", "not_run")])
      _ = ctx.sk_conn |> post_json(runs, not_run) |> json_response(201)
      assert "should_not_run" in rules(verdict(ctx.sk_conn, slug, 1))
      before = length(of_type(ctx.sk_conn, ctx, "verdict_changed"))

      # A retry of the same facts recomputes with nothing changed.
      facts!(ctx.sk_conn, slug, 1, sha(1))
      assert length(of_type(ctx.sk_conn, ctx, "verdict_changed")) == before

      passed =
        run_doc(digest, "intent", sha(1), [result("S1"), result("S2")],
          finished_at: "2026-11-20T11:00:00Z"
        )

      _ = ctx.sk_conn |> post_json(runs, passed) |> json_response(201)
      assert rules(verdict(ctx.sk_conn, slug, 1)) == ["one_way_door"]

      assert [event] = ctx.sk_conn |> of_type(ctx, "verdict_changed") |> Enum.drop(before)

      assert event["data"] == %{
               "from" => "needs_review",
               "to" => "needs_review",
               "head" => sha(1),
               "policy_version" => 0
             }

      assert event["actor"] == nil
      assert event["number"] == 1
    end

    test "cr_retargeted, cr_parent_changed and task_completed; pk_ sees no actor", ctx do
      slug = ctx.project.slug
      _ = create_cr(ctx.sk_conn, slug)
      _ = create_cr(ctx.sk_conn, slug)
      facts!(ctx.sk_conn, slug, 2, sha(1))
      claims!(ctx.sk_conn, slug, 2, sha(1), %{"cr" => 2, "door" => "one_way"})

      [door] = packet(ctx.sk_conn, slug, 2)["items"]
      body = %{"head" => sha(1), "answer" => "request_change", "note" => "split it"}
      _ = ctx.sk_conn |> answer(slug, 2, door["id"], body) |> json_response(201)

      [task] =
        ctx.sk_conn |> get(cr_path(slug, 2, "/tasks")) |> json_response(200) |> Map.fetch!("data")

      done = cr_path(slug, 2, "/tasks/#{task["id"]}/done")
      _ = ctx.sk_conn |> post(done) |> json_response(200)
      _ = ctx.sk_conn |> post(done) |> json_response(200)
      _ = ctx.sk_conn |> put_parent(slug, 2, 1) |> json_response(200)
      _ = ctx.sk_conn |> delete(cr_path(slug, 2, "/parent")) |> json_response(200)
      _ = ctx.sk_conn |> retarget(slug, 2, "release/2") |> json_response(200)

      expected = %{
        "cr_parent_changed" => [%{"from" => nil, "to" => 1}, %{"from" => 1, "to" => nil}],
        "cr_retargeted" => [%{"from" => "main", "to" => "release/2"}],
        "task_completed" => [%{"task_id" => task["id"], "item_id" => door["id"]}]
      }

      for {type, data} <- expected do
        events = of_type(ctx.sk_conn, ctx, type)
        assert Enum.map(events, & &1["data"]) == data
        assert Enum.all?(events, &(&1["number"] == 2 and &1["actor"]["key_id"] == ctx.sk_key.id))

        public = of_type(ctx.pk_conn, ctx, type)
        assert Enum.map(public, & &1["data"]) == data
        assert Enum.all?(public, &(&1["actor"] == nil))
      end
    end

    test "scenario set upload, approval and rejection", ctx do
      slug = ctx.project.slug
      _ = create_cr(ctx.sk_conn, slug, %{"change_id" => "add-export"})
      body = set_body(intent_fm("add-export"))

      digest =
        ctx.sk_conn
        |> post_json(cr_path(slug, 1, "/scenario-sets"), body)
        |> json_response(201)
        |> get_in(["data", "digest"])

      _ = ctx.sk_conn |> post_json(cr_path(slug, 1, "/scenario-sets"), body) |> json_response(200)
      sets = cr_path(slug, 1, "/scenario-sets/intent")

      _ =
        ctx.sk_conn
        |> post_json(sets <> "/approvals", %{"digest" => digest})
        |> json_response(201)

      reject = %{"digest" => digest, "note" => "S2 tests the wrong path"}
      _ = ctx.sk_conn |> post_json(sets <> "/rejections", reject) |> json_response(201)
      _ = ctx.sk_conn |> post_json(sets <> "/rejections", reject) |> json_response(200)

      assert [%{"data" => %{"source" => "intent", "digest" => ^digest, "version" => 1}}] =
               of_type(ctx.sk_conn, ctx, "scenario_set_uploaded")

      assert [%{"data" => approved}] = of_type(ctx.sk_conn, ctx, "scenario_set_approved")
      assert approved == %{"source" => "intent", "digest" => digest}

      assert [%{"data" => rejected}] = of_type(ctx.sk_conn, ctx, "scenario_set_rejected")

      assert rejected == %{
               "source" => "intent",
               "digest" => digest,
               "note" => "S2 tests the wrong path"
             }

      assert [%{"data" => %{"note" => nil}, "actor" => nil}] =
               of_type(ctx.pk_conn, ctx, "scenario_set_rejected")
    end

    test "diff set acceptance and weakening rejection carry source diff", ctx do
      slug = ctx.project.slug

      policy!(ctx.sk_conn, slug, %{
        "scenarios" => %{"require_approved_intent" => true, "diff_only" => "weakening"}
      })

      _ = create_cr(ctx.sk_conn, slug)
      facts!(ctx.sk_conn, slug, 1, sha(1))
      claims!(ctx.sk_conn, slug, 1, sha(1), %{"cr" => 1})

      upload = fn scenarios ->
        digest =
          ctx.sk_conn
          |> post_json(cr_path(slug, 1, "/scenario-sets"), set_body(diff_fm(sha(1), scenarios)))
          |> json_response(201)
          |> get_in(["data", "digest"])

        doc = run_doc(digest, "diff", sha(1), Enum.map(scenarios, &result(&1["id"])))
        _ = ctx.sk_conn |> post_json("/api/v1/projects/#{slug}/verify-runs", doc)
        digest
      end

      _ = upload.([scenario("S1"), scenario("S3")])
      d2 = upload.([scenario("S1"), scenario("S3", "should")])
      item = item!(packet(ctx.sk_conn, slug, 1), "diff_set_weakened")
      reject = %{"head" => sha(1), "answer" => "reject", "note" => "S3 must stay a Must"}
      _ = ctx.sk_conn |> answer(slug, 1, item["id"], reject) |> json_response(201)
      approve = %{"head" => sha(1), "answer" => "approve"}
      _ = ctx.sk_conn |> answer(slug, 1, item["id"], approve) |> json_response(201)

      assert [%{"data" => rejected}] = of_type(ctx.sk_conn, ctx, "scenario_set_rejected")
      assert rejected == %{"source" => "diff", "digest" => d2, "note" => "S3 must stay a Must"}

      assert [%{"data" => approved}] = of_type(ctx.sk_conn, ctx, "scenario_set_approved")
      assert approved == %{"source" => "diff", "digest" => d2}
    end

    test "policy_version_created has no number", ctx do
      policy!(ctx.sk_conn, ctx.project.slug, %{}, 0, "tighten migrations")
      policy!(ctx.sk_conn, ctx.project.slug, %{}, 1, "again")

      assert [%{"number" => nil, "data" => first}, %{"data" => %{"version" => 2}}] =
               of_type(ctx.sk_conn, ctx, "policy_version_created")

      assert first == %{"version" => 1, "note" => "tighten migrations"}

      assert [%{"data" => %{"note" => nil}} | _rest] =
               of_type(ctx.pk_conn, ctx, "policy_version_created")
    end

    test "answer_recorded and task_created, redacted for pk_ without adding fields", ctx do
      slug = ctx.project.slug
      _ = create_cr(ctx.sk_conn, slug)
      facts!(ctx.sk_conn, slug, 1, sha(1))
      claims!(ctx.sk_conn, slug, 1, sha(1), %{"cr" => 1, "door" => "one_way"})
      [door] = packet(ctx.sk_conn, slug, 1)["items"]

      _ =
        ctx.sk_conn
        |> answer(slug, 1, door["id"], %{
          "head" => sha(1),
          "answer" => "request_change",
          "note" => "fine for v1"
        })
        |> json_response(201)

      [recorded] = of_type(ctx.sk_conn, ctx, "answer_recorded")

      assert recorded["data"] == %{
               "item_id" => door["id"],
               "kind" => "one_way_door",
               "head" => sha(1),
               "answer" => "request_change",
               "option" => nil,
               "note" => "fine for v1",
               "carried_from_head" => nil,
               "reapplied_from_head" => nil
             }

      [task] = of_type(ctx.sk_conn, ctx, "task_created")

      assert %{"item_id" => item_id, "head" => head, "note" => "fine for v1", "task_id" => _} =
               task["data"]

      assert item_id == door["id"] and head == sha(1)

      [public] = of_type(ctx.pk_conn, ctx, "answer_recorded")
      assert public["actor"] == nil
      assert public["data"] == %{recorded["data"] | "note" => nil}

      # No `note` key is added to a type that has none.
      [state] = ctx.pk_conn |> of_type(ctx, "verdict_changed") |> Enum.take(1)
      refute Map.has_key?(state["data"], "note")

      assert ["fine for v1"] =
               Repo.all(
                 from e in Event, where: e.type == "answer_recorded", select: e.data["note"]
               )

      assert "verdict_changed" in types(ctx.sk_conn, ctx)
    end

    test "workflow_run_stored and verify_run_stored; pk_ sees data as stored, no actor", ctx do
      slug = ctx.project.slug
      _ = create_cr(ctx.sk_conn, slug, %{"change_id" => "add-export"})
      facts!(ctx.sk_conn, slug, 1, sha(1))

      digest =
        ctx.sk_conn
        |> post_json(cr_path(slug, 1, "/scenario-sets"), set_body(intent_fm("add-export")))
        |> json_response(201)
        |> get_in(["data", "digest"])

      workflow = run_document(sha(1), "passed")

      _ =
        ctx.sk_conn
        |> post_json("/api/v1/projects/#{slug}/workflow-runs", workflow)
        |> json_response(201)

      verify = run_doc(digest, "intent", sha(1), [result("S1"), result("S2")])

      _ =
        ctx.sk_conn
        |> post_json("/api/v1/projects/#{slug}/verify-runs", verify)
        |> json_response(201)

      expected = %{
        "workflow_run_stored" => %{
          "run_id" => workflow["run_id"],
          "workflow" => "ci",
          "outcome" => "passed",
          "commit" => sha(1),
          "scope" => nil
        },
        "verify_run_stored" => %{
          "run_id" => verify["run_id"],
          "commit" => sha(1),
          "source" => "intent",
          "digest" => digest
        }
      }

      for {type, data} <- expected do
        assert [%{"number" => 1, "data" => ^data, "actor" => actor}] =
                 of_type(ctx.sk_conn, ctx, type)

        assert actor["key_id"] == ctx.sk_key.id
        assert [%{"data" => ^data, "actor" => nil}] = of_type(ctx.pk_conn, ctx, type)
      end
    end
  end

  describe "actor channel" do
    setup ctx do
      slug = ctx.project.slug
      owner = Repo.preload(ctx.sk_key, :account_user).account_user
      %{slug: slug, owner: owner}
    end

    defp open_items!(ctx) do
      _ = create_cr(ctx.sk_conn, ctx.slug, %{"change_id" => "add-export"})
      facts!(ctx.sk_conn, ctx.slug, 1, sha(1))

      left_open = [
        %{"risk" => "slow", "location" => "lib/a.ex", "affected" => "ops"},
        %{"risk" => "racy", "location" => "lib/b.ex", "affected" => "ops"}
      ]

      claims!(ctx.sk_conn, ctx.slug, 1, sha(1), %{"cr" => 1, "left_open" => left_open})
      {:ok, cr} = ChangeRequests.get(ctx.project, 1)
      {cr, items(packet(ctx.sk_conn, ctx.slug, 1), "open_item")}
    end

    defp answer_event(conn, ctx, item_id),
      do:
        conn |> of_type(ctx, "answer_recorded") |> Enum.find(&(&1["data"]["item_id"] == item_id))

    test "cli, dashboard and mcp each show on their events; pk_ sees no actor", ctx do
      policy!(ctx.sk_conn, ctx.slug, %{
        "scenarios" => %{"require_approved_intent" => true, "approver" => "any"}
      })

      {cr, [cli_item, dashboard_item]} = open_items!(ctx)

      _ =
        ctx.sk_conn
        |> post_json(cr_path(ctx.slug, 1, "/scenario-sets"), set_body(intent_fm("add-export")))
        |> json_response(201)

      set_item = item!(packet(ctx.sk_conn, ctx.slug, 1), "scenario_set_approval")

      _ =
        ctx.sk_conn
        |> answer(ctx.slug, 1, cli_item["id"], %{"head" => sha(1), "answer" => "approve"})
        |> json_response(201)

      {:ok, _answer} =
        Review.answer(
          cr,
          Review.dashboard_actor(ctx.owner),
          dashboard_item["id"],
          %{"head" => sha(1), "answer" => "approve"}
        )

      {:ok, _answer} =
        Review.answer(cr, Review.mcp_actor(ctx.owner), set_item["id"], %{
          "head" => sha(1),
          "answer" => "approve"
        })

      user_id = ctx.owner.user_id
      key_id = ctx.sk_key.id

      assert %{"user_id" => ^user_id, "key_id" => ^key_id, "channel" => "cli"} =
               answer_event(ctx.sk_conn, ctx, cli_item["id"])["actor"]

      assert %{"user_id" => ^user_id, "key_id" => nil, "channel" => "dashboard"} =
               answer_event(ctx.sk_conn, ctx, dashboard_item["id"])["actor"]

      assert [%{"actor" => approved_by}] = of_type(ctx.sk_conn, ctx, "scenario_set_approved")
      assert approved_by == %{"user_id" => user_id, "key_id" => nil, "channel" => "mcp"}

      body = events(ctx.sk_conn, ctx.slug)
      assert_schema(body, "ProjectEventListResponse", ApiSpec.spec())

      assert ctx.pk_conn
             |> events(ctx.slug)
             |> Map.fetch!("data")
             |> Enum.all?(&(&1["actor"] == nil))
    end

    test "events recorded without a channel show channel null and keep their ids", ctx do
      now = DateTime.utc_now()

      for {key_id, type} <- [{ctx.sk_key.id, "change_pushed"}, {nil, "change_deleted"}] do
        Repo.insert!(%Event{
          project_id: ctx.project.id,
          type: type,
          data: %{"change_id" => "add-export"},
          actor_membership_id: ctx.owner.id,
          actor_key_id: key_id,
          inserted_at: now
        })
      end

      user_id = ctx.owner.user_id
      key_id = ctx.sk_key.id

      body = events(ctx.sk_conn, ctx.slug)
      assert_schema(body, "ProjectEventListResponse", ApiSpec.spec())

      assert [
               %{"actor" => %{"user_id" => ^user_id, "key_id" => ^key_id, "channel" => nil}},
               %{"actor" => %{"user_id" => ^user_id, "key_id" => nil, "channel" => nil}}
             ] = body["data"]
    end

    test "a removed member's dashboard event keeps its channel; one without stays null", ctx do
      {cr, [item, _other]} = open_items!(ctx)
      user = AccountsFixtures.user_fixture()
      member = AccountsFixtures.account_user_fixture(ctx.account, user, :member)

      {:ok, _answer} =
        Review.answer(cr, Review.dashboard_actor(member), item["id"], %{
          "head" => sha(1),
          "answer" => "approve"
        })

      Repo.insert!(%Event{
        project_id: ctx.project.id,
        type: "change_deleted",
        data: %{"change_id" => "add-export"},
        actor_membership_id: member.id,
        inserted_at: DateTime.utc_now()
      })

      {:ok, _removed} = Accounts.remove_user_from_account(ctx.account, user)

      assert answer_event(ctx.sk_conn, ctx, item["id"])["actor"] ==
               %{"user_id" => nil, "key_id" => nil, "channel" => "dashboard"}

      assert [%{"actor" => nil}] = of_type(ctx.sk_conn, ctx, "change_deleted")
    end
  end
end
