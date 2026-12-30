defmodule GoodFlows.ProjectsArchiveRecomputeTest do
  # Verdict recomputes skip an archived project's change requests, and
  # unarchiving recomputes them.
  use GoodFlowsWeb.ConnCase, async: true

  import Ecto.Query, only: [where: 2]
  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.SpryFixtures

  alias GoodFlows.ChangeRequests
  alias GoodFlows.ChangeRequests.{ChangeRequest, Verdict}
  alias GoodFlows.ProjectEvents.Event
  alias GoodFlows.Projects
  alias GoodFlows.Repo

  setup :api_setup

  setup ctx do
    project = project_fixture(ctx.account, %{"slug" => "old-app"})
    %{"number" => number} = create_cr(ctx.sk_conn, "old-app")
    cr = Repo.get_by!(ChangeRequest, project_id: project.id, number: number)
    %{project: project, cr: cr}
  end

  defp computed_at(cr), do: Repo.get!(Verdict, cr.id).computed_at

  defp event_count(project),
    do: Repo.aggregate(where(Event, project_id: ^project.id), :count)

  test "background recomputes skip an archived project; unarchiving recomputes", ctx do
    assert ChangeRequests.recompute_project(ctx.project.id) == 1
    {:ok, archived} = Projects.archive_project(ctx.account, ctx.project)
    before = computed_at(ctx.cr)
    events = event_count(ctx.project)

    assert ChangeRequests.recompute_project(ctx.project.id) == 0
    {_count, failed} = ChangeRequests.recompute_active()
    refute Enum.any?(failed, &String.starts_with?(&1, "old-app#"))
    assert computed_at(ctx.cr) == before
    assert event_count(ctx.project) == events

    {:ok, _} = Projects.unarchive_project(ctx.account, archived)
    assert DateTime.compare(computed_at(ctx.cr), before) == :gt
  end

  test "a queued dependents recompute skips an archived project", ctx do
    Repo.update_all(where(ChangeRequest, id: ^ctx.cr.id), set: [dependencies: ["base-change"]])
    assert ChangeRequests.recompute_dependents(ctx.project.id, "base-change") == 1

    {:ok, _archived} = Projects.archive_project(ctx.account, ctx.project)
    before = computed_at(ctx.cr)
    events = event_count(ctx.project)

    assert ChangeRequests.recompute_dependents(ctx.project.id, "base-change") == 0
    assert computed_at(ctx.cr) == before
    assert event_count(ctx.project) == events
  end
end
