defmodule GoodFlowsWeb.MCP.Tools do
  @moduledoc """
  The MCP tools of an account's endpoint. Every tool reads the account from
  the request's `GoodFlows.MCP.Scope`; tool inputs never name an account.

  Results reuse the `/api/v1` JSON views unredacted (the caller is a member
  signed in through OAuth, not a public key), so a tool returns the same
  `data` the matching API route does.

  Write tools act as the signed-in member on the `mcp` channel
  (`GoodFlows.Review.mcp_actor/1`): answers, completed tasks and state
  changes record that membership and no API key. They refuse an archived
  project with a tool error before looking anything up under it;
  `list_projects` lists only active projects, and the read tools answer
  for archived ones too.

  The tools for stored changes, builders' questions and merge approvals
  (`list_changes`, `get_change`, `move_change`, `list_questions`,
  `answer_question` and `approve_merge`) refuse an argument they do not
  define, naming it: a misspelled filter or note must not be lost.
  `set_review_policy` refuses one too, and the others ignore it. The six
  tools' refusals start with the API's error code where
  it has one, and name the values an argument takes when one is outside the
  input schema (`GoodFlows.MCP.Result`).

  A service identity acts under one grant (`GoodFlows.MCP.Scope` `service`).
  `list_projects` lists only the live projects of that grant it may read,
  and every tool on a project checks that project's own entry for the
  tool's scope: a project outside the grant answers as an unknown one, and
  `set_review_policy` is never allowed.
  """

  use Arbor.MCP.Server.Handler
  use Arbor.MCP.Server.DSL

  @before_compile GoodFlows.MCP.Result
  @explained_tools ~w(list_changes get_change move_change list_questions answer_question approve_merge)

  alias GoodFlows.{
    Accounts,
    ChangeRequests,
    CiHealth,
    CodeReviews,
    OrchestratorDecisions,
    Projects,
    Review,
    ReviewPolicies,
    StoredChanges,
    VerifyRuns,
    WorkflowRuns
  }

  alias GoodFlows.Accounts.AccountUser
  alias GoodFlows.MCP.{Authorization, CurrentTool, Result, Scope}
  alias GoodFlows.Projects.Project
  alias GoodFlows.ReviewPolicies.Orchestrator
  alias GoodFlows.ServiceAccounts.Access
  alias GoodFlows.ServiceWebhooks
  alias GoodFlows.StorageErrors
  alias GoodFlows.TestReports.RunTests

  alias GoodFlowsWeb.Api.V1.{
    ChangeRequestJSON,
    CiHealthJSON,
    CodeReviewJSON,
    MergeApprovalJSON,
    ProjectJSON,
    QuestionJSON,
    ReviewJSON,
    ReviewPolicyJSON,
    StoredChangeJSON,
    VerifyRunJSON,
    WebhookJSON,
    WorkflowRunJSON
  }

  alias GoodFlowsWeb.Api.V1.ReviewPolicyController
  alias GoodFlowsWeb.{ChangesetJSON, FallbackController}
  alias GoodFlowsWeb.Plugs.JsonBody

  @policy_arguments ~w(project previous_version policy note)

  tool "list_projects", "List the account's active projects" do
    annotations(readOnlyHint: true)

    run(fn _args, state ->
      result =
        with_account(fn account ->
          ProjectJSON.index(%{
            projects: listed_projects(account),
            current_account: account
          })
        end)

      {:ok, result, state}
    end)
  end

  tool "list_change_requests", "List a project's change requests, newest first" do
    annotations(readOnlyHint: true)
    param(:project, :string, required: true, description: "Project slug from list_projects")
    param(:state, :string, enum: ["draft", "open", "merged", "closed"])
    param(:source_branch, :string)
    param(:limit, :integer, minimum: 1, maximum: 200, description: "Page size, default 50")
    param(:cursor, :string, description: "next_cursor from the previous page")

    run(fn args, state ->
      result =
        with_project(args, fn account, project ->
          with {:ok, page} <-
                 ChangeRequests.list(project, page_params(args, ~w(state source_branch))) do
            {:ok,
             ChangeRequestJSON.index(%{
               change_requests: page.change_requests,
               next_cursor: page.next_cursor,
               current_account: account,
               project: project,
               redact?: false
             })}
          end
        end)

      {:ok, result, state}
    end)
  end

  tool "get_change_request",
       "Show a change request with its description, verdict and state history" do
    annotations(readOnlyHint: true)
    param(:project, :string, required: true, description: "Project slug from list_projects")
    param(:number, :integer, required: true, minimum: 1)

    run(fn args, state ->
      result =
        with_change_request(args, fn account, project, change_request ->
          {:ok,
           ChangeRequestJSON.show(%{
             loaded: ChangeRequests.load(change_request),
             current_account: account,
             project: project,
             redact?: false
           })}
        end)

      {:ok, result, state}
    end)
  end

  tool "get_review", "Show a change request's review packet at its current head" do
    annotations(readOnlyHint: true)
    param(:project, :string, required: true, description: "Project slug from list_projects")
    param(:number, :integer, required: true, minimum: 1)

    run(fn args, state ->
      result =
        with_change_request(args, fn _account, _project, change_request ->
          {:ok, ReviewJSON.packet(%{packet: Review.packet(change_request)})}
        end)

      {:ok, result, state}
    end)
  end

  tool "list_code_reviews",
       "List a change request's code reviews, newest first, with outcome and finding counts" do
    annotations(readOnlyHint: true)
    param(:project, :string, required: true, description: "Project slug from list_projects")
    param(:number, :integer, required: true, minimum: 1)

    run(fn args, state ->
      result =
        with_change_request(args, fn _account, _project, change_request ->
          reviews = CodeReviews.list(change_request)
          {:ok, CodeReviewJSON.index(%{reviews: reviews, redact?: false})}
        end)

      {:ok, result, state}
    end)
  end

  tool "get_code_review", "Show a code review with its findings and full report" do
    annotations(readOnlyHint: true)
    param(:project, :string, required: true, description: "Project slug from list_projects")
    param(:number, :integer, required: true, minimum: 1)
    param(:review_id, :string, required: true, description: "review_id from list_code_reviews")

    run(fn args, state ->
      result =
        with_change_request(args, fn _account, _project, change_request ->
          case CodeReviews.get(change_request, args[:review_id]) do
            {:ok, review} -> {:ok, CodeReviewJSON.show(%{review: review, redact?: false})}
            {:error, :not_found} -> {:error, :code_review_not_found}
          end
        end)

      {:ok, result, state}
    end)
  end

  tool "list_workflow_runs", "List a project's CI workflow runs, newest first" do
    annotations(readOnlyHint: true)
    param(:project, :string, required: true, description: "Project slug from list_projects")
    param(:workflow, :string)
    param(:branch, :string)
    param(:commit, :string)
    param(:outcome, :string)

    param(:scope, :string,
      description:
        "execution.scope: full, selected, retry or diagnostic, or unreported for legacy runs"
    )

    param(:limit, :integer, minimum: 1, maximum: 200, description: "Page size")
    param(:cursor, :string, description: "next_cursor from the previous page")

    run(fn args, state ->
      result =
        with_project(args, fn account, project ->
          params = page_params(args, ~w(workflow branch commit outcome scope))

          with {:ok, page} <- WorkflowRuns.list_runs(account, project, params) do
            {:ok, WorkflowRunJSON.index(%{runs: page.runs, next_cursor: page.next_cursor})}
          end
        end)

      {:ok, result, state}
    end)
  end

  tool "get_workflow_run", "Show a workflow run with its jobs and test report summaries" do
    annotations(readOnlyHint: true)
    param(:project, :string, required: true, description: "Project slug from list_projects")
    param(:run_id, :string, required: true, description: "Lowercase run UUID")

    run(fn args, state ->
      result =
        with_project(args, fn account, project ->
          with {:ok, shown} <- WorkflowRuns.get_run(account, project, args[:run_id]) do
            {:ok, WorkflowRunJSON.show(Map.put(shown, :redact?, false))}
          end
        end)

      {:ok, result, state}
    end)
  end

  tool "list_run_tests",
       "List the tests in all test reports of a workflow run, to find slow, failed or retried ones. Pass sort=slowest for the slowest tests. counts has the totals per outcome; a report whose status in reports is incomplete was cut off and may be missing tests" do
    annotations(readOnlyHint: true)
    param(:project, :string, required: true, description: "Project slug from list_projects")

    param(:run_id, :string,
      required: true,
      description: "Lowercase run UUID from list_workflow_runs"
    )

    param(:outcome, :string,
      description:
        "all (default), failed (failed or errored), passed, skipped, or retried (passed after a failed attempt)"
    )

    param(:job, :string, description: "Only tests of this job")

    param(:search, :string,
      description: "Only tests whose group, path and name, joined with ' › ', contain this text"
    )

    param(:sort, :string,
      description: "order (default: by job, report and run order) or slowest (longest first)"
    )

    param(:limit, :integer, minimum: 1, maximum: 200, description: "Page size, default 50")

    param(:cursor, :string,
      description: "next_cursor from the previous page, with the same run and sort"
    )

    run(fn args, state ->
      too_large =
        "This page is too large for one MCP message. Call again with a lower limit " <>
          "(it is 50 when left out)."

      {:ok, args |> run_tests() |> fit_message(too_large), state}
    end)
  end

  tool "get_verify_run",
       "Show a verify run: the result of each scenario an agent checked, and a download link for each evidence file, such as a screenshot, of passed and failed scenarios alike. get_change_request gives the run_id behind each scenario's result, under verdict.scenarios; the scenarios of one change request can come from several runs. Pass scenario or result to get only the matching results and the files they name as evidence; files that no matching result names are left out, and a file that no result names at all is returned only without filters. A link needs no sign-in: anyone who has it can open the file until its download_url_expires_at, so share it only with people who may see the file, and call again for a new link. A file with expired true was deleted and has no link. Read runs one at a time, send each call on its own and not in a JSON-RPC batch, and repeat a call the server could not answer, such as one that ends in an internal error" do
    annotations(readOnlyHint: true)
    param(:project, :string, required: true, description: "Project slug from list_projects")

    param(:run_id, :string,
      required: true,
      description:
        "Lowercase verify run UUID, from verdict.scenarios in get_change_request. Not a workflow run's id"
    )

    param(:scenario, :string,
      schema: %{anyOf: [%{type: "string"}, %{type: "integer", minimum: 1}]},
      description: "Only this scenario id; 1 and \"1\" are the same scenario"
    )

    param(:result, :string,
      description: "Only scenarios with this result: passed, failed or not_run"
    )

    run(fn args, state ->
      too_large =
        "This run is too large for one MCP message. Call again with scenario, result or both " <>
          "to get part of it, or read all of it from the API with a private key: GET " <>
          "/api/v1/projects/:project/verify-runs/:run_id"

      {:ok, args |> verify_run() |> fit_message(too_large), state}
    end)
  end

  tool "get_ci_health",
       "Find a workflow's slow tests, flaky tests and job trends across its recent full runs, split by environment. Each median is beside the one of the window before, so you can see what got slower; nothing is labelled a regression. Durations of tests (_us) are in microseconds and those of jobs (_ms) in milliseconds. Check runs and runs_with_test_reports first: a window with few runs is weak evidence, and capped means only the newest 100 runs count. Read a flaky test's last_run_id with list_run_tests next" do
    annotations(readOnlyHint: true)
    param(:project, :string, required: true, description: "Project slug from list_projects")

    param(:workflow, :string,
      required: true,
      description: "Exact workflow name, as in list_workflow_runs"
    )

    param(:environment, :string,
      description: "Only runs in this environment; every environment when left out"
    )

    param(:branch, :string, description: "Only runs of this branch; every branch when left out")

    # No minimum or maximum: the schema check would refuse a value without
    # naming the range, which the errors of `CiHealth` do.
    param(:days, :integer,
      description:
        "Length of the current window and of the one before it, from 1 to 30 days, default 7"
    )

    param(:limit, :integer,
      description:
        "Most slow tests and most flaky tests per environment, from 1 to 100, default 20"
    )

    run(fn args, state -> {:ok, ci_health(args), state} end)
  end

  tool "list_review_tasks",
       "List a change request's review tasks, oldest first: open and stale ones unless state is given" do
    annotations(readOnlyHint: true)
    param(:project, :string, required: true, description: "Project slug from list_projects")
    param(:number, :integer, required: true, minimum: 1)
    param(:state, :string, enum: ["open", "stale", "done"])

    run(fn args, state ->
      result =
        with_change_request(args, fn _account, _project, change_request ->
          params = if args[:state], do: %{"state" => args[:state]}, else: %{}

          with {:ok, tasks} <- Review.list_tasks(change_request, params) do
            {:ok, ReviewJSON.tasks(%{tasks: tasks, number: change_request.number})}
          end
        end)

      {:ok, result, state}
    end)
  end

  tool "answer_review_item",
       "Answer a review packet item at the change request's current head, as get_review lists it" do
    annotations(readOnlyHint: false, destructiveHint: false)
    param(:project, :string, required: true, description: "Project slug from list_projects")
    param(:number, :integer, required: true, minimum: 1)
    param(:item_id, :string, required: true, description: "Item id from get_review")

    param(:answer, :string,
      required: true,
      enum: ["approve", "reject", "request_change", "choose"],
      description: "One of the item's answers from get_review"
    )

    param(:head, :string,
      description: "The packet's head from get_review; omit only when the head is null"
    )

    param(:option, :string, description: "The chosen option; only for choose")
    param(:note, :string, description: "Required for reject and request_change")

    run(fn args, state ->
      result =
        with_writable_change_request(args, fn _account, _project, change_request ->
          body =
            for {key, value} <- [answer: args[:answer], option: args[:option], note: args[:note]],
                value != nil,
                into: %{"head" => args[:head]},
                do: {Atom.to_string(key), value}

          with {:ok, actor} <- actor(),
               {:ok, answer} <- Review.answer(change_request, actor, args[:item_id], body) do
            {:ok, ReviewJSON.answer(%{answer: answer})}
          end
        end)

      {:ok, result, state}
    end)
  end

  tool "complete_review_task", "Mark a review task done; a done task is returned unchanged" do
    annotations(readOnlyHint: false, destructiveHint: false, idempotentHint: true)
    param(:project, :string, required: true, description: "Project slug from list_projects")
    param(:number, :integer, required: true, minimum: 1)
    param(:task_id, :string, required: true, description: "Task id from list_review_tasks")

    run(fn args, state ->
      result =
        with_writable_change_request(args, fn _account, _project, change_request ->
          with {:ok, actor} <- actor(),
               {:ok, task} <- Review.complete_task(change_request, actor, args[:task_id]) do
            {:ok, ReviewJSON.task(%{task: task, number: change_request.number})}
          end
        end)

      {:ok, result, state}
    end)
  end

  tool "ready_change_request", "Move a draft change request to open; an open one is unchanged" do
    annotations(readOnlyHint: false, destructiveHint: false, idempotentHint: true)
    param(:project, :string, required: true, description: "Project slug from list_projects")
    param(:number, :integer, required: true, minimum: 1)

    run(fn args, state -> {:ok, transition(args, :ready), state} end)
  end

  tool "close_change_request",
       "Close a draft or open change request and release its merge lease; a closed one is unchanged" do
    annotations(readOnlyHint: false, destructiveHint: true, idempotentHint: true)
    param(:project, :string, required: true, description: "Project slug from list_projects")
    param(:number, :integer, required: true, minimum: 1)

    run(fn args, state -> {:ok, transition(args, :close), state} end)
  end

  tool "reopen_change_request",
       "Reopen a closed change request in the state it had when closed; a draft or open one is unchanged" do
    annotations(readOnlyHint: false, destructiveHint: false, idempotentHint: true)
    param(:project, :string, required: true, description: "Project slug from list_projects")
    param(:number, :integer, required: true, minimum: 1)

    run(fn args, state -> {:ok, transition(args, :reopen), state} end)
  end

  tool "list_changes",
       "List a project's stored changes, the plans agents build from, most recently updated first. Pass state=ready_for_human for the ones waiting for approval" do
    annotations(readOnlyHint: true)
    param(:project, :string, required: true, description: "Project slug from list_projects")

    param(:state, :string,
      description:
        "One or more comma-separated states of backlog, ready_for_human, ready_for_agent, in_progress, in_review, done, abandoned"
    )

    param(:assignee, :string, description: "A member's email, or none for unassigned changes")

    param(:tag, :string,
      description: "One or more comma-separated tag names; a change must have every one"
    )

    param(:priority, :string,
      description: "One or more comma-separated priorities of none, low, medium, high, urgent"
    )

    param(:sort, :string,
      enum: ["updated", "rank", "priority"],
      description: "updated (default, newest first), rank (the board's order) or priority"
    )

    param(:limit, :integer, minimum: 1, maximum: 200, description: "Page size, default 50")
    param(:cursor, :string, description: "next_cursor from the previous page, with the same sort")

    run(fn args, state ->
      too_large =
        "This page is too large for one MCP message. Call again with a lower limit " <>
          "(it is 50 when left out)."

      {:ok, args |> with_checked_args(&list_changes/1) |> fit_message(too_large), state}
    end)
  end

  tool "get_change",
       "Show a stored change with its state, validation, linked change requests and the files of its latest version: change.md, the spec deltas and qa-scenarios.md" do
    annotations(readOnlyHint: true)
    param(:project, :string, required: true, description: "Project slug from list_projects")
    param(:change_id, :string, required: true, description: "Change id from list_changes")

    param(:file, :string,
      description: "Path of one file of the latest version, to return only that file"
    )

    run(fn args, state -> {:ok, with_checked_args(args, &get_change/1), state} end)
  end

  tool "move_change",
       "Move a stored change to another state as the signed-in member. Moving it to ready_for_agent approves its latest version for building; read that version with get_change first" do
    annotations(readOnlyHint: false, destructiveHint: true, idempotentHint: true)
    param(:project, :string, required: true, description: "Project slug from list_projects")
    param(:change_id, :string, required: true, description: "Change id from list_changes")

    param(:to, :string,
      required: true,
      enum: [
        "backlog",
        "ready_for_human",
        "ready_for_agent",
        "in_progress",
        "in_review",
        "done",
        "abandoned"
      ],
      description:
        "ready_for_agent approves, backlog or ready_for_human sends back, abandoned gives the change up. in_review and done follow the change's change requests and cannot be chosen"
    )

    param(:version, :integer,
      minimum: 1,
      description:
        "The version you decided on, from get_change; required for ready_for_agent. A move that names an older one is refused"
    )

    param(:note, :string, description: "Why, kept with the move; at most 4,000 characters")

    run(fn args, state -> {:ok, with_checked_args(args, &move_change/1), state} end)
  end

  tool "list_questions",
       "List the questions builders ask on a change request, oldest first, with their recommendation, risk and answer" do
    annotations(readOnlyHint: true)
    param(:project, :string, required: true, description: "Project slug from list_projects")
    param(:number, :integer, required: true, minimum: 1, description: "Change request number")

    param(:state, :string,
      enum: ["open", "answered"],
      description: "Only questions in this state; all when left out"
    )

    run(fn args, state -> {:ok, with_checked_args(args, &list_questions/1), state} end)
  end

  tool "answer_question",
       "Answer a builder's question as the signed-in member. A question takes one answer, which cannot be changed" do
    annotations(readOnlyHint: false, destructiveHint: false, idempotentHint: true)
    param(:project, :string, required: true, description: "Project slug from list_projects")
    param(:number, :integer, required: true, minimum: 1, description: "Change request number")
    param(:question_id, :string, required: true, description: "Question id from list_questions")
    param(:answer, :string, required: true, description: "At most 10,000 bytes")

    param(:note, :string,
      schema: %{type: ["string", "null"]},
      description: "Why, for the builder; at most 10,000 bytes"
    )

    run(fn args, state -> {:ok, with_checked_args(args, &answer_question/1), state} end)
  end

  tool "approve_merge",
       "Record the project's orchestrator's yes to merging a change request. Only the member the review policy names as orchestrator may, once, and it cannot be taken back" do
    annotations(readOnlyHint: false, destructiveHint: false, idempotentHint: true)
    param(:project, :string, required: true, description: "Project slug from list_projects")
    param(:number, :integer, required: true, minimum: 1, description: "Change request number")

    param(:note, :string,
      schema: %{type: ["string", "null"]},
      description: "Kept with the approval; at most 10,000 bytes"
    )

    run(fn args, state -> {:ok, with_checked_args(args, &approve_merge/1), state} end)
  end

  defp list_changes(args) do
    with_project(args, fn _account, project ->
      params = page_params(args, ~w(state assignee tag priority sort))

      with {:ok, page} <- StoredChanges.list(project, params),
           do: {:ok, StoredChangeJSON.index(page)}
    end)
  end

  defp get_change(args) do
    with_project(args, fn _account, project ->
      with {:ok, found} <- find_change(project, args[:change_id]),
           do: found |> StoredChangeJSON.show() |> narrow_change(args[:file])
    end)
  end

  defp narrow_change(%{data: data}, file) do
    paths = Enum.map(data.files, & &1.path)

    with {:ok, files} <- pick_file(data, paths, file),
         do: fit({:ok, %{data: %{data | files: files}}}, {:change_too_large, paths})
  end

  defp find_change(project, change_id) do
    with {:error, :not_found} <- StoredChanges.get(project, change_id),
         do: {:error, :change_not_stored}
  end

  defp pick_file(data, _paths, nil), do: {:ok, data.files}

  defp pick_file(data, paths, file) do
    case Enum.filter(data.files, &(&1.path == file)) do
      [] -> {:error, {:file_not_in_version, data.version, paths}}
      files -> {:ok, files}
    end
  end

  defp move_change(args) do
    with_project(args, fn _account, project ->
      with :ok <- refuse_archived(project),
           {:ok, actor} <- actor(),
           {:ok, _found} <- find_change(project, args[:change_id]),
           {:ok, change} <-
             StoredChanges.move(
               project,
               actor,
               args[:change_id],
               body(args, ~w(to version note))
             ),
           do: {:ok, StoredChangeJSON.change(%{change: change})}
    end)
  end

  defp list_questions(args) do
    with_change_request(args, fn _account, _project, change_request ->
      %{data: questions} =
        QuestionJSON.index(%{questions: OrchestratorDecisions.questions(change_request)})

      state = args[:state]
      questions = Enum.filter(questions, &(state in [nil, &1.state]))
      fit({:ok, %{data: questions}}, :questions_too_large)
    end)
  end

  defp answer_question(args) do
    with_writable_change_request(args, fn _account, _project, change_request ->
      # As on the route, before the answer itself is checked.
      with :ok <- OrchestratorDecisions.require_active(change_request),
           {:ok, actor} <- actor(),
           {:ok, _status, question} <-
             answer_question(
               change_request,
               actor,
               args[:question_id],
               body(args, ~w(answer note))
             ),
           do: {:ok, QuestionJSON.show(%{question: question})}
    end)
  end

  defp answer_question(change_request, actor, question_id, body) do
    with {:error, :not_found} <-
           OrchestratorDecisions.answer(change_request, actor, question_id, body),
         do: {:error, :question_not_asked}
  end

  defp approve_merge(args) do
    with_writable_change_request(args, fn _account, _project, change_request ->
      with :ok <- OrchestratorDecisions.require_active(change_request),
           {:ok, actor} <- actor(),
           {:ok, _status, approval} <-
             OrchestratorDecisions.approve_merge(change_request, actor, body(args, ~w(note))),
           do: {:ok, MergeApprovalJSON.show(%{approval: approval})}
    end)
  end

  # Runs `fun` unless `args` hold an argument the tool does not define or a
  # text with U+0000, which the API's JSON bodies refuse and the database
  # cannot take. Arbor keeps every argument under its string key and adds an
  # atom key for each one the tool defines. A closed input schema would
  # refuse an undefined one too, but without naming it.
  defp with_checked_args(args, fun) do
    defined = for {key, _value} when is_atom(key) <- args, do: Atom.to_string(key)
    sent = for {key, _value} when is_binary(key) <- args, do: key
    nul = for {key, value} when is_atom(key) and is_binary(value) <- args, value =~ <<0>>, do: key

    case {sent -- defined, nul} do
      {[unknown | _rest], _nul} ->
        Result.error(
          "Unknown argument #{unknown |> String.slice(0, 100) |> inspect()}: this tool does " <>
            "not define it, so nothing was done. Remove it, or fix its name from the tool's " <>
            "input schema, and call again."
        )

      {[], [key | _rest]} ->
        Result.error(
          "Invalid arguments: #{key} must not contain U+0000. Remove it and call again."
        )

      {[], []} ->
        fun.(args)
    end
  end

  # The API's body of a write, without the arguments left out.
  defp body(args, keys) do
    for key <- keys, value = args[String.to_existing_atom(key)], into: %{}, do: {key, value}
  end

  # `rendered` when it fits in one MCP message, else `reason` as the error.
  defp fit({:ok, rendered}, reason) do
    if rendered |> Result.ok() |> Result.fits_message?(),
      do: {:ok, rendered},
      else: {:error, reason}
  end

  tool "register_webhook",
       "Register this connection's webhook on a project, or replace its filters: events of the project (or of one change request) go to url once a person or a secure fill enters the receiver's key on the returned setup_url, which works once, for 15 minutes. Registering again pauses delivery until a new key is entered and verified" do
    annotations(readOnlyHint: false, destructiveHint: false, idempotentHint: false)
    param(:project, :string, required: true, description: "Project slug from list_projects")

    param(:url, :string,
      required: true,
      description:
        "A Grok routine URL, https://api2.cursor.sh/automations/webhook/<uuid>, or an exact URL an owner or admin approved for the account"
    )

    param(:types, {:array, :string},
      description: "Event types of the project event feed; every type when empty or left out"
    )

    param(:change_request, :integer,
      schema: %{type: ["integer", "null"], minimum: 1},
      description: "Only this change request's events; every change request when left out"
    )

    run(fn args, state -> {:ok, with_checked_args(args, &register_webhook/1), state} end)
  end

  tool "list_webhooks",
       "List this connection's webhooks on a project, newest first, with their setup state and latest verification ping" do
    annotations(readOnlyHint: true)
    param(:project, :string, required: true, description: "Project slug from list_projects")

    run(fn args, state ->
      result =
        with_checked_args(args, fn args ->
          with_service_project(args, fn access, project ->
            {:ok, %{data: Enum.map(ServiceWebhooks.list(access, project), &webhook_data/1)}}
          end)
        end)

      {:ok, result, state}
    end)
  end

  tool "delete_webhook",
       "Delete one of this connection's webhooks with its setup link and queued deliveries" do
    annotations(readOnlyHint: false, destructiveHint: true, idempotentHint: true)
    param(:project, :string, required: true, description: "Project slug from list_projects")
    param(:id, :string, required: true, description: "Webhook id from list_webhooks")

    run(fn args, state ->
      result =
        with_checked_args(args, fn args ->
          with_service_project(args, fn access, project ->
            case ServiceWebhooks.delete(access, project, args[:id]) do
              :ok -> {:ok, %{deleted: args[:id]}}
              {:error, :not_found} -> {:error, :webhook_not_found}
            end
          end)
        end)

      {:ok, result, state}
    end)
  end

  defp register_webhook(args) do
    with_service_project(args, fn access, project ->
      with :ok <- refuse_archived(project),
           {:ok, hook, token} <- ServiceWebhooks.register(access, project, args) do
        {:ok,
         %{
           data: webhook_data(hook),
           setup_url: GoodFlowsWeb.Endpoint.url() <> "/webhook-setup/" <> token,
           setup_expires_at: hook.setup_expires_at
         }}
      end
    end)
  end

  # A project tool only a service grant may use.
  defp with_service_project(args, fun) do
    case Scope.current() do
      %Scope{service: nil} ->
        error(:not_service, args)

      _scope ->
        with_project(args, fn _account, project -> fun.(Scope.current().service, project) end)
    end
  end

  defp webhook_data(hook) do
    ping =
      hook.ping_at &&
        %{at: hook.ping_at, status: hook.ping_status, error: hook.ping_error}

    hook
    |> WebhookJSON.webhook()
    |> Map.merge(%{
      ping: ping,
      setup_expires_at: if(hook.state == "awaiting_key", do: hook.setup_expires_at)
    })
  end

  tool "get_review_policy",
       "Show a project's review policy, the rules that decide whether its change requests can merge: policy as written, and effective with the defaults filled in" do
    annotations(readOnlyHint: true)
    param(:project, :string, required: true, description: "Project slug from list_projects")

    param(:version, :integer,
      minimum: 0,
      maximum: 2_147_483_647,
      description: "A past version, 0 for the default; the current version when left out"
    )

    run(fn args, state -> {:ok, read_policy(args), state} end)
  end

  tool "set_review_policy",
       "Replace a project's whole review policy with a new version; only an owner or admin of the account may. Read get_review_policy first, change its policy (not effective), and pass all of it: a setting left out goes back to its default. Every draft and open change request is judged again under the new version" do
    annotations(readOnlyHint: false, destructiveHint: true, idempotentHint: true)
    param(:project, :string, required: true, description: "Project slug from list_projects")

    param(:previous_version, :integer,
      required: true,
      description: "The current version, from get_review_policy; the write replaces it"
    )

    param(:policy, :object,
      required: true,
      description: "The whole review-policy/1 document, with format review-policy/1"
    )

    param(:note, :string,
      required: true,
      description: "Why the policy changes, up to 1,024 bytes; kept in its history"
    )

    run(fn args, state -> {:ok, write_policy(args), state} end)
  end

  defp read_policy(args) do
    with_project(args, fn _account, project ->
      with {:ok, version} <- policy_version(project, args[:version]) do
        {:ok, ReviewPolicyJSON.show(%{version: version, redact?: false})}
      end
    end)
  end

  defp policy_version(project, nil), do: {:ok, ReviewPolicies.current(project)}

  # The integer schema also accepts 1.0, which is the JSON number 1.
  defp policy_version(project, number) when is_float(number),
    do: policy_version(project, trunc(number))

  defp policy_version(project, number) do
    with {:error, :not_found} <- ReviewPolicies.get_version(project, number),
         do: {:error, {:no_policy_version, number}}
  end

  defp write_policy(args) do
    with_project(args, fn _account, project ->
      with {:ok, actor} <- actor(),
           :ok <- require_policy_admin(actor),
           :ok <- refuse_archived(project),
           {:ok, body} <- policy_body(args),
           {:ok, _status, version} <- ReviewPolicies.write(project, actor, body) do
        {:ok, ReviewPolicyJSON.show(%{version: version, redact?: false})}
      else
        {:error, :policy_version_conflict} ->
          {:error, {:policy_version_conflict, ReviewPolicies.current(project).version}}

        {:error, {:invalid_body, errors}} ->
          {:error, {:invalid_policy_write, errors}}

        {:error, _reason} = error ->
          error
      end
    end)
  end

  defp require_policy_admin(%{account_user: account_user}) do
    if AccountUser.admin?(account_user),
      do: :ok,
      else: {:error, {:not_policy_admin, account_user.role}}
  end

  # The API body in the arguments, under the limits the API puts on it.
  # `args` also has an atom key per declared argument. An `_meta` in it is the
  # caller's own, because `GoodFlowsWeb.MCP.RequestMeta` keeps the request's out.
  defp policy_body(args) do
    arguments = for {key, value} <- args, is_binary(key), into: %{}, do: {key, value}

    with [] <- Map.keys(arguments) -- @policy_arguments,
         {:ok, body} <- JsonBody.check_object(arguments, ReviewPolicyController.body_limit()) do
      {:ok, Map.delete(body, "project")}
    else
      {:error, errors} -> {:error, {:invalid_body, errors}}
      unknown -> {:error, {:unknown_arguments, unknown}}
    end
  end

  defp run_tests(args) do
    with_retryable(args, :run_tests_unavailable, fn account, project ->
      params = page_params(args, ~w(outcome job search sort))

      case RunTests.list(account, project, args[:run_id], params) do
        {:ok, page} -> {:ok, WorkflowRunJSON.tests(%{page: page})}
        {:error, :not_found} -> {:error, :run_not_stored}
        {:error, _reason} = error -> error
      end
    end)
  end

  defp ci_health(args) do
    with_retryable(args, :ci_health_unavailable, fn account, project ->
      params = page_params(args, ~w(workflow environment branch days))

      with {:ok, health} <- CiHealth.read(account, project, params),
           do: fit({:ok, CiHealthJSON.show(%{health: health})}, :ci_health_too_large)
    end)
  end

  # `with_project/2`, where a transient database failure is the tool error
  # `unavailable`, also while the project is looked up.
  defp with_retryable(args, unavailable, fun) do
    with_project(args, fun)
  rescue
    error in [DBConnection.ConnectionError, Postgrex.Error] ->
      if StorageErrors.transient_error?(error),
        do: error(unavailable, args),
        else: reraise(error, __STACKTRACE__)
  end

  # A caller may pass a download link, a credential, as any argument. No error
  # of get_verify_run repeats a value it was given.
  defp verify_run(args) do
    params = args |> whole_scenario() |> page_params(~w(scenario result))

    with_project(args, fn _account, project ->
      case VerifyRuns.show(project, args[:run_id], params) do
        {:ok, run} -> {:ok, VerifyRunJSON.show(%{run: run, redact?: false})}
        {:error, :not_found} -> {:error, :verify_run_not_stored}
        {:error, _reason} = error -> error
      end
    end)
  end

  # Looks up only a well-formed slug, because the SQL log holds the value.
  defp get_project(account, slug) do
    with true <- Project.valid_slug?(slug),
         {:ok, project} <- Projects.get_project(account, slug) do
      {:ok, project}
    else
      _unknown -> {:error, :unknown_project}
    end
  end

  # The integer schema also accepts 1.0, which is the JSON number 1.
  defp whole_scenario(%{scenario: id} = args) when is_float(id),
    do: %{args | scenario: trunc(id)}

  defp whole_scenario(args), do: args

  defp fit_message(result, too_large),
    do: if(Result.fits_message?(result), do: result, else: Result.error(too_large))

  defp transition(args, action) do
    with_writable_change_request(args, fn account, project, change_request ->
      with {:ok, actor} <- actor(),
           {:ok, change_request} <- ChangeRequests.transition(change_request, actor, action) do
        {:ok,
         ChangeRequestJSON.show(%{
           loaded: ChangeRequests.load(change_request),
           current_account: account,
           project: project,
           redact?: false
         })}
      end
    end)
  end

  # The auth plug already checked the membership; a member removed since
  # then finds nothing.
  defp actor do
    %Scope{user: user, account: account} = Scope.current()

    case Accounts.get_account_user(user, account) do
      nil -> {:error, :not_found}
      account_user -> {:ok, Review.mcp_actor(account_user)}
    end
  end

  defp with_account(fun) do
    case Scope.current() do
      %Scope{account: account} -> Result.ok(fun.(account))
      nil -> Result.error("This tool needs an account's MCP endpoint.")
    end
  end

  defp listed_projects(account) do
    case Scope.current() do
      %Scope{service: nil} -> Projects.list_projects(account)
      %Scope{service: access} -> Access.readable_projects(access)
    end
  end

  defp with_project(args, fun) do
    with %Scope{account: account} = scope <- Scope.current(),
         {:ok, project} <- get_project(account, args[:project]),
         :ok <- service_may(scope, project),
         {:ok, rendered} <- fun.(account, project) do
      Result.ok(rendered)
    else
      nil -> Result.error("This tool needs an account's MCP endpoint.")
      {:error, reason} -> error(reason, args)
    end
  end

  # A service grant's entry for this very project must carry the tool's
  # scope; a project outside the grant is not revealed.
  defp service_may(%Scope{service: nil}, _project), do: :ok

  defp service_may(%Scope{service: access}, project) do
    scope = Map.get(Authorization.tool_scopes(), CurrentTool.name())

    case Access.authorize_project(access, project, scope) do
      :ok -> :ok
      :hidden -> {:error, :unknown_project}
      {:error, :scope} -> {:error, {:service_scope, scope, project.slug}}
    end
  end

  defp with_change_request(args, fun) do
    with_project(args, fn account, project ->
      with {:ok, change_request} <- find_change_request(project, args[:number]) do
        fun.(account, project, change_request)
      end
    end)
  end

  # A write tool's change request: an archived project is refused first,
  # from the project row already loaded.
  defp with_writable_change_request(args, fun) do
    with_project(args, fn account, project ->
      with :ok <- refuse_archived(project),
           {:ok, change_request} <- find_change_request(project, args[:number]) do
        fun.(account, project, change_request)
      end
    end)
  end

  defp find_change_request(project, number) do
    with {:error, :not_found} <- ChangeRequests.get(project, number),
         do: {:error, :no_change_request}
  end

  defp refuse_archived(%Project{} = project) do
    if Project.archived?(project), do: {:error, {:project_archived, project.slug}}, else: :ok
  end

  # The context functions take the API's string-keyed query params.
  defp page_params(args, filters) do
    for key <- ["limit", "cursor" | filters],
        value = args[String.to_existing_atom(key)],
        value != nil,
        into: %{},
        do: {key, to_string(value)}
  end

  defp error(:not_found, args) do
    Result.error(
      "Not found in project #{inspect(args[:project])}. Call list_projects for its slugs."
    )
  end

  defp error(:no_change_request, args) do
    Result.error(
      "Not found in project #{inspect(args[:project])}: change request number " <>
        "#{args[:number]}. Call list_change_requests for its numbers."
    )
  end

  defp error(:change_not_stored, args) do
    Result.error(
      "Not found in project #{inspect(args[:project])}: change_id " <>
        "#{inspect(args[:change_id])}. Call list_changes for its change ids."
    )
  end

  defp error(:question_not_asked, args) do
    Result.error(
      "Not found on change request #{args[:number]}: question_id " <>
        "#{inspect(args[:question_id])}. Call list_questions for its question ids."
    )
  end

  defp error({:file_not_in_version, nil, _paths}, args) do
    Result.error(
      "#{args[:change_id]} has no version yet, so it has no file #{inspect(args[:file])}. " <>
        "Leave file out to read the change."
    )
  end

  defp error({:file_not_in_version, version, paths}, args) do
    Result.error(
      "Version #{version} of #{args[:change_id]} has no file #{inspect(args[:file])}. " <>
        "Pass one of its paths: #{Enum.join(paths, ", ")}."
    )
  end

  defp error({:change_too_large, paths}, %{file: file} = args) when file != nil do
    Result.error(
      "#{file} is too large for one MCP message, so MCP cannot return it. The API can: " <>
        "GET /api/v1/projects/#{args[:project]}/changes/#{args[:change_id]} with a private " <>
        "(sk_) key. The version's files are #{Enum.join(paths, ", ")}."
    )
  end

  defp error({:change_too_large, paths}, _args) do
    Result.error(
      "This change is too large for one MCP message. Call get_change once per file, with " <>
        "file set to one of its paths: #{Enum.join(paths, ", ")}."
    )
  end

  defp error(:questions_too_large, %{state: state}) when state != nil do
    Result.error(
      "The #{state} questions are too large for one MCP message. Read them on the change " <>
        "request's page in the dashboard, or with the API's questions route."
    )
  end

  defp error(:questions_too_large, _args) do
    Result.error(
      "The questions are too large for one MCP message. Call again with state open for the " <>
        "ones that wait for an answer."
    )
  end

  defp error(:run_not_stored, args) do
    Result.error(
      "Project #{inspect(args[:project])} stores no workflow run with this run_id. Call " <>
        "list_workflow_runs for its run ids."
    )
  end

  defp error(:unknown_project, _args) do
    Result.error(
      "The account has no project with the given project slug. Call list_projects for its slugs."
    )
  end

  defp error({:service_scope, scope, slug}, _args) do
    Result.error(
      "forbidden: this connection does not have #{scope} on project #{slug}, so nothing was " <>
        "done. An owner or admin can approve a new connection that includes it, when the " <>
        "service account's role on the project allows it."
    )
  end

  defp error(:not_service, _args) do
    Result.error(
      "Only a service account connection manages webhooks over MCP, so nothing was done. " <>
        "Register a webhook for yourself with POST /api/v1/projects/<project>/webhooks and an sk_ key."
    )
  end

  defp error(:destination_not_approved, args) do
    Result.error(
      "The url is not an approved destination for #{inspect(args[:project])}, so nothing was " <>
        "registered. Use a Grok routine URL (https://api2.cursor.sh/automations/webhook/<uuid>), " <>
        "or ask an owner or admin to approve the exact URL on the service accounts page."
    )
  end

  defp error(:taken, _args) do
    Result.error(
      "Another connection or an API key already registered this url for this project and " <>
        "change request, so nothing was registered. Use another url, or ask an owner or " <>
        "admin to remove the other registration."
    )
  end

  defp error(:limit, _args) do
    Result.error(
      "The project already holds #{ServiceWebhooks.max_subscriptions()} service webhooks, so " <>
        "nothing was registered. Delete one with delete_webhook, then register again."
    )
  end

  defp error(:webhook_not_found, args) do
    Result.error(
      "No webhook #{inspect(args[:id])} of this connection on project #{inspect(args[:project])}, " <>
        "so nothing was deleted. Call list_webhooks for its ids."
    )
  end

  defp error(:verify_run_not_stored, _args) do
    Result.error(
      "The project stores no verify run with this run_id. Call " <>
        "get_change_request for the run_id of each scenario's result, under verdict.scenarios."
    )
  end

  defp error(:scenario_not_in_run, _args) do
    Result.error(
      "The run has no result for the given scenario. Leave scenario out to read the run's " <>
        "scenario ids in document.results."
    )
  end

  defp error(:run_tests_unavailable, _args) do
    Result.error(
      "Too many reads of tests are running, or the database did not answer in time. Try " <>
        "again, and name a job to read fewer reports if it keeps failing."
    )
  end

  defp error(:ci_health_too_large, _args) do
    Result.error(
      "This result is too large for one MCP message. Call again with a lower limit " <>
        "(it is 20 when left out), name one environment or ask for fewer days."
    )
  end

  defp error(:ci_health_busy, _args) do
    Result.error(
      "Another read of CI health is running: one read runs at a time for an account, and two " <>
        "on a server. Try again once it is done."
    )
  end

  defp error(:ci_health_unavailable, _args) do
    Result.error(
      "The database did not answer the read of CI health in time. Try again, and ask for " <>
        "fewer days, one environment or one branch if it keeps failing."
    )
  end

  defp error({:invalid_policy_write, errors}, _args) do
    Result.error(
      "The policy was not changed. Fix these arguments and call set_review_policy again: " <>
        Jason.encode!(%{errors: errors})
    )
  end

  # Only a name that cannot carry a value is repeated.
  defp error({:unknown_arguments, names}, _args) do
    named = for name <- names, name =~ ~r/\A[A-Za-z0-9_]{1,64}\z/, do: " " <> name

    Result.error(
      "The policy was not changed. The call has unknown arguments#{if named != [], do: ":"}" <>
        "#{Enum.join(named, ",")}. Leave them out; this tool takes only " <>
        Enum.join(@policy_arguments, ", ") <> "."
    )
  end

  defp error({:no_policy_version, number}, args) do
    Result.error(
      "Project #{inspect(args[:project])} has no review policy version #{number}. Leave " <>
        "version out for the current one."
    )
  end

  defp error({:not_policy_admin, role}, _args) do
    Result.error(
      "Your role in this account is #{role}, and only an owner or admin may change the " <>
        "review policy. Ask one of them to make this change."
    )
  end

  defp error({:policy_version_conflict, current}, _args) do
    Result.error(
      "previous_version is not the current version: the current version is #{current}. Call " <>
        "get_review_policy, make your change to that policy, and pass previous_version #{current}."
    )
  end

  defp error({:enqueue_failed, _reason}, _args) do
    Result.error(
      "Nothing was changed: the change requests' verdicts could not be queued to be judged " <>
        "again. Send the same call again."
    )
  end

  defp error({:project_archived, slug}, _args) do
    Result.error(
      "project_archived: Project #{inspect(slug)} is archived, so it takes no writes. An owner or admin of " <>
        "the account must unarchive it first, in the dashboard or with " <>
        "POST /api/v1/projects/#{slug}/unarchive."
    )
  end

  defp error(:code_review_not_found, _args) do
    Result.error(
      "The change request has no code review with this review_id. Call list_code_reviews for its reviews."
    )
  end

  defp error(%Ecto.Changeset{} = changeset, _args) do
    Result.error(
      "Invalid arguments: " <> Jason.encode!(ChangesetJSON.error(%{changeset: changeset}))
    )
  end

  defp error(:not_active, _args),
    do: Result.error("The change request is not draft or open, so it takes no answers.")

  defp error(:invalid_transition, _args),
    do: Result.error("The change request's state does not allow this move.")

  defp error({:stale_head, head}, _args) do
    Result.error(
      "head is not the current head #{inspect(head)}. Call get_review again and answer at that head."
    )
  end

  defp error({:change_not_approved, change_id, state}, _args) do
    Result.error(
      "change_not_approved: #{change_id} is #{state}, so no one approved it. Move it to " <>
        "ready_for_agent with the version you approve, then reopen the change request."
    )
  end

  defp error(:stale_digest, _args),
    do: Result.error("The item changed since it was read. Call get_review again.")

  defp error(:forbidden, _args) do
    Result.error(
      "Your membership may not answer this item: the project's scenarios.approver decides who can."
    )
  end

  defp error({:orchestrator_forbidden, reason}, _args),
    do: Result.error("orchestrator_forbidden: " <> Orchestrator.refusal(reason))

  defp error(:not_orchestrator, _args) do
    Result.error(
      "not_orchestrator: Only the member the review policy names in orchestrator.user_id may " <>
        "approve a merge here, and you are not that member. Ask the orchestrator to approve " <>
        "it, or an owner or admin to name you in the policy."
    )
  end

  defp error(:approver_forbidden, _args) do
    Result.error(
      "approver_forbidden: The project's scenarios.approver does not let you approve this " <>
        "version. Ask a member it allows to move the change to ready_for_agent."
    )
  end

  defp error(:already_answered, _args) do
    Result.error(
      "already_answered: The question already has another answer, and the first answer " <>
        "stands. Read it with list_questions."
    )
  end

  defp error({:merge_approval_lapsed, author}, _args),
    do:
      Result.error(
        "merge_approval_lapsed: " <>
          FallbackController.merge_approval_lapsed_detail(author) <> "."
      )

  defp error({:decisions_closed, state}, _args),
    do: Result.error(FallbackController.decisions_closed_detail(state))

  defp error({:version_conflict, latest}, _args) do
    Result.error(
      "version_conflict: " <> FallbackController.version_conflict_detail(latest, latest)
    )
  end

  defp error({:transition_not_allowed, from, to}, _args) do
    Result.error("transition_not_allowed: " <> FallbackController.transition_detail(from, to))
  end

  defp error({:state_derived, from, to}, _args) do
    Result.error(
      "state_derived: No one moves a change from #{from} to #{to} by hand: in_review and done " <>
        "follow the change's change requests. Open, ready or merge a change request instead."
    )
  end

  defp error({:change_request_active, change_requests}, _args) do
    numbers = Enum.map_join(change_requests, ", ", &"##{&1.number} (#{&1.state})")

    Result.error(
      "change_request_active: Change requests #{numbers} still work on this change. Close " <>
        "them, then abandon the change."
    )
  end

  defp error({:change_invalid, validation}, _args) do
    Result.error(
      "change_invalid: The change's latest version does not validate against the project's " <>
        "specs. Have its #{validation["errors_total"]} errors fixed and pushed, then try " <>
        "again: " <> Jason.encode!(Map.take(validation, ~w(errors errors_total)))
    )
  end

  defp error(:validation_unfinished, _args) do
    Result.error("Validating the change could not finish, so nothing was changed. Call again.")
  end

  defp error({:invalid_body, errors}, _args),
    do: Result.error("Invalid arguments: " <> Jason.encode!(%{errors: errors}))

  defp error(reason, _args), do: Result.error(inspect(reason))
end
