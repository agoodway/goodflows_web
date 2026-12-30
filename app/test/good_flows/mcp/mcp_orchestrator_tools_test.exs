defmodule GoodFlows.MCPOrchestratorToolsTest do
  # The tools an orchestrator works with over MCP alone: list_changes,
  # get_change, move_change, list_questions, answer_question and
  # approve_merge (add-orchestrator-mcp-tools). Their scopes are in
  # `GoodFlows.MCPOAuthTest`, and archived projects in
  # `GoodFlows.MCPArchivedProjectTest`.
  use GoodFlows.MCPCase, async: false

  import GoodFlows.ChangeRequestFixtures,
    only: [create_cr: 2, create_cr: 3, cr_path: 2, cr_path: 3, post_json: 3, sha: 1]

  import GoodFlows.MergeFixtures, only: [merged: 4, mergeable!: 3]
  import GoodFlows.ReviewFixtures, only: [events: 3, policy!: 3, policy!: 4]
  import GoodFlows.SpryFixtures, only: [project_fixture: 1]

  import GoodFlows.StoredChangeFixtures,
    only: [change_md: 1, change_md: 2, push_stored_change: 3, qa_md: 1]

  alias GoodFlows.Accounts
  alias GoodFlowsWeb.ConnCase

  setup :setup_mcp_account

  # `api` is an owner's private key, which also writes the policy. The
  # orchestrator (`bot`) is a plain member signed in over MCP with no key.
  setup %{user: user, account: account} do
    project = project_fixture(account)
    {_key, sk} = api_key_fixture(Accounts.get_account_user(user, account), %{type: :private})
    api = ConnCase.api_conn(sk)
    bot = user_fixture()
    account_user_fixture(account, bot, :member)
    policy!(api, project.slug, %{"orchestrator" => %{"user_id" => bot.id}})

    %{
      project: project,
      slug: project.slug,
      api: api,
      bot: bot,
      bot_mcp: %{
        account: account,
        token: access_token(bot, account, scope: "mcp:read mcp:decide")
      }
    }
  end

  defp changes_path(ctx, suffix \\ ""), do: "/api/v1/projects/#{ctx.slug}/changes#{suffix}"
  defp api_get(ctx, path), do: ctx.api |> get(path) |> json_response(200)
  defp change!(ctx, id), do: api_get(ctx, changes_path(ctx, "/#{id}"))["data"]
  defp moves!(ctx, id), do: api_get(ctx, changes_path(ctx, "/#{id}/transitions"))["data"]

  defp events_of(ctx, type),
    do: ctx.api |> events(ctx.slug, %{"limit" => 200}) |> Map.fetch!("data") |> of_type(type)

  defp of_type(events, type), do: Enum.filter(events, &(&1["type"] == type))

  defp tool(ctx, name, args), do: call_tool(ctx.bot_mcp, name, Map.put(args, "project", ctx.slug))

  defp push_change!(ctx, id, files) do
    body = %{
      "files" => files,
      "source" => %{"commit" => nil, "branch" => nil, "dirty" => false}
    }

    ctx.api |> push_stored_change(ctx.slug, body) |> json_response(201)
    id
  end

  # A valid change waiting for a person's approval.
  defp waiting!(ctx, id, door \\ "two_way") do
    push_change!(ctx, id, %{
      "change.md" => change_md(id, "door: #{door}\n"),
      "qa-scenarios.md" => qa_md(id)
    })

    ctx.api
    |> post_json(changes_path(ctx, "/#{id}/state"), %{"to" => "ready_for_human"})
    |> json_response(200)

    id
  end

  defp ask!(ctx, number, question, risk) do
    ctx.api
    |> post_json(cr_path(ctx.slug, number, "/questions"), %{
      "question" => question,
      "risk" => risk
    })
    |> json_response(201)
    |> Map.fetch!("data")
  end

  defp questions!(ctx, number), do: api_get(ctx, cr_path(ctx.slug, number, "/questions"))

  defp approval!(ctx, number),
    do: api_get(ctx, cr_path(ctx.slug, number, "/merge-approval"))["data"]

  defp actor(ctx), do: %{"user_id" => ctx.bot.id, "key_id" => nil, "channel" => "mcp"}

  describe "list_changes" do
    test "returns what the route returns to a private key, with its filters and pages", ctx do
      waiting!(ctx, "a-change")
      waiting!(ctx, "b-change")
      push_change!(ctx, "c-change", %{"change.md" => change_md("c-change")})

      ctx.api
      |> put_req_header("content-type", "application/json")
      |> patch(
        changes_path(ctx, "/a-change"),
        Jason.encode!(%{"priority" => "high", "assignee" => ctx.user.email})
      )
      |> json_response(200)

      for {args, ids} <- [
            {%{}, ~w(a-change b-change c-change)},
            {%{"state" => "ready_for_human"}, ~w(a-change b-change)},
            {%{"state" => "ready_for_human,backlog", "sort" => "rank"},
             ~w(a-change b-change c-change)},
            {%{"priority" => "high"}, ~w(a-change)},
            {%{"assignee" => ctx.user.email}, ~w(a-change)},
            {%{"assignee" => "none"}, ~w(b-change c-change)}
          ] do
        assert {:ok, listed} = tool(ctx, "list_changes", args)
        assert listed == api_get(ctx, changes_path(ctx, "?" <> URI.encode_query(args)))
        assert listed["data"] |> Enum.map(& &1["change_id"]) |> Enum.sort() == ids
      end

      args = %{"limit" => 2, "sort" => "rank"}
      assert {:ok, %{"data" => [_, _], "next_cursor" => cursor}} = tool(ctx, "list_changes", args)

      assert {:ok, %{"data" => [_], "next_cursor" => nil}} =
               tool(ctx, "list_changes", Map.put(args, "cursor", cursor))
    end

    test "refuses a filter it does not have or cannot read, naming it", ctx do
      waiting!(ctx, "a-change")

      for {args, name} <- [
            {%{"status" => "ready_for_human"}, "status"},
            {%{"_meta" => %{"progressToken" => 1}}, "_meta"},
            {%{"state" => "waiting"}, "state"},
            {%{"tag" => "nope"}, "tag"},
            {%{"cursor" => "garbage"}, "cursor"},
            {%{"assignee" => "a" <> <<0>>}, "assignee"}
          ] do
        assert {:error, message} = tool(ctx, "list_changes", args)
        assert message =~ name
      end
    end
  end

  describe "get_change" do
    test "returns what the route returns to a private key, or one of its files", ctx do
      waiting!(ctx, "a-change")
      create_cr(ctx.api, ctx.slug)

      assert {:ok, shown} = tool(ctx, "get_change", %{"change_id" => "a-change"})
      assert shown == api_get(ctx, changes_path(ctx, "/a-change"))
      assert length(shown["data"]["files"]) == 2

      args = %{"change_id" => "a-change", "file" => "qa-scenarios.md"}
      assert {:ok, one} = tool(ctx, "get_change", args)
      assert one["data"]["files"] == [%{"path" => "qa-scenarios.md", "text" => qa_md("a-change")}]
      assert Map.delete(one["data"], "files") == Map.delete(shown["data"], "files")
    end

    test "names what it cannot find and an argument it does not take", ctx do
      waiting!(ctx, "a-change")
      args = %{"change_id" => "a-change"}

      assert {:error, message} = tool(ctx, "get_change", Map.put(args, "file", "missing.md"))
      assert message =~ "missing.md"
      assert message =~ "change.md, qa-scenarios.md"

      assert {:error, message} = tool(ctx, "get_change", Map.put(args, "version", 1))
      assert message =~ "version"

      assert {:error, message} = tool(ctx, "get_change", %{"change_id" => "nope"})
      assert message =~ "nope"
      assert message =~ "list_changes"

      ctx.api
      |> post_json(changes_path(ctx), %{"id" => "empty", "title" => "Empty"})
      |> json_response(201)

      assert {:ok, %{"data" => %{"files" => [], "version" => nil}}} =
               tool(ctx, "get_change", %{"change_id" => "empty"})

      assert {:error, message} =
               tool(ctx, "get_change", %{"change_id" => "empty", "file" => "change.md"})

      assert message =~ "no version"
    end

    test "a change too large for one message is read file by file", ctx do
      specs =
        for n <- 1..8, into: %{}, do: {"specs/cap-#{n}/spec.md", String.duplicate("a", 190_000)}

      push_change!(ctx, "large", Map.put(specs, "change.md", change_md("large")))

      assert {:error, message} = tool(ctx, "get_change", %{"change_id" => "large"})
      assert message =~ "file"
      for path <- ["change.md" | Map.keys(specs)], do: assert(message =~ path)

      for {path, text} <- %{
            "change.md" => change_md("large"),
            "specs/cap-3/spec.md" => specs["specs/cap-3/spec.md"]
          } do
        assert {:ok, %{"data" => %{"files" => [%{"path" => ^path, "text" => ^text}]}}} =
                 tool(ctx, "get_change", %{"change_id" => "large", "file" => path})
      end

      push_change!(ctx, "huge", %{
        "change.md" => change_md("huge"),
        "specs/cap/spec.md" => String.duplicate("b", 900_000)
      })

      assert {:error, message} =
               tool(ctx, "get_change", %{"change_id" => "huge", "file" => "specs/cap/spec.md"})

      assert message =~ "MCP cannot return"
      assert message =~ "/api/v1/projects/#{ctx.slug}/changes/huge"
      refute message =~ "bbbb"
    end
  end

  describe "move_change" do
    test "approves the latest version as the member, and credits the scenario set", ctx do
      waiting!(ctx, "a-change")
      before = change!(ctx, "a-change")
      move = %{"change_id" => "a-change", "to" => "ready_for_agent", "version" => 1}

      assert {:error, "version_conflict: " <> detail} =
               tool(ctx, "move_change", %{move | "version" => 2})

      assert detail =~ "review version 1"

      assert {:error, message} = tool(ctx, "move_change", Map.put(move, "dry_run", true))
      assert message =~ "dry_run"

      assert {:error, message} = tool(ctx, "move_change", Map.delete(move, "version"))
      assert message =~ "version"

      assert {:error, message} = tool(ctx, "move_change", Map.put(move, "note", "a" <> <<0>>))
      assert message =~ "note"

      assert change!(ctx, "a-change") == before

      assert {:ok, %{"data" => moved}} = tool(ctx, "move_change", Map.put(move, "note", "Go"))

      assert moved == %{
               "change_id" => "a-change",
               "title" => "a-change",
               "state" => "ready_for_agent",
               "approved_version" => 1
             }

      assert %{
               "to" => "ready_for_agent",
               "version" => 1,
               "note" => "Go",
               "key_id" => nil,
               "member" => %{"user_id" => mover}
             } = hd(moves!(ctx, "a-change"))

      assert mover == ctx.bot.id
      assert List.last(events_of(ctx, "change_state_changed"))["actor"] == actor(ctx)

      # The change request's scenario set takes the approval made over MCP.
      number = create_cr(ctx.api, ctx.slug, %{"change_id" => "a-change"})["number"]
      content = qa_md("a-change")
      [_before, section] = String.split(content, "## Scenarios\n\n", parts: 2)
      digest = :sha256 |> :crypto.hash(section) |> Base.encode16(case: :lower)

      uploaded =
        ctx.api
        |> post_json(cr_path(ctx.slug, number, "/scenario-sets"), %{
          "content" => content,
          "sections" => [%{"id" => "1", "sha256" => digest}],
          "approval" => "change"
        })
        |> json_response(201)

      assert uploaded["data"]["change_approval"]["recorded"] == true
      assert [approved] = events_of(ctx, "scenario_set_approved")
      assert %{"via" => "change", "change_version" => 1} = approved["data"]
      assert approved["actor"]["user_id"] == ctx.bot.id
    end

    test "keeps the orchestrator to its limit and lets it send back and abandon", ctx do
      waiting!(ctx, "one-way", "one_way")
      moves = moves!(ctx, "one-way")
      events = events_of(ctx, "change_state_changed")
      move = %{"change_id" => "one-way", "to" => "ready_for_agent", "version" => 1}

      assert {:error, "orchestrator_forbidden: " <> detail} = tool(ctx, "move_change", move)
      assert detail =~ "orchestrator.approve_changes"
      assert change!(ctx, "one-way")["state"] == "ready_for_human"
      assert moves!(ctx, "one-way") == moves
      assert events_of(ctx, "change_state_changed") == events

      for to <- ~w(backlog abandoned) do
        assert {:ok, %{"data" => %{"state" => ^to}}} =
                 tool(ctx, "move_change", %{"change_id" => "one-way", "to" => to})

        assert %{"to" => ^to, "key_id" => nil, "member" => %{"user_id" => mover}} =
                 hd(moves!(ctx, "one-way"))

        assert mover == ctx.bot.id
      end
    end

    test "a version that fails validation is refused with its errors", ctx do
      push_change!(ctx, "broken", %{
        "change.md" => change_md("broken", "size: enormous\n"),
        "qa-scenarios.md" => qa_md("broken")
      })

      [%{"message" => problem} | _] = change!(ctx, "broken")["validation"]["errors"]

      assert {:error, "change_invalid: " <> detail} =
               tool(ctx, "move_change", %{"change_id" => "broken", "to" => "ready_for_human"})

      assert detail =~ problem |> Jason.encode!() |> String.trim("\"")
      assert change!(ctx, "broken")["state"] == "backlog"
    end

    test "a call whose arguments could not be checked is not blamed on them", ctx do
      limits = Application.get_env(:arbor_mcp, :json_schema, [])
      on_exit(fn -> Application.put_env(:arbor_mcp, :json_schema, limits) end)
      # Arbor gives up on arguments over its size limit as it does at its time limit.
      Application.put_env(:arbor_mcp, :json_schema, max_instance_bytes: 1)

      assert {:error, message} = tool(ctx, "list_changes", %{})
      assert message =~ "arguments could not be checked"
      assert message =~ "Nothing was done. Send the same call again."
      refute message =~ "Correct it"
    end

    test "every other refusal carries the API's code and names what is at fault", ctx do
      waiting!(ctx, "a-change")
      move = &tool(ctx, "move_change", Map.put(&1, "change_id", "a-change"))

      assert {:error, "state_derived: " <> _} = move.(%{"to" => "done"})
      assert {:error, "transition_not_allowed: " <> _} = move.(%{"to" => "in_progress"})
      assert {:error, message} = move.(%{"to" => "shipped"})
      assert message =~ "to must be one of backlog, ready_for_human, ready_for_agent,"

      assert {:error, message} =
               tool(ctx, "move_change", %{"change_id" => "nope", "to" => "backlog"})

      assert message =~ "nope"

      orchestrator = %{"orchestrator" => %{"user_id" => ctx.bot.id}}
      scenarios = %{"scenarios" => %{"approver" => "admin"}}
      policy!(ctx.api, ctx.slug, Map.merge(orchestrator, scenarios), 1)

      assert {:error, "approver_forbidden: " <> detail} =
               move.(%{"to" => "ready_for_agent", "version" => 1})

      assert detail =~ "scenarios.approver"
      policy!(ctx.api, ctx.slug, orchestrator, 2)

      assert {:ok, _} = move.(%{"to" => "ready_for_agent", "version" => 1})
      %{"number" => number} = create_cr(ctx.api, ctx.slug, %{"change_id" => "a-change"})

      assert {:error, "change_request_active: " <> detail} = move.(%{"to" => "abandoned"})
      assert detail =~ "##{number}"
    end
  end

  describe "questions" do
    setup ctx do
      waiting!(ctx, "a-change")

      ctx.api
      |> post_json(changes_path(ctx, "/a-change/state"), %{
        "to" => "ready_for_agent",
        "version" => 1
      })
      |> json_response(200)

      number = create_cr(ctx.api, ctx.slug, %{"change_id" => "a-change"})["number"]

      %{
        number: number,
        ordinary: ask!(ctx, number, "Keep v1?", "ordinary"),
        risky: ask!(ctx, number, "Drop the column?", "risky")
      }
    end

    test "the orchestrator lists the open ones and answers within its limit", ctx do
      cr = %{"number" => ctx.number}
      assert {:ok, all} = tool(ctx, "list_questions", cr)
      assert all == questions!(ctx, ctx.number)
      assert {:ok, ^all} = tool(ctx, "list_questions", Map.put(cr, "state", "open"))
      assert length(all["data"]) == 2

      args = Map.merge(cr, %{"question_id" => ctx.ordinary["id"], "answer" => "Yes"})
      assert {:ok, %{"data" => answered} = first} = tool(ctx, "answer_question", args)

      assert %{
               "state" => "answered",
               "answer" => %{
                 "answer" => "Yes",
                 "note" => nil,
                 "by_orchestrator" => true,
                 "answered_by" => %{"user_id" => by, "key_id" => nil}
               }
             } = answered

      assert by == ctx.bot.id
      assert {:ok, ^first} = tool(ctx, "answer_question", args)
      assert {:ok, ^first} = tool(ctx, "answer_question", Map.put(args, "note", nil))

      assert {:error, "already_answered: " <> _} =
               tool(ctx, "answer_question", %{args | "answer" => "No"})

      risky = %{args | "question_id" => ctx.risky["id"]}

      assert {:error, "orchestrator_forbidden: " <> detail} = tool(ctx, "answer_question", risky)
      assert detail =~ "orchestrator.answer_questions"

      assert {:ok, %{"data" => [open]}} =
               tool(ctx, "list_questions", Map.put(cr, "state", "open"))

      assert open == ctx.risky

      assert {:ok, %{"data" => [^answered]}} =
               tool(ctx, "list_questions", Map.put(cr, "state", "answered"))

      assert [event] = events_of(ctx, "question_answered")
      assert event["actor"] == actor(ctx)
    end

    test "a refused answer names the input at fault and stores nothing", ctx do
      args = %{"number" => ctx.number, "question_id" => ctx.risky["id"], "answer" => "Yes"}

      for {changed, name} <- [
            {%{"note" => "a" <> <<0>>}, "note"},
            {%{"answer" => "a" <> <<0>>}, "answer"},
            {%{"answer" => " "}, "answer"},
            {%{"note" => ""}, "note"},
            {%{"notes" => "a"}, "notes"},
            {%{"question_id" => "nope"}, "question_id"},
            {%{"number" => 99}, "99"}
          ] do
        assert {:error, message} = tool(ctx, "answer_question", Map.merge(args, changed))
        assert message =~ name
      end

      assert questions!(ctx, ctx.number)["data"] == [ctx.ordinary, ctx.risky]
      assert events_of(ctx, "question_answered") == []

      assert {:error, message} =
               tool(ctx, "list_questions", %{"number" => ctx.number, "status" => "open"})

      assert message =~ "status"
    end

    test "a list too large for one message says how to read it", ctx do
      text = String.duplicate("é", 4_990)

      for n <- 1..60, do: ask!(ctx, ctx.number, "#{n} #{text}", "ordinary")

      cr = %{"number" => ctx.number}
      assert {:error, message} = tool(ctx, "list_questions", cr)
      assert message =~ "state"
      assert message =~ "open"

      assert {:error, message} = tool(ctx, "list_questions", Map.put(cr, "state", "open"))
      assert message =~ "dashboard"
      assert message =~ "API"
    end
  end

  describe "approve_merge" do
    test "records the orchestrator's one yes, and nobody else's", ctx do
      waiting!(ctx, "a-change")
      move = %{"change_id" => "a-change", "to" => "ready_for_agent", "version" => 1}
      {:ok, _moved} = tool(ctx, "move_change", move)
      number = create_cr(ctx.api, ctx.slug, %{"change_id" => "a-change"})["number"]
      cr = %{"number" => number}

      owner = %{ctx.bot_mcp | token: access_token(ctx.user, ctx.account, scope: "mcp:decide")}

      assert {:error, "not_orchestrator: " <> detail} =
               call_tool(owner, "approve_merge", Map.put(cr, "project", ctx.slug))

      assert detail =~ "orchestrator.user_id"

      for {args, name} <- [
            {%{"note" => "a" <> <<0>>}, "note"},
            {%{"note" => " "}, "note"},
            {%{"head" => sha(1)}, "head"}
          ] do
        assert {:error, message} = tool(ctx, "approve_merge", Map.merge(cr, args))
        assert message =~ name
      end

      assert approval!(ctx, number) == nil

      assert {:ok, %{"data" => approval} = first} =
               tool(ctx, "approve_merge", Map.put(cr, "note", "Ship it"))

      assert %{"note" => "Ship it", "approved_by" => %{"user_id" => by, "key_id" => nil}} =
               approval

      assert by == ctx.bot.id
      assert {:ok, ^first} = tool(ctx, "approve_merge", cr)
      assert approval!(ctx, number) == approval
      assert [event] = events_of(ctx, "merge_approved")
      assert event["actor"] == actor(ctx)
    end

    test "is refused beyond the orchestrator's merge limit", ctx do
      number = create_cr(ctx.api, ctx.slug)["number"]

      assert {:error, "orchestrator_forbidden: " <> detail} =
               tool(ctx, "approve_merge", %{"number" => number})

      assert detail =~ "orchestrator.merge"
      assert approval!(ctx, number) == nil
    end
  end

  test "a value outside the input schema is refused with the values it may have", ctx do
    change = %{"change_id" => "a-change"}
    cr = %{"number" => 1}

    for {tool, args, allowed} <- [
          {"list_changes", %{"sort" => "x"}, "sort must be one of updated, rank, priority."},
          {"list_changes", %{"limit" => 0}, "limit must be a whole number from 1 to 200."},
          {"get_change", %{change | "change_id" => 1}, "change_id must be text."},
          {"move_change", Map.merge(change, %{"to" => "backlog", "version" => 0}),
           "version must be a whole number of at least 1."},
          {"list_questions", Map.put(cr, "state", "x"), "state must be one of open, answered."},
          {"answer_question",
           Map.merge(cr, %{"question_id" => "x", "answer" => "a", "note" => 1}),
           "note must be text or null."},
          {"approve_merge", %{"number" => 0}, "number must be a whole number of at least 1."}
        ] do
      assert {:error, message} = tool(ctx, tool, args)
      assert message =~ allowed
      # Only the arguments at fault.
      refute message =~ "project must"
    end
  end

  test "a closed or merged change request takes no decision, not even a repeated one", ctx do
    limits = %{"user_id" => ctx.bot.id, "merge" => "any"}
    policy!(ctx.api, ctx.slug, %{"orchestrator" => limits}, 1)
    closed = create_cr(ctx.api, ctx.slug)["number"]
    merged = mergeable!(ctx.api, ctx.slug, sha(1))

    decided =
      for number <- [closed, merged] do
        id = ask!(ctx, number, "Keep v1?", "ordinary")["id"]
        answer = %{"number" => number, "question_id" => id, "answer" => "Yes"}
        assert {:ok, _} = tool(ctx, "answer_question", answer)
        assert {:ok, _} = tool(ctx, "approve_merge", %{"number" => number})
        answer
      end

    ctx.api |> post(cr_path(ctx.slug, closed, "/close")) |> json_response(200)
    ctx.api |> merged(ctx.slug, merged, sha(9)) |> json_response(200)

    for {answer, state} <- Enum.zip(decided, ~w(closed merged)) do
      assert {:error, message} = tool(ctx, "answer_question", answer)
      assert message =~ state
      assert {:error, message} = tool(ctx, "approve_merge", Map.take(answer, ["number"]))
      assert message =~ state
      assert api_get(ctx, cr_path(ctx.slug, answer["number"]))["data"]["state"] == state

      assert {:ok, %{"data" => [_answered]}} =
               tool(ctx, "list_questions", Map.take(answer, ["number"]))
    end
  end
end
