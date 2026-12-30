defmodule GoodFlowsWeb.Api.V1.StoredChangeStateTest do
  # Creating changes, pushing versions against a base, moving changes
  # between states, approving by moving into Ready for agent, the push and
  # archive locks, and the move history.
  use GoodFlowsWeb.ConnCase, async: true

  import Ecto.Query, only: [from: 2]
  import GoodFlows.AccountsFixtures
  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.SpryFixtures
  import OpenApiSpex.TestAssertions

  alias GoodFlows.Repo
  alias GoodFlows.StoredChanges.{Change, Version}
  alias GoodFlowsWeb.ApiSpec

  setup :api_setup

  setup ctx do
    owner = Repo.preload(ctx.sk_key, :account_user).account_user
    %{project: project_fixture(ctx.account), owner: owner}
  end

  @source %{"commit" => nil, "branch" => nil, "dirty" => true}

  defp cpath(ctx, suffix \\ ""), do: "/api/v1/projects/#{ctx.project.slug}/changes#{suffix}"

  defp change_md(id, extra \\ ""), do: GoodFlows.StoredChangeFixtures.change_md(id, extra)

  defp qa_md(id, extra \\ "") do
    """
    ---
    format: qa-scenarios/2
    source: intent
    change: "#{id}"
    specs: uncommitted
    review: null
    scenarios:
      - id: 1
        name: "Log in"
        priority: must
    ---

    ## Scenarios

    ### 1. Log in (Must)
    #{extra}
    """
  end

  defp files(id, body \\ ""),
    do: %{"change.md" => change_md(id) <> body, "qa-scenarios.md" => qa_md(id)}

  defp create(conn, ctx, id, title \\ "A title"),
    do: post_json(conn, cpath(ctx), %{"id" => id, "title" => title})

  defp push(conn, ctx, id, files, base, extra \\ %{}) do
    body = Map.merge(%{"files" => files, "source" => @source, "base_version" => base}, extra)
    post_json(conn, cpath(ctx, "/#{id}/versions"), body)
  end

  defp move(conn, ctx, id, body), do: post_json(conn, cpath(ctx, "/#{id}/state"), body)

  defp read(ctx, id), do: ctx.sk_conn |> get(cpath(ctx, "/#{id}")) |> json_response(200)

  defp moves(ctx, id),
    do: ctx.sk_conn |> get(cpath(ctx, "/#{id}/transitions")) |> json_response(200)

  defp versions(ctx, id),
    do: ctx.sk_conn |> get(cpath(ctx, "/#{id}/versions")) |> json_response(200) |> Map.get("data")

  # Newest first.
  defp events(ctx, type) do
    ctx.sk_conn
    |> get("/api/v1/projects/#{ctx.project.slug}/events")
    |> json_response(200)
    |> Map.fetch!("data")
    |> Enum.filter(&(&1["type"] == type))
    |> Enum.reverse()
  end

  defp set_state!(ctx, id, state) do
    Repo.get_by!(Change, project_id: ctx.project.id, change_id: id)
    |> Ecto.Changeset.change(state: state)
    |> Repo.update!()
  end

  defp policy!(ctx, approver) do
    {:ok, :created, _} =
      GoodFlows.ReviewPolicies.write(ctx.project, ctx.owner, ctx.sk_key, %{
        "previous_version" => GoodFlows.ReviewPolicies.current(ctx.project).version,
        "policy" => %{"format" => "review-policy/1", "scenarios" => %{"approver" => approver}}
      })
  end

  describe "create" do
    test "creates a change in backlog with no version and refuses a second create", ctx do
      created =
        ctx.sk_conn
        |> create(ctx, "add-login", "  Sign in with a magic link ")
        |> json_response(201)

      assert_schema(created, "StoredChangeResponse", ApiSpec.spec())

      assert %{
               "change_id" => "add-login",
               "state" => "backlog",
               "title" => "Sign in with a magic link",
               "approved_version" => nil,
               "version" => nil,
               "files" => []
             } = created["data"]

      shown = read(ctx, "add-login")
      assert_schema(shown, "StoredChangeResponse", ApiSpec.spec())

      assert %{"state" => "backlog", "version" => nil, "files" => [], "links" => nil} =
               shown["data"]

      refute Map.has_key?(shown["data"], "status")

      exists = ctx.sk_conn |> create(ctx, "add-login", "Other") |> json_response(409)

      assert %{
               "error" => "change_exists",
               "state" => "backlog",
               "title" => "Sign in with a magic link"
             } =
               exists["errors"]

      assert read(ctx, "add-login")["data"]["title"] == "Sign in with a magic link"

      assert [%{"data" => %{"change_id" => "add-login", "title" => "Sign in with a magic link"}}] =
               events(ctx, "change_created")

      assert [
               %{"from" => nil, "to" => "backlog", "cause" => "person", "version" => nil}
             ] = moves(ctx, "add-login")["data"]
    end

    test "the create answer lists change requests already linking the id", ctx do
      cr = create_cr_linked_before!(ctx.sk_conn, ctx.project, "add-login")

      created = ctx.sk_conn |> create(ctx, "add-login") |> json_response(201)
      assert_schema(created, "StoredChangeResponse", ApiSpec.spec())

      assert created["data"]["change_requests"] == [
               %{"number" => cr["number"], "state" => "draft"}
             ]

      assert created["data"]["change_requests"] ==
               read(ctx, "add-login")["data"]["change_requests"]
    end

    test "refuses a malformed id, title or body", ctx do
      for body <- [
            %{"id" => "Bad_Id", "title" => "t"},
            %{"id" => "ok", "title" => "   "},
            %{"id" => "ok", "title" => String.duplicate("x", 201)},
            %{"id" => "ok", "title" => "tab\there"},
            %{"id" => "ok"},
            %{"id" => "ok", "title" => "t", "extra" => 1}
          ] do
        assert %{"errors" => errors} =
                 ctx.sk_conn |> post_json(cpath(ctx), body) |> json_response(422)

        assert map_size(errors) > 0
      end

      assert ctx.sk_conn |> create(ctx, "ok", String.duplicate("é", 200)) |> json_response(201)
    end

    test "public keys cannot create, push or move", ctx do
      ctx.sk_conn |> create(ctx, "add-login") |> json_response(201)
      assert ctx.pk_conn |> create(ctx, "other") |> json_response(403)
      assert ctx.pk_conn |> push(ctx, "add-login", files("add-login"), 0) |> json_response(403)
      assert ctx.pk_conn |> move(ctx, "add-login", %{"to" => "abandoned"}) |> json_response(403)
      assert read(ctx, "add-login")["data"]["state"] == "backlog"
      assert versions(ctx, "add-login") == []
    end
  end

  describe "push" do
    test "scenario 1: a push needs a created id, a /2 change.md and a base", ctx do
      ctx.sk_conn |> create(ctx, "add-login") |> json_response(201)

      v1 =
        Map.put(
          files("add-login"),
          "change.md",
          String.replace(change_md("add-login"), "/2", "/1")
        )

      assert ctx.sk_conn |> push(ctx, "add-login", v1, 0) |> json_response(422)

      with_status =
        Map.put(files("add-login"), "change.md", change_md("add-login", "status: proposed\n"))

      assert %{"errors" => %{"files.change.md.status" => _}} =
               ctx.sk_conn |> push(ctx, "add-login", with_status, 0) |> json_response(422)

      assert %{"errors" => %{"body" => ["has an unknown field"]}} =
               ctx.sk_conn
               |> push(ctx, "add-login", files("add-login"), 0, %{"foo" => 1})
               |> json_response(422)

      no_base = %{"files" => files("add-login"), "source" => @source}

      assert %{"errors" => %{"base_version" => _}} =
               ctx.sk_conn
               |> post_json(cpath(ctx, "/add-login/versions"), no_base)
               |> json_response(422)

      assert ctx.sk_conn |> push(ctx, "add-logout", files("add-logout"), 0) |> json_response(404)

      assert %{"errors" => %{"files.change.md.id" => _}} =
               ctx.sk_conn |> push(ctx, "add-login", files("add-logout"), 0) |> json_response(422)

      assert versions(ctx, "add-login") == []

      created = ctx.sk_conn |> push(ctx, "add-login", files("add-login"), 0) |> json_response(201)
      assert_schema(created, "StoredChangePushResponse", ApiSpec.spec())

      assert %{
               "version" => 1,
               "replaced_version" => nil,
               "duplicate" => false,
               "size" => "small",
               "door" => "two_way",
               "state" => "backlog",
               "approved_version" => nil,
               "archived" => false,
               "approved" => false
             } = created["data"]

      refute Map.has_key?(created["data"], "status")
      assert Repo.get_by!(Version, version: 1).files == files("add-login")

      again = ctx.sk_conn |> push(ctx, "add-login", files("add-login"), 0) |> json_response(200)
      assert %{"duplicate" => true, "version" => 1, "state" => "backlog"} = again["data"]
      assert length(versions(ctx, "add-login")) == 1

      assert [%{"data" => %{"change_id" => "add-login", "version" => 1, "archived" => false}}] =
               events(ctx, "change_pushed")
    end

    test "scenario 2: a stale base is a version conflict with the latest files", ctx do
      ctx.sk_conn |> create(ctx, "add-login") |> json_response(201)

      conflict =
        ctx.sk_conn |> push(ctx, "add-login", files("add-login"), 3) |> json_response(409)

      assert %{
               "error" => "version_conflict",
               "latest_version" => 0,
               "files" => [],
               "artifacts" => []
             } =
               conflict["errors"]

      ctx.sk_conn |> push(ctx, "add-login", files("add-login"), 0) |> json_response(201)
      v2 = files("add-login", "Two.\n")

      assert %{"data" => %{"version" => 2}} =
               ctx.sk_conn |> push(ctx, "add-login", v2, 1) |> json_response(201)

      conflict =
        ctx.sk_conn
        |> push(ctx, "add-login", files("add-login", "Three.\n"), 1)
        |> json_response(409)

      assert %{"error" => "version_conflict", "latest_version" => 2, "files" => latest_files} =
               conflict["errors"]

      assert Map.new(latest_files, &{&1["path"], &1["text"]}) == v2
      assert length(versions(ctx, "add-login")) == 2

      assert %{"data" => %{"duplicate" => true, "version" => 2}} =
               ctx.sk_conn |> push(ctx, "add-login", v2, 1) |> json_response(200)
    end

    test "scenario 7: a push in ready_for_agent sends the change back to ready_for_human", ctx do
      ctx.sk_conn |> create(ctx, "policy-one") |> json_response(201)
      ctx.sk_conn |> push(ctx, "policy-one", files("policy-one"), 0) |> json_response(201)

      ctx.sk_conn
      |> move(ctx, "policy-one", %{"to" => "ready_for_agent", "version" => 1})
      |> json_response(200)

      pushed =
        ctx.sk_conn
        |> push(ctx, "policy-one", files("policy-one", "Two.\n"), 1)
        |> json_response(201)

      assert %{"version" => 2, "state" => "ready_for_human", "approved_version" => nil} =
               pushed["data"]

      assert [newest | _] = moves(ctx, "policy-one")["data"]

      assert %{
               "from" => "ready_for_agent",
               "to" => "ready_for_human",
               "cause" => "push",
               "version" => 2,
               "key_id" => key_id
             } = newest

      assert key_id == ctx.sk_key.id

      assert [%{"number" => nil, "data" => %{"version" => 2, "archived" => false}} | _] =
               events(ctx, "change_pushed")

      assert [
               %{
                 "number" => nil,
                 "data" => %{
                   "change_id" => "policy-one",
                   "from" => "ready_for_agent",
                   "to" => "ready_for_human",
                   "cause" => "push",
                   "version" => 2
                 }
               }
               | _
             ] = events(ctx, "change_state_changed")

      ctx.sk_conn |> create(ctx, "add-login") |> json_response(201)
      ctx.sk_conn |> push(ctx, "add-login", files("add-login"), 0) |> json_response(201)
      before = length(events(ctx, "change_state_changed"))

      assert %{"data" => %{"state" => "backlog"}} =
               ctx.sk_conn
               |> push(ctx, "add-login", files("add-login", "x\n"), 1)
               |> json_response(201)

      assert length(events(ctx, "change_state_changed")) == before
    end

    test "scenario 8: ordinary pushes are locked from in_progress on, archive pushes outside a build are refused",
         ctx do
      ctx.sk_conn |> create(ctx, "add-login") |> json_response(201)
      ctx.sk_conn |> push(ctx, "add-login", files("add-login"), 0) |> json_response(201)

      archive =
        Map.put(
          files("add-login", "Done.\n"),
          "verification.md",
          GoodFlows.StoredChangeFixtures.verification_md("add-login")
        )

      refused =
        ctx.sk_conn
        |> push(ctx, "add-login", archive, 1, %{"archive" => true})
        |> json_response(409)

      assert %{"error" => "archive_not_allowed", "state" => "backlog", "detail" => detail} =
               refused["errors"]

      assert detail =~ "done while its latest version is not archived"
      assert detail =~ "push without archive"

      ctx.sk_conn |> move(ctx, "add-login", %{"to" => "abandoned"}) |> json_response(200)

      assert %{
               "errors" => %{
                 "error" => "archive_not_allowed",
                 "state" => "abandoned",
                 "detail" => abandoned_detail
               }
             } =
               ctx.sk_conn
               |> push(ctx, "add-login", archive, 1, %{"archive" => true})
               |> json_response(409)

      assert abandoned_detail =~ "restore it to backlog first, then push"
      refute abandoned_detail =~ "push without archive"

      locked =
        ctx.sk_conn |> push(ctx, "add-login", files("add-login", "x\n"), 1) |> json_response(409)

      assert %{"error" => "change_locked", "state" => "abandoned", "detail" => detail} =
               locked["errors"]

      assert detail =~ "restore it to backlog"

      for {state, next_step} <- [
            {"in_progress", "only the build's archive push is accepted"},
            {"in_review", "only the build's archive push is accepted"},
            {"done", "create a new change"}
          ] do
        set_state!(ctx, "add-login", state)

        assert %{"errors" => %{"error" => "change_locked", "state" => ^state, "detail" => detail}} =
                 ctx.sk_conn
                 |> push(ctx, "add-login", files("add-login", "x\n"), 1)
                 |> json_response(409)

        assert detail =~ next_step
        refute detail =~ "move it back"

        assert %{"data" => %{"duplicate" => true}} =
                 ctx.sk_conn
                 |> push(ctx, "add-login", files("add-login"), 0)
                 |> json_response(200)
      end

      assert length(versions(ctx, "add-login")) == 1
    end

    test "an archive push in a build stores the archived version and freezes the change", ctx do
      ctx.sk_conn |> create(ctx, "add-login") |> json_response(201)
      ctx.sk_conn |> push(ctx, "add-login", files("add-login"), 0) |> json_response(201)

      ctx.member_sk_conn
      |> move(ctx, "add-login", %{"to" => "ready_for_agent", "version" => 1})
      |> json_response(200)

      set_state!(ctx, "add-login", "in_progress")

      archive =
        Map.put(
          files("add-login", "Done.\n"),
          "verification.md",
          GoodFlows.StoredChangeFixtures.verification_md("add-login")
        )

      no_verification = files("add-login", "Done.\n")

      assert %{"errors" => %{"files.verification.md" => _}} =
               ctx.sk_conn
               |> push(ctx, "add-login", no_verification, 1, %{"archive" => true})
               |> json_response(422)

      other_qa = Map.put(archive, "qa-scenarios.md", qa_md("add-login", "More."))

      assert %{"errors" => %{"files.qa-scenarios.md" => _}} =
               ctx.sk_conn
               |> push(ctx, "add-login", other_qa, 1, %{"archive" => true})
               |> json_response(422)

      assert %{"errors" => %{"error" => "version_conflict"}} =
               ctx.sk_conn
               |> push(ctx, "add-login", archive, 0, %{"archive" => true})
               |> json_response(409)

      set_state!(ctx, "add-login", "in_review")

      stored =
        ctx.sk_conn
        |> push(ctx, "add-login", archive, 1, %{"archive" => true})
        |> json_response(201)

      assert %{
               "version" => 2,
               "archived" => true,
               "state" => "in_review",
               "approved_version" => 1
             } =
               stored["data"]

      assert [%{"data" => %{"version" => 2, "archived" => true}} | _] =
               events(ctx, "change_pushed")

      assert [%{"to" => "ready_for_agent"} | _] = moves(ctx, "add-login")["data"]

      assert %{"data" => %{"duplicate" => true}} =
               ctx.sk_conn
               |> push(ctx, "add-login", archive, 1, %{"archive" => true})
               |> json_response(200)

      # Before done, an archived version does not freeze the change.
      assert %{"errors" => %{"error" => "change_locked"}} =
               ctx.sk_conn
               |> push(ctx, "add-login", files("add-login", "z\n"), 2)
               |> json_response(409)

      set_state!(ctx, "add-login", "done")

      for {body, extra} <- [
            {archive, %{}},
            {files("add-login", "z\n"), %{}},
            {archive, %{"archive" => false}}
          ] do
        assert %{"errors" => %{"error" => "change_archived"}} =
                 ctx.sk_conn |> push(ctx, "add-login", body, 2, extra) |> json_response(409)
      end

      assert [%{"version" => 2, "archived" => true, "approved" => false}, %{"approved" => true}] =
               versions(ctx, "add-login")
    end
  end

  describe "moves" do
    test "scenario 4: a person moves a change by hand and abandoned changes are locked", ctx do
      ctx.sk_conn |> create(ctx, "empty-one") |> json_response(201)

      refused =
        ctx.sk_conn |> move(ctx, "empty-one", %{"to" => "ready_for_human"}) |> json_response(409)

      assert %{
               "error" => "transition_not_allowed",
               "from" => "backlog",
               "to" => "ready_for_human"
             } =
               refused["errors"]

      ctx.sk_conn |> push(ctx, "empty-one", files("empty-one"), 0) |> json_response(201)

      moved =
        ctx.sk_conn
        |> move(ctx, "empty-one", %{"to" => "ready_for_human", "note" => "ready for review"})
        |> json_response(200)

      assert %{"state" => "ready_for_human", "title" => "A title", "approved_version" => nil} =
               moved["data"]

      assert ctx.sk_conn
             |> move(ctx, "empty-one", %{"to" => "ready_for_human", "note" => "again"})
             |> json_response(200)

      assert length(moves(ctx, "empty-one")["data"]) == 2

      for {to, error} <- [
            {"in_progress", "transition_not_allowed"},
            {"in_review", "state_derived"},
            {"done", "state_derived"}
          ] do
        assert %{"errors" => %{"error" => ^error, "to" => ^to}} =
                 ctx.sk_conn |> move(ctx, "empty-one", %{"to" => to}) |> json_response(409)
      end

      assert read(ctx, "empty-one")["data"]["state"] == "ready_for_human"

      ctx.sk_conn |> move(ctx, "empty-one", %{"to" => "abandoned"}) |> json_response(200)

      assert %{"errors" => %{"error" => "change_locked", "state" => "abandoned"}} =
               ctx.sk_conn
               |> push(ctx, "empty-one", files("empty-one", "x\n"), 1)
               |> json_response(409)

      assert length(versions(ctx, "empty-one")) == 1

      assert %{"errors" => %{"error" => "transition_not_allowed"}} =
               ctx.sk_conn
               |> move(ctx, "empty-one", %{"to" => "ready_for_human"})
               |> json_response(409)

      ctx.sk_conn |> move(ctx, "empty-one", %{"to" => "backlog"}) |> json_response(200)
      assert read(ctx, "empty-one")["data"]["state"] == "backlog"

      listed = moves(ctx, "empty-one")
      assert_schema(listed, "StoredChangeTransitionListResponse", ApiSpec.spec())

      assert [
               %{"from" => "abandoned", "to" => "backlog"},
               %{"from" => "ready_for_human", "to" => "abandoned"},
               %{"from" => "backlog", "to" => "ready_for_human", "note" => "ready for review"},
               %{"from" => nil, "to" => "backlog", "note" => nil}
             ] = listed["data"]

      for entry <- listed["data"] do
        assert %{"cause" => "person", "member" => %{"user_id" => user_id}, "key_id" => key_id} =
                 entry

        assert user_id == ctx.owner.user_id
        assert key_id == ctx.sk_key.id
      end

      assert length(events(ctx, "change_state_changed")) == 3
    end

    test "no one moves a change back from in_progress or in_review, nor out of done",
         ctx do
      ctx.sk_conn |> create(ctx, "add-login") |> json_response(201)
      ctx.sk_conn |> push(ctx, "add-login", files("add-login"), 0) |> json_response(201)
      moves_before = length(moves(ctx, "add-login")["data"])
      events_before = length(events(ctx, "change_state_changed"))

      for {from, to, error} <- [
            {"in_progress", "backlog", "transition_not_allowed"},
            {"in_progress", "ready_for_human", "transition_not_allowed"},
            {"in_review", "backlog", "transition_not_allowed"},
            {"in_review", "ready_for_human", "transition_not_allowed"},
            {"in_review", "in_review", "state_derived"},
            {"done", "backlog", "transition_not_allowed"},
            {"done", "abandoned", "transition_not_allowed"},
            {"done", "done", "transition_not_allowed"}
          ] do
        set_state!(ctx, "add-login", from)

        refused = ctx.sk_conn |> move(ctx, "add-login", %{"to" => to}) |> json_response(409)

        assert %{"error" => ^error, "from" => ^from, "to" => ^to} =
                 refused["errors"],
               "#{from} -> #{to}"

        assert read(ctx, "add-login")["data"]["state"] == from
      end

      assert length(moves(ctx, "add-login")["data"]) == moves_before
      assert length(events(ctx, "change_state_changed")) == events_before
    end

    test "moving an approved change to abandoned clears approved_version", ctx do
      ctx.sk_conn |> create(ctx, "add-login") |> json_response(201)
      ctx.sk_conn |> push(ctx, "add-login", files("add-login"), 0) |> json_response(201)

      assert %{"data" => %{"approved_version" => 1}} =
               ctx.sk_conn
               |> move(ctx, "add-login", %{"to" => "ready_for_agent", "version" => 1})
               |> json_response(200)

      assert %{"data" => %{"state" => "abandoned", "approved_version" => nil}} =
               ctx.sk_conn |> move(ctx, "add-login", %{"to" => "abandoned"}) |> json_response(200)

      assert %{"state" => "abandoned", "approved_version" => nil, "approved" => false} =
               read(ctx, "add-login")["data"]

      assert Enum.all?(versions(ctx, "add-login"), &(&1["approved"] == false))
    end

    test "a move's refusals name the move's next step", ctx do
      ctx.sk_conn |> create(ctx, "add-login") |> json_response(201)
      ctx.sk_conn |> push(ctx, "add-login", files("add-login"), 0) |> json_response(201)
      ctx.sk_conn |> push(ctx, "add-login", files("add-login", "Two.\n"), 1) |> json_response(201)

      stale =
        ctx.sk_conn
        |> move(ctx, "add-login", %{"to" => "ready_for_agent", "version" => 1})
        |> json_response(409)

      assert %{"error" => "version_conflict", "latest_version" => 2, "detail" => detail} =
               stale["errors"]

      assert detail =~ "review version 2"
      assert detail =~ "move the change again naming version 2"
      refute detail =~ "merge your edit"

      ctx.sk_conn
      |> move(ctx, "add-login", %{"to" => "ready_for_agent", "version" => 2})
      |> json_response(200)

      ctx.sk_conn
      |> push(ctx, "add-login", files("add-login", "Three.\n"), 2)
      |> json_response(201)

      ctx.sk_conn |> move(ctx, "add-login", %{"to" => "ready_for_human"}) |> json_response(200)

      ctx.sk_conn
      |> move(ctx, "add-login", %{"to" => "ready_for_agent", "version" => 3})
      |> json_response(200)

      again =
        ctx.sk_conn
        |> move(ctx, "add-login", %{"to" => "ready_for_agent", "version" => 2})
        |> json_response(409)

      assert %{
               "error" => "transition_not_allowed",
               "from" => "ready_for_agent",
               "to" => "ready_for_agent",
               "detail" => detail
             } = again["errors"]

      assert detail =~ "already in ready_for_agent"
      assert detail =~ "move it back to ready_for_human"
      assert read(ctx, "add-login")["data"]["approved_version"] == 3
    end

    test "a move is checked for its body, its id and its note", ctx do
      assert ctx.sk_conn |> move(ctx, "nope", %{"to" => "backlog"}) |> json_response(404)
      ctx.sk_conn |> create(ctx, "add-login") |> json_response(201)

      for body <- [
            %{"to" => "bogus"},
            %{},
            %{"to" => "backlog", "note" => ""},
            %{"to" => "backlog", "note" => String.duplicate("x", 4_001)},
            %{"to" => "backlog", "note" => "a\u0000b"},
            %{"to" => "backlog", "version" => "1"},
            %{"to" => "backlog", "version" => 0},
            %{"to" => "backlog", "version" => nil},
            %{"to" => "backlog", "note" => nil},
            %{"to" => "backlog", "extra" => true}
          ] do
        assert ctx.sk_conn |> move(ctx, "add-login", body) |> json_response(422),
               inspect(body)
      end

      assert ctx.sk_conn
             |> move(ctx, "add-login", %{
               "to" => "abandoned",
               "note" => String.duplicate("é", 4_000)
             })
             |> json_response(200)

      assert %{
               "errors" => %{
                 "error" => "version_conflict",
                 "latest_version" => 0,
                 "detail" => detail
               }
             } =
               ctx.sk_conn
               |> move(ctx, "add-login", %{"to" => "backlog", "version" => 1})
               |> json_response(409)

      assert detail =~ "The change has no version yet; leave version out"
      assert ctx.sk_conn |> move(ctx, "add-login", %{"to" => "backlog"}) |> json_response(200)
      ctx.sk_conn |> move(ctx, "add-login", %{"to" => "abandoned"}) |> json_response(200)

      for to <- ~w(ready_for_human ready_for_agent) do
        body = if to == "ready_for_agent", do: %{"to" => to, "version" => 1}, else: %{"to" => to}

        assert %{
                 "errors" => %{
                   "error" => "transition_not_allowed",
                   "from" => "abandoned",
                   "detail" => detail
                 }
               } = ctx.sk_conn |> move(ctx, "add-login", body) |> json_response(409)

        assert detail =~ "restore it to backlog first"
        refute detail =~ "moving the change to #{to}"
      end
    end

    test "a move naming a version of a change with no version names steps the API accepts",
         ctx do
      conflict = fn id, body ->
        assert %{"errors" => %{"latest_version" => 0, "detail" => detail}} =
                 ctx.sk_conn |> move(ctx, id, body) |> json_response(409)

        assert detail =~ "leave version out"
        assert detail =~ "to approve it, push its files to it in backlog first"
      end

      ctx.sk_conn |> create(ctx, "drop-it") |> json_response(201)
      conflict.("drop-it", %{"to" => "abandoned", "version" => 1})
      assert ctx.sk_conn |> move(ctx, "drop-it", %{"to" => "abandoned"}) |> json_response(200)

      ctx.sk_conn |> create(ctx, "approve-it") |> json_response(201)
      conflict.("approve-it", %{"to" => "ready_for_agent", "version" => 1})

      assert ctx.sk_conn
             |> move(ctx, "approve-it", %{"to" => "ready_for_agent"})
             |> json_response(422)

      ctx.sk_conn |> push(ctx, "approve-it", files("approve-it"), 0) |> json_response(201)

      assert %{"data" => %{"approved_version" => 1}} =
               ctx.sk_conn
               |> move(ctx, "approve-it", %{"to" => "ready_for_agent", "version" => 1})
               |> json_response(200)
    end

    test "scenario 5: moving to ready_for_agent approves the latest version", ctx do
      ctx.sk_conn |> create(ctx, "add-login") |> json_response(201)
      ctx.sk_conn |> push(ctx, "add-login", files("add-login"), 0) |> json_response(201)
      ctx.sk_conn |> push(ctx, "add-login", files("add-login", "Two.\n"), 1) |> json_response(201)

      assert %{"errors" => %{"version" => _}} =
               ctx.sk_conn
               |> move(ctx, "add-login", %{"to" => "ready_for_agent"})
               |> json_response(422)

      assert %{"errors" => %{"error" => "version_conflict", "latest_version" => 2}} =
               ctx.sk_conn
               |> move(ctx, "add-login", %{"to" => "ready_for_agent", "version" => 1})
               |> json_response(409)

      assert %{"state" => "backlog", "approved_version" => nil} = read(ctx, "add-login")["data"]

      approved =
        ctx.sk_conn
        |> move(ctx, "add-login", %{"to" => "ready_for_agent", "version" => 2})
        |> json_response(200)

      assert %{"state" => "ready_for_agent", "approved_version" => 2} = approved["data"]

      assert %{"state" => "ready_for_agent", "approved_version" => 2, "approved" => true} =
               read(ctx, "add-login")["data"]

      assert [%{"version" => 2, "approved" => true}, %{"version" => 1, "approved" => false}] =
               versions(ctx, "add-login")

      version = ctx.sk_conn |> get(cpath(ctx, "/add-login/versions/2")) |> json_response(200)
      assert_schema(version, "StoredChangeVersionResponse", ApiSpec.spec())

      assert %{"state" => "ready_for_agent", "approved" => true, "archived" => false} =
               version["data"]

      refute Map.has_key?(version["data"], "status")
      refute Map.has_key?(version["data"], "latest_status")

      assert ctx.sk_conn
             |> move(ctx, "add-login", %{"to" => "ready_for_agent", "version" => 2})
             |> json_response(200)

      assert length(moves(ctx, "add-login")["data"]) == 2

      ctx.sk_conn |> move(ctx, "add-login", %{"to" => "backlog"}) |> json_response(200)
      assert %{"approved_version" => nil, "approved" => false} = read(ctx, "add-login")["data"]

      ctx.sk_conn |> create(ctx, "no-qa") |> json_response(201)

      ctx.sk_conn
      |> push(ctx, "no-qa", %{"change.md" => change_md("no-qa")}, 0)
      |> json_response(201)

      assert %{"errors" => %{"files.qa-scenarios.md" => _}} =
               ctx.sk_conn
               |> move(ctx, "no-qa", %{"to" => "ready_for_agent", "version" => 1})
               |> json_response(422)

      assert %{"state" => "backlog", "approved_version" => nil} = read(ctx, "no-qa")["data"]
    end

    test "scenario 6: the approver policy decides who may approve", ctx do
      policy!(ctx, "other_member")
      ctx.sk_conn |> create(ctx, "policy-one") |> json_response(201)
      ctx.sk_conn |> push(ctx, "policy-one", files("policy-one"), 0) |> json_response(201)

      forbidden =
        ctx.sk_conn
        |> move(ctx, "policy-one", %{"to" => "ready_for_agent", "version" => 1})
        |> json_response(403)

      assert forbidden["errors"]["error"] == "approver_forbidden"
      assert read(ctx, "policy-one")["data"]["state"] == "backlog"
      assert length(moves(ctx, "policy-one")["data"]) == 1

      assert ctx.sk_conn |> move(ctx, "policy-one", %{"to" => "abandoned"}) |> json_response(200)
      assert ctx.sk_conn |> move(ctx, "policy-one", %{"to" => "backlog"}) |> json_response(200)

      assert %{"data" => %{"approved_version" => 1}} =
               ctx.member_sk_conn
               |> move(ctx, "policy-one", %{"to" => "ready_for_agent", "version" => 1})
               |> json_response(200)

      member_user_id = moves(ctx, "policy-one")["data"] |> hd() |> get_in(["member", "user_id"])
      refute member_user_id == ctx.owner.user_id

      policy!(ctx, "admin")
      ctx.sk_conn |> create(ctx, "admin-one") |> json_response(201)
      ctx.sk_conn |> push(ctx, "admin-one", files("admin-one"), 0) |> json_response(201)

      assert %{"errors" => %{"error" => "approver_forbidden"}} =
               ctx.member_sk_conn
               |> move(ctx, "admin-one", %{"to" => "ready_for_agent", "version" => 1})
               |> json_response(403)

      assert ctx.sk_conn
             |> move(ctx, "admin-one", %{"to" => "ready_for_agent", "version" => 1})
             |> json_response(200)
    end

    test "other_member counts a deleted pusher as another member", ctx do
      policy!(ctx, "other_member")
      ctx.sk_conn |> create(ctx, "gone") |> json_response(201)
      ctx.sk_conn |> push(ctx, "gone", files("gone"), 0) |> json_response(201)
      Repo.update_all(Version, set: [account_user_id: nil])

      assert ctx.sk_conn
             |> move(ctx, "gone", %{"to" => "ready_for_agent", "version" => 1})
             |> json_response(200)
    end
  end

  describe "the orchestrator's approval limit" do
    # The owner pushes; `bot` is the plain member the policy names.
    setup ctx do
      bot = account_user_fixture(ctx.account, user_fixture(), :member)
      {_key, token} = api_key_fixture(bot, %{type: :private})
      %{bot: bot, bot_conn: api_conn(token)}
    end

    defp orchestrate!(ctx, limits \\ %{}, approver \\ "any") do
      {:ok, :created, _} =
        GoodFlows.ReviewPolicies.write(ctx.project, ctx.owner, ctx.sk_key, %{
          "previous_version" => GoodFlows.ReviewPolicies.current(ctx.project).version,
          "policy" => %{
            "format" => "review-policy/1",
            "scenarios" => %{"approver" => approver},
            "orchestrator" => Map.put(limits, "user_id", ctx.bot.user_id)
          }
        })
    end

    defp pushed!(ctx, id, size, door, base \\ 0) do
      if base == 0, do: ctx.sk_conn |> create(ctx, id) |> json_response(201)
      change_md = change_md(id, "size: #{size}\ndoor: #{door}\n")
      files = %{"change.md" => change_md, "qa-scenarios.md" => qa_md(id)}
      ctx.sk_conn |> push(ctx, id, files, base) |> json_response(201)
    end

    defp approve(conn, ctx, id, version \\ 1),
      do: move(conn, ctx, id, %{"to" => "ready_for_agent", "version" => version})

    # The error of a refused approval that changed and recorded nothing.
    defp refused!(ctx, id, version \\ 1) do
      before = {read(ctx, id), moves(ctx, id), events(ctx, "change_state_changed")}
      errors = (ctx.bot_conn |> approve(ctx, id, version) |> json_response(403))["errors"]
      assert {read(ctx, id), moves(ctx, id), events(ctx, "change_state_changed")} == before
      errors
    end

    test "by default it approves two-way changes of any size and no one-way change", ctx do
      orchestrate!(ctx)
      pushed!(ctx, "wide", "project", "two_way")
      pushed!(ctx, "risky", "small", "one_way")

      assert %{"data" => %{"state" => "ready_for_agent", "approved_version" => 1}} =
               ctx.bot_conn |> approve(ctx, "wide") |> json_response(200)

      assert %{"error" => "orchestrator_forbidden", "detail" => detail} = refused!(ctx, "risky")
      assert detail =~ "orchestrator.approve_changes is two_way"

      # The limit is on approving only, and on the orchestrator only.
      assert ctx.bot_conn
             |> move(ctx, "risky", %{"to" => "ready_for_human"})
             |> json_response(200)

      assert %{"data" => %{"approved_version" => 1}} =
               ctx.member_sk_conn |> approve(ctx, "risky") |> json_response(200)
    end

    test "each value of approve_changes allows the versions it names", ctx do
      changes = [
        {"small-two", "small", "two_way"},
        {"project-two", "project", "two_way"},
        {"small-one", "small", "one_way"},
        {"project-one", "project", "one_way"}
      ]

      for {id, size, door} <- changes, do: pushed!(ctx, id, size, door)

      for {value, allowed} <- [
            {"none", []},
            {"small_two_way", ~w(small-two)},
            {"two_way", ~w(small-two project-two)},
            {"any", ~w(small-two project-two small-one project-one)}
          ] do
        orchestrate!(ctx, %{"approve_changes" => value})

        for {id, _size, _door} <- changes do
          if id in allowed do
            assert ctx.bot_conn |> approve(ctx, id) |> json_response(200)
            # A repeat of a standing approval records nothing, so no limit applies.
            assert ctx.bot_conn |> approve(ctx, id) |> json_response(200)
            assert ctx.bot_conn |> move(ctx, id, %{"to" => "backlog"}) |> json_response(200)
          else
            assert refused!(ctx, id)["error"] == "orchestrator_forbidden", "#{value} #{id}"
          end
        end
      end
    end

    test "it judges the latest version, after the approver policy and before a version conflict",
         ctx do
      orchestrate!(ctx)
      pushed!(ctx, "turned-risky", "small", "two_way")
      pushed!(ctx, "turned-risky", "small", "one_way", 1)
      assert refused!(ctx, "turned-risky", 1)["error"] == "orchestrator_forbidden"
      assert refused!(ctx, "turned-risky", 2)["error"] == "orchestrator_forbidden"

      pushed!(ctx, "turned-safe", "small", "one_way")
      pushed!(ctx, "turned-safe", "small", "two_way", 1)

      assert %{"errors" => %{"error" => "version_conflict", "latest_version" => 2}} =
               ctx.bot_conn |> approve(ctx, "turned-safe", 1) |> json_response(409)

      assert ctx.bot_conn |> approve(ctx, "turned-safe", 2) |> json_response(200)

      orchestrate!(ctx, %{}, "admin")
      assert refused!(ctx, "turned-risky", 2)["error"] == "approver_forbidden"

      ctx.sk_conn |> create(ctx, "empty") |> json_response(201)
      orchestrate!(ctx)

      assert %{"errors" => %{"error" => "version_conflict", "latest_version" => 0}} =
               ctx.bot_conn |> approve(ctx, "empty") |> json_response(409)
    end

    test "an orchestrator that became an admin approves nothing", ctx do
      orchestrate!(ctx, %{"approve_changes" => "any"})
      pushed!(ctx, "add-login", "small", "two_way")
      ctx.bot |> Ecto.Changeset.change(role: :admin) |> Repo.update!()
      assert refused!(ctx, "add-login")["error"] == "orchestrator_forbidden"
    end

    test "it holds for a move made from the dashboard", ctx do
      orchestrate!(ctx)
      pushed!(ctx, "wide", "project", "two_way")
      pushed!(ctx, "risky", "small", "one_way")
      by = GoodFlows.Review.dashboard_actor(ctx.bot)
      body = %{"to" => "ready_for_agent", "version" => 1}

      assert {:error, {:orchestrator_forbidden, {:approve_changes, "two_way"}}} =
               GoodFlows.StoredChanges.move(ctx.project, by, "risky", body)

      assert %{"state" => "backlog", "approved_version" => nil} = read(ctx, "risky")["data"]

      assert {:ok, %Change{approved_version: 1}} =
               GoodFlows.StoredChanges.move(ctx.project, by, "wide", body)
    end
  end

  describe "reads" do
    test "scenario 10: the list filters by state and public keys see only list rows", ctx do
      for id <- ~w(add-login gone policy-one) do
        ctx.sk_conn |> create(ctx, id) |> json_response(201)
      end

      ctx.sk_conn |> push(ctx, "policy-one", files("policy-one"), 0) |> json_response(201)
      ctx.sk_conn |> move(ctx, "policy-one", %{"to" => "ready_for_human"}) |> json_response(200)
      ctx.sk_conn |> move(ctx, "gone", %{"to" => "abandoned"}) |> json_response(200)

      listed = ctx.sk_conn |> get(cpath(ctx, "?state=backlog,abandoned")) |> json_response(200)
      assert_schema(listed, "StoredChangeListResponse", ApiSpec.spec())
      assert listed["data"] |> Enum.map(& &1["change_id"]) |> Enum.sort() == ~w(add-login gone)

      for row <- listed["data"] do
        assert row["state"] in ~w(backlog abandoned)
        assert %{"title" => "A title", "approved_version" => nil, "version" => nil} = row
        refute Map.has_key?(row, "status")
      end

      assert ctx.sk_conn |> get(cpath(ctx, "?status=proposed")) |> json_response(422)
      assert ctx.sk_conn |> get(cpath(ctx, "?state=bogus")) |> json_response(422)
      assert ctx.sk_conn |> get(cpath(ctx, "?state=backlog,")) |> json_response(422)

      public = ctx.pk_conn |> get(cpath(ctx)) |> json_response(200)
      assert length(public["data"]) == 3
      assert Enum.all?(public["data"], &(&1["state"] && &1["title"]))

      assert ctx.pk_conn |> get(cpath(ctx, "/add-login/transitions")) |> json_response(403)
      assert ctx.pk_conn |> get(cpath(ctx, "/no-such/transitions")) |> json_response(403)
      assert ctx.sk_conn |> get(cpath(ctx, "/no-such/transitions")) |> json_response(404)
    end

    test "the list orders a change with no version by its creation time", ctx do
      ctx.sk_conn |> create(ctx, "first") |> json_response(201)
      ctx.sk_conn |> push(ctx, "first", files("first"), 0) |> json_response(201)
      ctx.sk_conn |> create(ctx, "second") |> json_response(201)
      ctx.sk_conn |> create(ctx, "third") |> json_response(201)
      ctx.sk_conn |> push(ctx, "first", files("first", "x\n"), 1) |> json_response(201)

      page = ctx.sk_conn |> get(cpath(ctx, "?limit=2")) |> json_response(200)
      assert Enum.map(page["data"], & &1["change_id"]) == ~w(first third)

      rest =
        ctx.sk_conn
        |> get(cpath(ctx, "?limit=2&cursor=#{page["next_cursor"]}"))
        |> json_response(200)

      assert Enum.map(rest["data"], & &1["change_id"]) == ~w(second)
      assert rest["next_cursor"] == nil
    end

    test "the moves list pages newest first", ctx do
      ctx.sk_conn |> create(ctx, "add-login") |> json_response(201)
      ctx.sk_conn |> move(ctx, "add-login", %{"to" => "abandoned"}) |> json_response(200)
      ctx.sk_conn |> move(ctx, "add-login", %{"to" => "backlog"}) |> json_response(200)

      page =
        ctx.sk_conn |> get(cpath(ctx, "/add-login/transitions?limit=2")) |> json_response(200)

      assert [%{"to" => "backlog"}, %{"to" => "abandoned"}] = page["data"]

      rest =
        ctx.sk_conn
        |> get(cpath(ctx, "/add-login/transitions?limit=2&cursor=#{page["next_cursor"]}"))
        |> json_response(200)

      assert [%{"from" => nil}] = rest["data"]
      assert rest["next_cursor"] == nil

      assert ctx.sk_conn
             |> get(cpath(ctx, "/add-login/transitions?limit=0"))
             |> json_response(422)

      assert ctx.sk_conn
             |> get(cpath(ctx, "/add-login/transitions?cursor=x"))
             |> json_response(422)
    end

    test "the filtered list query uses the state index", ctx do
      now = DateTime.utc_now()

      rows =
        for i <- 1..10_000 do
          at = DateTime.add(now, -i, :second)

          %{
            id: Ecto.UUID.generate(),
            project_id: ctx.project.id,
            change_id: "c-#{i}",
            title: "c-#{i}",
            state: if(rem(i, 100) == 0, do: "abandoned", else: "backlog"),
            rank: i,
            listed_at: at,
            updated_at: at,
            inserted_at: at
          }
        end

      for chunk <- Enum.chunk_every(rows, 2_000), do: Repo.insert_all(Change, chunk)
      Repo.query!("ANALYZE stored_changes")

      for state <- ~w(abandoned backlog) do
        {sql, params} =
          GoodFlows.StoredChanges.list_query(ctx.project, %{"state" => state, "limit" => "50"})

        %{rows: plan} = Repo.query!("EXPLAIN " <> sql, params)
        plan = Enum.map_join(plan, "\n", &hd/1)
        assert plan =~ "Index Scan", plan
        refute plan =~ "Seq Scan", plan
        if state == "abandoned", do: assert(plan =~ "state_updated_at_index", plan)
      end
    end
  end

  describe "delete" do
    test "scenario 11: delete removes the change and its moves", ctx do
      ctx.sk_conn |> create(ctx, "empty-one") |> json_response(201)
      ctx.sk_conn |> move(ctx, "empty-one", %{"to" => "abandoned"}) |> json_response(200)

      assert ctx.sk_conn |> delete(cpath(ctx, "/empty-one")) |> response(204)
      assert ctx.sk_conn |> get(cpath(ctx, "/empty-one/transitions")) |> json_response(404)
      assert [%{"data" => %{"change_id" => "empty-one"}}] = events(ctx, "change_deleted")

      assert %{"data" => %{"state" => "backlog", "version" => nil}} =
               ctx.sk_conn |> create(ctx, "empty-one") |> json_response(201)

      assert [%{"from" => nil, "to" => "backlog"}] = moves(ctx, "empty-one")["data"]

      ctx.sk_conn |> create(ctx, "add-login") |> json_response(201)
      ctx.sk_conn |> push(ctx, "add-login", files("add-login"), 0) |> json_response(201)

      ctx.sk_conn
      |> move(ctx, "add-login", %{"to" => "ready_for_agent", "version" => 1})
      |> json_response(200)

      cr = create_cr(ctx.sk_conn, ctx.project.slug, %{"change_id" => "add-login"})

      assert %{"errors" => %{"change_requests" => [%{"number" => number}]}} =
               ctx.sk_conn |> delete(cpath(ctx, "/add-login")) |> json_response(409)

      assert number == cr["number"]
      assert length(versions(ctx, "add-login")) == 1
    end

    # Approves, starts and archive-pushes `id` through the API, opening no
    # change request: the change is `in_progress` with version 2 archived.
    defp archive!(ctx, id) do
      ctx.sk_conn |> create(ctx, id) |> json_response(201)
      ctx.sk_conn |> push(ctx, id, files(id), 0) |> json_response(201)
      ctx.sk_conn |> move(ctx, id, %{"to" => "ready_for_human"}) |> json_response(200)

      ctx.sk_conn
      |> move(ctx, id, %{"to" => "ready_for_agent", "version" => 1})
      |> json_response(200)

      ctx.sk_conn |> move(ctx, id, %{"to" => "in_progress"}) |> json_response(200)

      archive =
        Map.put(
          files(id, "Done.\n"),
          "verification.md",
          GoodFlows.StoredChangeFixtures.verification_md(id)
        )

      assert %{"data" => %{"version" => 2, "archived" => true}} =
               ctx.sk_conn
               |> push(ctx, id, archive, 1, %{"archive" => true})
               |> json_response(201)
    end

    defp feed_count(ctx) do
      ctx.sk_conn
      |> get("/api/v1/projects/#{ctx.project.slug}/events")
      |> json_response(200)
      |> Map.fetch!("data")
      |> length()
    end

    test "an archived change that no change request links is not deleted", ctx do
      archive!(ctx, "add-login")
      before = feed_count(ctx)

      refused = ctx.sk_conn |> delete(cpath(ctx, "/add-login")) |> json_response(409)
      assert_schema(refused, "StoredChangeArchivedDeleteResponse", ApiSpec.spec())

      assert %{"error" => "change_archived", "archived_version" => 2, "detail" => detail} =
               refused["errors"]

      assert detail =~ "add-login"
      assert detail =~ "version 2"
      assert detail =~ "cannot be deleted"
      assert detail =~ "new change id"

      assert %{"data" => %{"state" => "in_progress"}} = read(ctx, "add-login")

      assert [%{"version" => 2, "archived" => true}, %{"version" => 1}] =
               versions(ctx, "add-login")

      assert feed_count(ctx) == before
      assert events(ctx, "change_deleted") == []
    end

    test "a change done before states existed, its latest version marked archived, is not deleted",
         ctx do
      ctx.sk_conn |> create(ctx, "add-login") |> json_response(201)
      ctx.sk_conn |> push(ctx, "add-login", files("add-login"), 0) |> json_response(201)

      ctx.sk_conn
      |> push(ctx, "add-login", files("add-login", "Two.\n"), 1)
      |> json_response(201)

      # What the states migration does to a change stored as `archived`.
      change = Repo.get_by!(Change, project_id: ctx.project.id, change_id: "add-login")
      set_state!(ctx, "add-login", "done")

      Repo.update_all(
        from(v in Version, where: v.stored_change_id == ^change.id and v.version == 2),
        set: [archived: true]
      )

      assert %{"errors" => %{"error" => "change_archived", "archived_version" => 2}} =
               ctx.sk_conn |> delete(cpath(ctx, "/add-login")) |> json_response(409)

      assert length(versions(ctx, "add-login")) == 2
    end

    test "a change archived twice names its latest archived version", ctx do
      archive!(ctx, "add-login")

      again =
        Map.put(
          files("add-login", "Done again.\n"),
          "verification.md",
          GoodFlows.StoredChangeFixtures.verification_md("add-login")
        )

      assert %{"data" => %{"version" => 3, "archived" => true}} =
               ctx.sk_conn
               |> push(ctx, "add-login", again, 2, %{"archive" => true})
               |> json_response(201)

      assert %{"errors" => %{"archived_version" => 3, "detail" => detail}} =
               ctx.sk_conn |> delete(cpath(ctx, "/add-login")) |> json_response(409)

      assert detail =~ "version 3"
      assert length(versions(ctx, "add-login")) == 3
    end

    test "a linked archived change keeps the linked refusal", ctx do
      archive!(ctx, "add-login")
      cr = create_cr(ctx.sk_conn, ctx.project.slug, %{"change_id" => "add-login"})

      refused = ctx.sk_conn |> delete(cpath(ctx, "/add-login")) |> json_response(409)
      assert_schema(refused, "StoredChangeLinkedResponse", ApiSpec.spec())

      assert refused["errors"]["change_requests"] == [
               %{"number" => cr["number"], "state" => cr["state"]}
             ]

      refute Map.has_key?(refused["errors"], "error")
      refute Map.has_key?(refused["errors"], "archived_version")
      assert length(versions(ctx, "add-login")) == 2
    end

    test "a change with no archived version and no change request is still deleted", ctx do
      ctx.sk_conn |> create(ctx, "add-login") |> json_response(201)
      ctx.sk_conn |> push(ctx, "add-login", files("add-login"), 0) |> json_response(201)
      assert [%{"version" => 1, "archived" => false}] = versions(ctx, "add-login")

      assert ctx.sk_conn |> delete(cpath(ctx, "/add-login")) |> response(204)
      assert [%{"data" => %{"change_id" => "add-login"}}] = events(ctx, "change_deleted")
      assert ctx.sk_conn |> get(cpath(ctx, "/add-login")) |> json_response(404)
    end
  end

  describe "project feed" do
    defp feed(ctx) do
      body =
        ctx.sk_conn
        |> get("/api/v1/projects/#{ctx.project.slug}/events")
        |> json_response(200)

      assert_schema(body, "ProjectEventListResponse", ApiSpec.spec())
      body["data"]
    end

    test "creates, pushes, moves and deletes record one event each, credited to the acting key",
         ctx do
      owner = %{"user_id" => ctx.owner.user_id, "key_id" => ctx.sk_key.id, "channel" => "cli"}

      ctx.sk_conn |> create(ctx, "add-login", "  Sign in  ") |> json_response(201)
      ctx.sk_conn |> push(ctx, "add-login", files("add-login"), 0) |> json_response(201)

      ctx.member_sk_conn
      |> move(ctx, "add-login", %{"to" => "ready_for_agent", "version" => 1, "note" => "go"})
      |> json_response(200)

      [approving | _] = moves(ctx, "add-login")["data"]

      member = %{
        "user_id" => approving["member"]["user_id"],
        "key_id" => approving["key_id"],
        "channel" => "cli"
      }

      refute member == owner

      ctx.sk_conn
      |> push(ctx, "add-login", files("add-login", "Two.\n"), 1)
      |> json_response(201)

      ctx.member_sk_conn |> move(ctx, "add-login", %{"to" => "abandoned"}) |> json_response(200)
      assert ctx.sk_conn |> delete(cpath(ctx, "/add-login")) |> response(204)

      events = feed(ctx)
      assert Enum.all?(events, &(&1["number"] == nil))

      assert [
               {"change_created", owner, %{"change_id" => "add-login", "title" => "Sign in"}},
               {"change_pushed", owner,
                %{
                  "change_id" => "add-login",
                  "version" => 1,
                  "archived" => false,
                  "valid" => true
                }},
               {"change_state_changed", member,
                %{
                  "change_id" => "add-login",
                  "from" => "backlog",
                  "to" => "ready_for_agent",
                  "cause" => "person",
                  "version" => 1,
                  "change_request_number" => nil,
                  "verdict_state" => nil
                }},
               {"change_pushed", owner,
                %{
                  "change_id" => "add-login",
                  "version" => 2,
                  "archived" => false,
                  "valid" => true
                }},
               {"change_state_changed", owner,
                %{
                  "change_id" => "add-login",
                  "from" => "ready_for_agent",
                  "to" => "ready_for_human",
                  "cause" => "push",
                  "version" => 2,
                  "change_request_number" => nil,
                  "verdict_state" => nil
                }},
               {"change_state_changed", member,
                %{
                  "change_id" => "add-login",
                  "from" => "ready_for_human",
                  "to" => "abandoned",
                  "cause" => "person",
                  "version" => nil,
                  "change_request_number" => nil,
                  "verdict_state" => nil
                }},
               {"change_deleted", owner, %{"change_id" => "add-login"}}
             ] == Enum.map(events, &{&1["type"], &1["actor"], &1["data"]})
    end

    test "scenario 8: a plain member's dashboard writes are credited to their membership with no key",
         ctx do
      member_au =
        Repo.get_by!(GoodFlows.Accounts.AccountUser, account_id: ctx.account.id, role: :member)

      by = GoodFlows.Review.dashboard_actor(member_au)
      user_id = member_au.user_id
      member = %{"user_id" => user_id, "key_id" => nil, "channel" => "dashboard"}

      assert {:ok, _change} =
               GoodFlows.StoredChanges.create(ctx.project, by, %{
                 "id" => "g-one",
                 "title" => "One"
               })

      ctx.sk_conn |> create(ctx, "g-two") |> json_response(201)

      assert {:ok, %Change{state: "abandoned"}} =
               GoodFlows.StoredChanges.move(ctx.project, by, "g-one", %{
                 "to" => "abandoned",
                 "note" => "not now"
               })

      assert {:ok, _change} =
               GoodFlows.StoredChanges.update(ctx.project, by, "g-two", %{
                 "title" => "Two",
                 "rank" => %{"before" => "g-one"}
               })

      assert {:ok, _tag} = GoodFlows.ChangeTags.create(ctx.project, by, %{"name" => "ui"})
      assert {:ok, _tag} = GoodFlows.ChangeTags.update(ctx.project, by, "ui", %{"name" => "web"})
      assert :ok = GoodFlows.ChangeTags.delete(ctx.project, by, "web")

      assert [
               %{
                 "from" => "backlog",
                 "to" => "abandoned",
                 "note" => "not now",
                 "member" => %{"user_id" => ^user_id},
                 "key_id" => nil
               },
               %{"from" => nil, "to" => "backlog", "key_id" => nil}
             ] = moves(ctx, "g-one")["data"]

      assert [
               {"change_created", member, %{"change_id" => "g-one", "title" => "One"}},
               {"change_state_changed", member,
                %{
                  "change_id" => "g-one",
                  "from" => "backlog",
                  "to" => "abandoned",
                  "cause" => "person",
                  "version" => nil,
                  "change_request_number" => nil,
                  "verdict_state" => nil
                }},
               {"change_updated", member,
                %{"change_id" => "g-two", "title" => "Two", "rank" => %{"before" => "g-one"}}},
               {"tag_created", member, %{"name" => "ui", "color" => "gray"}},
               {"tag_updated", member,
                %{"from_name" => "ui", "name" => "web", "color" => "gray"}},
               {"tag_deleted", member, %{"name" => "web"}}
             ] ==
               feed(ctx)
               |> Enum.reject(
                 &(&1["data"]["change_id"] == "g-two" and &1["type"] == "change_created")
               )
               |> Enum.map(&{&1["type"], &1["actor"], &1["data"]})
    end

    test "refused, repeated and unchanged calls record no event", ctx do
      policy!(ctx, "admin")
      ctx.sk_conn |> create(ctx, "add-login") |> json_response(201)
      ctx.sk_conn |> push(ctx, "add-login", files("add-login"), 0) |> json_response(201)
      ctx.sk_conn |> create(ctx, "linked") |> json_response(201)
      create_cr_linked_before!(ctx.sk_conn, ctx.project, "linked")
      before = feed(ctx)

      ctx.sk_conn |> create(ctx, "add-login") |> json_response(409)
      ctx.sk_conn |> create(ctx, "Bad Id") |> json_response(422)
      ctx.pk_conn |> create(ctx, "other") |> json_response(403)
      ctx.sk_conn |> push(ctx, "add-login", files("add-login"), 0) |> json_response(200)

      ctx.sk_conn
      |> push(ctx, "add-login", files("add-login", "x\n"), 0)
      |> json_response(409)

      ctx.sk_conn |> push(ctx, "add-login", %{"change.md" => "nope"}, 1) |> json_response(422)
      ctx.sk_conn |> push(ctx, "nope", files("nope"), 0) |> json_response(404)
      ctx.sk_conn |> move(ctx, "add-login", %{"to" => "backlog"}) |> json_response(200)
      ctx.sk_conn |> move(ctx, "add-login", %{"to" => "in_progress"}) |> json_response(409)

      ctx.member_sk_conn
      |> move(ctx, "add-login", %{"to" => "ready_for_agent", "version" => 1})
      |> json_response(403)

      ctx.sk_conn
      |> move(ctx, "add-login", %{"to" => "ready_for_agent", "version" => 2})
      |> json_response(409)

      ctx.sk_conn
      |> move(ctx, "add-login", %{"to" => "ready_for_agent", "version" => 1})
      |> json_response(200)

      after_move = feed(ctx)
      assert length(after_move) == length(before) + 1

      ctx.sk_conn
      |> move(ctx, "add-login", %{"to" => "ready_for_agent", "version" => 1})
      |> json_response(200)

      ctx.sk_conn |> delete(cpath(ctx, "/linked")) |> json_response(409)
      ctx.sk_conn |> delete(cpath(ctx, "/nope")) |> json_response(404)

      assert feed(ctx) == after_move
    end

    test "every stored change event type can be chosen for a webhook", ctx do
      types = ~w(change_created change_pushed change_state_changed change_deleted)

      assert %{"data" => %{"types" => ^types}} =
               ctx.sk_conn
               |> post_json("/api/v1/projects/#{ctx.project.slug}/webhooks", %{
                 "url" => "https://hooks.example.com/amp/1?capability=cap-1",
                 "types" => types
               })
               |> json_response(201)
    end
  end

  test "scenario 14: OpenAPI lists the stored change events with their payload fields and the change approval's actor",
       %{conn: conn} do
    event =
      conn
      |> get(~p"/api/v1/openapi")
      |> json_response(200)
      |> get_in(["components", "schemas", "ProjectEvent"])

    types = event["properties"]["type"]["enum"]

    for type <- ~w(change_created change_pushed change_state_changed change_deleted),
        do: assert(type in types, type)

    description = event["description"]
    assert description =~ "`change_created`: `change_id`, `title`"
    assert description =~ "`change_pushed`: `change_id`, `version`, `archived`"

    assert description =~
             ~r/`change_state_changed`: `change_id`, `from`, `to`, `cause`.*`version`/s

    assert description =~ "`change_deleted`: `change_id`"

    assert description =~
             ~r/`change` for the\s+`scenario_set_approved` event of a change approval, with the\s+member\s+and\s+key\s+that\s+made\s+the\s+change's\s+approving\s+move/

    refute description =~ ~r/that pushed\s+the change version/
  end
end
