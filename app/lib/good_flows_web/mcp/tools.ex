defmodule GoodFlowsWeb.MCP.Tools do
  @moduledoc """
  The MCP tools of an account's endpoint. Every tool reads the account from
  the request's `GoodFlows.MCP.Scope`; tool inputs never name an account.

  Results reuse the `/api/v1` JSON views unredacted (the caller is a member
  signed in through OAuth, not a public key), so a tool returns the same
  `data` the matching API route does.
  """

  use Arbor.MCP.Server.Handler
  use Arbor.MCP.Server.DSL

  alias GoodFlows.{ChangeRequests, Projects, Review, WorkflowRuns}
  alias GoodFlows.MCP.{Result, Scope}
  alias GoodFlowsWeb.Api.V1.{ChangeRequestJSON, ProjectJSON, ReviewJSON, WorkflowRunJSON}
  alias GoodFlowsWeb.ChangesetJSON

  tool "list_projects", "List the account's projects" do
    annotations(readOnlyHint: true)

    run(fn _args, state ->
      {:ok, with_account(&ProjectJSON.index(%{projects: Projects.list_projects(&1)})), state}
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
    param(:limit, :integer, minimum: 1, maximum: 200, description: "Page size")
    param(:cursor, :string, description: "next_cursor from the previous page")

    run(fn args, state ->
      result =
        with_project(args, fn account, project ->
          params = page_params(args, ~w(workflow branch commit outcome))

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

  defp error(%Ecto.Changeset{} = changeset, _args) do
    Result.error(
      "Invalid arguments: " <> Jason.encode!(ChangesetJSON.error(%{changeset: changeset}))
    )
  end

  defp error(reason, _args), do: Result.error(inspect(reason))
end
