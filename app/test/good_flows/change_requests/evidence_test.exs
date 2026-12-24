defmodule GoodFlows.ChangeRequests.EvidenceTest do
  @moduledoc """
  Child proof of a strict required call beyond the shared cases: the child
  must pair with the call and be stored in the same project, and a call
  that points back into its own tree proves nothing and terminates.
  """
  use GoodFlows.DataCase, async: true

  import GoodFlows.AccountsFixtures
  import GoodFlows.SpryFixtures

  alias GoodFlows.Accounts
  alias GoodFlows.ChangeRequests.Evidence
  alias GoodFlows.TrustedProducer
  alias GoodFlows.WorkflowRuns
  alias GoodFlows.WorkflowRuns.Run

  @e31 "test/support/fixtures/enforcement/cases/E31.json" |> File.read!() |> Jason.decode!()
  @root @e31["web"]["documents"]["root"]
  @child @e31["web"]["documents"]["child"]
  @commit @root["source"]["commit"]
  @policy %{effective: %{"evidence" => @e31["web"]["policies"]["strict_call"]["evidence"]}}

  setup do
    user = user_fixture()
    {:ok, account} = Accounts.create_account(user, %{name: "Evidence #{System.unique_integer()}"})
    account_user = Accounts.get_account_user(user, account)
    project = project_fixture(account)
    other = project_fixture(account)

    %{
      account: account,
      project: project,
      other: other,
      key: key(account_user, project),
      other_key: key(account_user, other)
    }
  end

  defp key(account_user, project) do
    {key, _token} =
      api_key_fixture(account_user, %{type: :private, name: TrustedProducer.name_for(project.id)})

    key
  end

  defp store!(ctx, project, key, document) do
    assert {:ok, %{duplicate: false}} = WorkflowRuns.ingest(ctx.account, project, key, document)
  end

  defp backend(ctx) do
    owner = %{account_id: ctx.account.id, project_id: ctx.project.id}
    Evidence.select(owner, @commit, @policy)["backend"]
  end

  test "a paired child proves the call; a mismatched caller or another project does not", ctx do
    store!(ctx, ctx.project, ctx.key, @root)
    store!(ctx, ctx.other, ctx.other_key, @child)
    assert %{"state" => "unqualified", "detail" => "child_proof_incomplete"} = backend(ctx)

    store!(ctx, ctx.project, ctx.key, Map.put(@child, "caller_job", "lint"))
    assert %{"state" => "unqualified", "detail" => "child_proof_incomplete"} = backend(ctx)
  end

  test "a call that names its own root as child proves nothing", ctx do
    results =
      Enum.map(@root["results"], fn
        %{"name" => "checks"} = call -> Map.put(call, "child_run_id", @root["run_id"])
        result -> result
      end)

    store!(ctx, ctx.project, ctx.key, Map.put(@root, "results", results))
    assert %{"state" => "unqualified", "detail" => "child_proof_incomplete"} = backend(ctx)
  end

  test "a cycle of calls between children terminates without proof", ctx do
    root_id = @root["run_id"]
    child_id = @child["run_id"]
    store!(ctx, ctx.project, ctx.key, @root)

    looping =
      Map.put(@child, "results", [
        %{
          "name" => "again",
          "workflow" => "suite",
          "child_run_id" => child_id,
          "status" => "passed",
          "exit_code" => nil,
          "command" => nil,
          "error" => nil,
          "duration_ms" => 10,
          "started" => true,
          "executed" => true,
          "blocked_ms" => 0,
          "queued_ms" => 0
        }
      ])

    store!(ctx, ctx.project, ctx.key, looping)
    assert %{"state" => "unqualified", "detail" => "child_proof_incomplete"} = backend(ctx)
    assert root_id != child_id
  end

  test "eligibility judges one run without a policy", ctx do
    store!(ctx, ctx.project, ctx.key, @root)
    store!(ctx, ctx.project, ctx.key, @child)

    run = fn id -> Repo.get_by!(Run, project_id: ctx.project.id, run_id: id) end
    assert Evidence.eligibility(run.(@root["run_id"])) == {:eligible, nil}
    assert Evidence.eligibility(run.(@child["run_id"])) == {:informational, "child"}

    {:ok, _revoked} = Accounts.revoke_api_key(ctx.key)
    assert Evidence.eligibility(run.(@root["run_id"])) == {:ineligible, "untrusted_producer"}
  end
end
