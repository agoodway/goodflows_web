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
  """

  use Arbor.MCP.Server.Handler
  use Arbor.MCP.Server.DSL

  alias GoodFlows.{Accounts, ChangeRequests, CiHealth, Projects, Review, WorkflowRuns}
  alias GoodFlows.MCP.{Result, Scope}
  alias GoodFlows.Projects.Project
  alias GoodFlows.ReviewPolicies.Orchestrator
  alias GoodFlows.StorageErrors
  alias GoodFlows.TestReports.RunTests

  alias GoodFlowsWeb.Api.V1.{
    ChangeRequestJSON,
    CiHealthJSON,
    ProjectJSON,
    ReviewJSON,
    WorkflowRunJSON
  }

  alias GoodFlowsWeb.ChangesetJSON

  tool "list_projects", "List the account's active projects" do
    annotations(readOnlyHint: true)

    run(fn _args, state ->
      result =
        with_account(fn account ->
          ProjectJSON.index(%{
            projects: Projects.list_projects(account),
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
      result = args |> run_tests() |> fit_message(:run_tests_too_large)
      {:ok, result, state}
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

    run(fn args, state ->
      result = args |> ci_health() |> fit_message(:ci_health_too_large)
      {:ok, result, state}
    end)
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
           do: {:ok, CiHealthJSON.show(%{health: health})}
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

  defp fit_message(result, too_large),
    do: if(Result.fits_message?(result), do: result, else: error(too_large, %{}))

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

  defp with_project(args, fun) do
    with %Scope{account: account} <- Scope.current(),
         {:ok, project} <- Projects.get_project(account, args[:project]),
         {:ok, rendered} <- fun.(account, project) do
      Result.ok(rendered)
    else
      nil -> Result.error("This tool needs an account's MCP endpoint.")
      {:error, reason} -> error(reason, args)
    end
  end

  defp with_change_request(args, fun) do
    with_project(args, fn account, project ->
      with {:ok, change_request} <- ChangeRequests.get(project, args[:number]) do
        fun.(account, project, change_request)
      end
    end)
  end

  # A write tool's change request: an archived project is refused first,
  # from the project row already loaded.
  defp with_writable_change_request(args, fun) do
    with_project(args, fn account, project ->
      with :ok <- refuse_archived(project),
           {:ok, change_request} <- ChangeRequests.get(project, args[:number]) do
        fun.(account, project, change_request)
      end
    end)
  end

  defp refuse_archived(%Project{} = project) do
    if Project.archived?(project), do: {:error, {:project_archived, project.slug}}, else: :ok
  end

  # The list functions take the API's string-keyed query params.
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

  defp error(:run_not_stored, args) do
    Result.error(
      "Project #{inspect(args[:project])} stores no workflow run with this run_id. Call " <>
        "list_workflow_runs for its run ids."
    )
  end

  defp error(:run_tests_unavailable, _args) do
    Result.error(
      "Too many reads of tests are running, or the database did not answer in time. Try " <>
        "again, and name a job to read fewer reports if it keeps failing."
    )
  end

  defp error(:run_tests_too_large, _args) do
    Result.error(
      "This page is too large for one MCP message. Call again with a lower limit " <>
        "(it is 50 when left out)."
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

  defp error({:project_archived, slug}, _args) do
    Result.error(
      "Project #{inspect(slug)} is archived, so it takes no writes. An owner or admin of " <>
        "the account must unarchive it first, in the dashboard or with " <>
        "POST /api/v1/projects/#{slug}/unarchive."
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

  defp error({:invalid_body, errors}, _args),
    do: Result.error("Invalid arguments: " <> Jason.encode!(%{errors: errors}))

  defp error(reason, _args), do: Result.error(inspect(reason))
end
