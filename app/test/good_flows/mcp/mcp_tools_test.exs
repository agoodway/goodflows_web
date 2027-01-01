defmodule GoodFlows.MCPToolsTest do
  use GoodFlows.MCPCase, async: false

  import ExUnit.CaptureLog

  import GoodFlows.ChangeRequestFixtures,
    only: [create_cr: 2, create_cr: 3, cr_path: 2, cr_path: 3, crs_path: 1, sha: 1]

  import GoodFlows.CodeReviewFixtures, only: [code_review: 2, code_review!: 4, finding: 2]
  import GoodFlows.MergeFixtures, only: [retarget: 4]

  import GoodFlows.ReviewFixtures,
    only: [
      answer: 5,
      events: 2,
      facts!: 4,
      claims!: 5,
      item!: 2,
      packet: 3,
      policy!: 3,
      policy!: 4
    ]

  import GoodFlows.SpryFixtures, only: [project_fixture: 1]
  import GoodFlows.WorkflowRunFixtures, only: [stored_run: 3]

  alias GoodFlows.Accounts
  alias GoodFlowsWeb.ConnCase

  setup :setup_mcp_account

  setup %{user: user, account: account} do
    project = project_fixture(account)
    {key, sk} = api_key_fixture(Accounts.get_account_user(user, account), %{type: :private})
    %{project: project, api: ConnCase.api_conn(sk), api_key: key}
  end

  defp api_data(api, path), do: api |> get(path) |> json_response(200)

  test "tools/list advertises the read and write tools", %{mcp: mcp} do
    tools = json_response(mcp_post(mcp, "tools/list", %{}), 200)["result"]["tools"]

    assert tools |> Enum.map(& &1["name"]) |> Enum.sort() ==
             ~w(answer_question answer_review_item approve_merge close_change_request
                complete_review_task delete_webhook get_change get_change_request get_ci_health
                get_code_review get_review get_review_policy get_verify_run get_workflow_run
                list_change_requests list_changes list_code_reviews list_projects list_questions
                list_review_tasks list_run_tests list_webhooks list_workflow_runs move_change
                ready_change_request register_webhook reopen_change_request set_review_policy)
  end

  describe "code reviews" do
    setup %{user: user, account: account, project: project, api: api} do
      %{"number" => number} = create_cr(api, project.slug)

      review =
        code_review(sha(1), %{
          "reviewer" => %{"name" => "gs-review", "model" => "m"},
          "findings" => [finding("blocker", %{"path" => "lib/a.ex", "line" => 2})]
        })

      code_review!(api, project.slug, number, review)

      %{
        reader: %{account: account, token: access_token(user, account, scope: "mcp:read")},
        cr: %{"project" => project.slug, "number" => number},
        review_id: review["review_id"]
      }
    end

    test "a read-only client reads what the private key reads", %{api: api, reader: mcp} = ctx do
      path = cr_path(ctx.project.slug, ctx.cr["number"], "/code-reviews")
      assert call_tool(mcp, "list_code_reviews", ctx.cr) == {:ok, api_data(api, path)}

      args = Map.put(ctx.cr, "review_id", ctx.review_id)

      assert call_tool(mcp, "get_code_review", args) ==
               {:ok, api_data(api, path <> "/" <> ctx.review_id)}
    end

    # Quotes are the worst case: each is escaped twice in the tool's text.
    test "a review of the largest size is read whole", %{api: api, reader: mcp} = ctx do
      report = String.duplicate(~s("), 1_048_000)
      review = code_review(sha(2), %{"report" => report})
      code_review!(api, ctx.project.slug, ctx.cr["number"], review)
      args = Map.put(ctx.cr, "review_id", review["review_id"])
      assert {:ok, %{"data" => read}} = call_tool(mcp, "get_code_review", args)
      assert read["report"] == report
    end

    test "reading a review at :debug logs none of its content", %{api: api, reader: mcp} = ctx do
      review = code_review(sha(2), %{"report" => "MARKERreport"})
      code_review!(api, ctx.project.slug, ctx.cr["number"], review)
      args = Map.put(ctx.cr, "review_id", review["review_id"])
      previous = Logger.level()
      Logger.configure(level: :debug)
      on_exit(fn -> Logger.configure(level: previous) end)

      log =
        capture_log([level: :debug], fn ->
          assert {:ok, %{"data" => %{"report" => "MARKERreport"}}} =
                   call_tool(mcp, "get_code_review", args)
        end)

      assert log =~ "code_reviews"
      refute log =~ "MARKER"
    end

    test "both tools are marked read-only", %{reader: mcp} do
      tools = json_response(mcp_post(mcp, "tools/list", %{}), 200)["result"]["tools"]

      for name <- ~w(list_code_reviews get_code_review) do
        tool = Enum.find(tools, &(&1["name"] == name))
        assert tool["annotations"]["readOnlyHint"] == true
      end
    end

    test "a write-only token is refused", %{user: user, account: account} = ctx do
      mcp = %{account: account, token: access_token(user, account, scope: "mcp:write")}
      args = %{"name" => "list_code_reviews", "arguments" => ctx.cr}
      headers = [{"mcp-name", "list_code_reviews"}]
      assert json_response(mcp_post(mcp, "tools/call", args, headers), 403)
    end

    test "an unknown review or another account's change request is not found", ctx do
      args = Map.put(ctx.cr, "review_id", Ecto.UUID.generate())
      assert {:error, message} = call_tool(ctx.reader, "get_code_review", args)
      assert message =~ "list_code_reviews"
      refute message =~ args["review_id"]

      stranger = user_fixture()
      other = account_fixture()
      account_user_fixture(other, stranger, :owner)
      mcp = %{account: other, token: access_token(stranger, other)}
      assert {:error, _message} = call_tool(mcp, "list_code_reviews", ctx.cr)
    end
  end

  describe "write tools" do
    setup %{project: project, api: api} do
      %{"number" => number} = create_cr(api, project.slug)
      head = sha(7)
      facts!(api, project.slug, number, head)

      question = %{
        "id" => "1",
        "text" => "Per IP or per key?",
        "options" => ["Per IP", "Per key"],
        "recommendation" => "Per key"
      }

      claims!(api, project.slug, number, head, %{"questions" => [question]})
      %{number: number, head: head}
    end

    test "an answer is the signed-in member's, on the mcp channel, and its task can be done", %{
      mcp: mcp,
      user: user,
      project: project,
      api: api,
      number: number,
      head: head
    } do
      item = api |> packet(project.slug, number) |> item!("question")
      cr = %{"project" => project.slug, "number" => number}

      assert {:ok, %{"data" => answer}} =
               call_tool(
                 mcp,
                 "answer_review_item",
                 Map.merge(cr, %{
                   "item_id" => item["id"],
                   "answer" => "request_change",
                   "head" => head,
                   "note" => "Limit per key"
                 })
               )

      assert %{"channel" => "mcp", "answered_by" => %{"user_id" => user_id, "key_id" => nil}} =
               answer

      assert user_id == user.id
      assert item!(packet(api, project.slug, number), "question")["answer"]["id"] == answer["id"]

      assert {:ok, %{"data" => [%{"id" => task_id, "state" => "open"}]}} =
               call_tool(mcp, "list_review_tasks", cr)

      assert {:ok, %{"data" => %{"state" => "done", "done_by" => %{"user_id" => done_by}}}} =
               call_tool(mcp, "complete_review_task", Map.put(cr, "task_id", task_id))

      assert done_by == user.id
      assert {:ok, %{"data" => []}} = call_tool(mcp, "list_review_tasks", cr)
    end

    test "a task completed through MCP is the member's on mcp; a key's retarget is cli", %{
      mcp: mcp,
      user: user,
      project: project,
      api: api,
      api_key: api_key,
      number: number,
      head: head
    } do
      item = api |> packet(project.slug, number) |> item!("question")
      cr = %{"project" => project.slug, "number" => number}

      body = %{"head" => head, "answer" => "request_change", "note" => "Limit per key"}
      _ = api |> answer(project.slug, number, item["id"], body) |> json_response(201)
      {:ok, %{"data" => [%{"id" => task_id}]}} = call_tool(mcp, "list_review_tasks", cr)
      {:ok, _done} = call_tool(mcp, "complete_review_task", Map.put(cr, "task_id", task_id))
      _ = api |> retarget(project.slug, number, "release/2") |> json_response(200)

      feed = events(api, project.slug)["data"]
      [completed] = Enum.filter(feed, &(&1["type"] == "task_completed"))
      [retargeted] = Enum.filter(feed, &(&1["type"] == "cr_retargeted"))

      assert completed["actor"] == %{"user_id" => user.id, "key_id" => nil, "channel" => "mcp"}

      assert retargeted["actor"] == %{
               "user_id" => user.id,
               "key_id" => api_key.id,
               "channel" => "cli"
             }
    end

    test "an answer at a stale head is refused and names the current head", %{
      mcp: mcp,
      project: project,
      api: api,
      number: number,
      head: head
    } do
      item = api |> packet(project.slug, number) |> item!("question")

      assert {:error, message} =
               call_tool(mcp, "answer_review_item", %{
                 "project" => project.slug,
                 "number" => number,
                 "item_id" => item["id"],
                 "answer" => "choose",
                 "option" => "Per key",
                 "head" => sha(8)
               })

      assert message =~ head
      assert item!(packet(api, project.slug, number), "question")["answer"] == nil
    end

    test "an item the orchestrator's limit refuses is not answered", ctx do
      bot = user_fixture()
      account_user_fixture(ctx.account, bot, :member)
      mcp = %{ctx.mcp | token: access_token(bot, ctx.account)}
      slug = ctx.project.slug
      policy!(ctx.api, slug, %{"orchestrator" => %{"user_id" => bot.id}})
      item = ctx.api |> packet(slug, ctx.number) |> item!("question")

      args = %{
        "project" => slug,
        "number" => ctx.number,
        "item_id" => item["id"],
        "answer" => "choose",
        "option" => "Per key",
        "head" => ctx.head
      }

      assert {:error, "orchestrator_forbidden: " <> detail} =
               call_tool(mcp, "answer_review_item", args)

      assert detail =~ "orchestrator.answer_reviews is ordinary"
      assert item!(packet(ctx.api, slug, ctx.number), "question")["answer"] == nil

      limits = %{"user_id" => bot.id, "answer_reviews" => "any"}
      policy!(ctx.api, slug, %{"orchestrator" => limits}, 1)
      assert {:ok, %{"data" => _}} = call_tool(mcp, "answer_review_item", args)
    end

    test "ready, close and reopen move the change request as the signed-in member", %{
      mcp: mcp,
      user: user,
      project: project,
      api: api,
      number: number
    } do
      cr = %{"project" => project.slug, "number" => number}

      assert {:ok, %{"data" => %{"state" => "open"}}} = call_tool(mcp, "ready_change_request", cr)
      assert {:ok, %{"data" => closed}} = call_tool(mcp, "close_change_request", cr)

      assert closed["state"] == "closed"
      assert closed == api_data(api, cr_path(project.slug, number))["data"]

      assert [
               %{"to_state" => "open", "user_id" => id},
               %{"to_state" => "closed", "user_id" => id}
             ] =
               Enum.take(closed["history"], -2)

      assert id == user.id

      assert {:error, "The change request's state does not allow this move."} =
               call_tool(mcp, "ready_change_request", cr)

      assert {:ok, %{"data" => %{"state" => "open", "history" => history}}} =
               call_tool(mcp, "reopen_change_request", cr)

      assert %{"from_state" => "closed", "to_state" => "open", "user_id" => ^id} =
               List.last(history)
    end
  end

  test "reopen_change_request refuses a change request whose change is not approved", %{
    mcp: mcp,
    project: project,
    api: api,
    api_key: api_key
  } do
    GoodFlows.StoredChangeFixtures.store_change!(project, api_key, "close-me",
      state: "ready_for_agent",
      approved: true
    )

    %{"number" => number} = create_cr(api, project.slug, %{"change_id" => "close-me"})
    api |> post(cr_path(project.slug, number, "/close")) |> json_response(200)

    GoodFlows.Repo.update_all(GoodFlows.StoredChanges.Change, set: [state: "backlog"])

    cr = %{"project" => project.slug, "number" => number}
    assert {:error, message} = call_tool(mcp, "reopen_change_request", cr)
    assert message =~ "change_not_approved"
    assert message =~ "backlog"
    assert api_data(api, cr_path(project.slug, number))["data"]["state"] == "closed"
  end

  test "change request tools return what the API returns to a private key", %{
    mcp: mcp,
    project: project,
    api: api
  } do
    %{"number" => number} = create_cr(api, project.slug)
    create_cr(api, project.slug, %{"title" => "Second", "source_branch" => "feat/b"})

    assert {:ok, list} = call_tool(mcp, "list_change_requests", %{"project" => project.slug})
    assert list == api_data(api, crs_path(project.slug))
    assert length(list["data"]) == 2

    assert {:ok, %{"data" => [%{"number" => 2}], "next_cursor" => cursor}} =
             call_tool(mcp, "list_change_requests", %{"project" => project.slug, "limit" => 1})

    assert {:ok, %{"data" => [%{"number" => 1}], "next_cursor" => nil}} =
             call_tool(mcp, "list_change_requests", %{
               "project" => project.slug,
               "limit" => 1,
               "cursor" => cursor
             })

    assert {:ok, shown} =
             call_tool(mcp, "get_change_request", %{"project" => project.slug, "number" => number})

    assert shown == api_data(api, cr_path(project.slug, number))
  end

  test "workflow run tools return what the API returns", %{
    mcp: mcp,
    account: account,
    project: project,
    api: api
  } do
    stored_run(account, project, %{})

    assert {:ok, list} = call_tool(mcp, "list_workflow_runs", %{"project" => project.slug})
    assert list == api_data(api, "/api/v1/projects/#{project.slug}/workflow-runs")
    assert [_run] = list["data"]
  end

  test "list_workflow_runs filters by scope like the API", %{
    mcp: mcp,
    account: account,
    project: project,
    api: api
  } do
    stored_run(account, project, %{})
    stored_run(account, project, %{execution_scope: "retry", config_mode: "base_only"})
    path = "/api/v1/projects/#{project.slug}/workflow-runs"

    for scope <- ~w(retry unreported) do
      assert {:ok, list} =
               call_tool(mcp, "list_workflow_runs", %{"project" => project.slug, "scope" => scope})

      assert list == api_data(api, path <> "?scope=" <> scope)
      assert [run] = list["data"]
      assert run["scope"] == if(scope == "retry", do: "retry")
      assert %{"state" => _state, "detail" => _detail} = run["eligibility"]
    end

    assert {:error, "Invalid arguments" <> _} =
             call_tool(mcp, "list_workflow_runs", %{"project" => project.slug, "scope" => "nope"})
  end

  test "unknown projects, numbers and bad filters are tool errors", %{mcp: mcp, project: project} do
    assert {:error, "The account has no project" <> _} =
             call_tool(mcp, "list_change_requests", %{"project" => "no-such-project"})

    assert {:error, "Not found" <> _} =
             call_tool(mcp, "get_change_request", %{"project" => project.slug, "number" => 99})

    assert {:error, "Not found" <> _} =
             call_tool(mcp, "get_workflow_run", %{
               "project" => project.slug,
               "run_id" => Ecto.UUID.generate()
             })

    assert {:error, "Invalid arguments" <> _} =
             call_tool(mcp, "list_change_requests", %{
               "project" => project.slug,
               "cursor" => "garbage"
             })
  end
end
