defmodule GoodFlowsWeb.VerifyRunArtifactController do
  @moduledoc """
  Evidence files for the change request page: redirects a member of
  the account to a presigned download of one artifact of a `final` verify
  run of the project. With `download=1` the browser saves the file under
  the name it had in the run; without it, the browser shows the file when
  it can. The URL is presigned per request and never rendered
  into a page or logged. An unknown project, run or artifact, a run that
  is not `final` and an expired artifact are `404`. The router's
  `:load_account` plug sends non-members to `/dashboard` before this runs.
  """
  use GoodFlowsWeb, :controller

  alias GoodFlows.Projects
  alias GoodFlows.VerifyRuns
  alias GoodFlows.VerifyRuns.{Artifact, Run}

  @doc "Redirects to the artifact's presigned URL, or responds 404."
  def show(conn, %{"slug" => slug, "run_id" => run_id, "artifact_id" => artifact_id} = params) do
    with {:ok, project} <- Projects.get_project(conn.assigns.current_account, slug),
         {:ok, %Run{status: "final"} = run} <- VerifyRuns.get(project, run_id),
         %Artifact{expired: false} = artifact <-
           Enum.find(run.artifacts, &(&1.artifact_id == artifact_id)) do
      redirect(conn, external: VerifyRuns.download(artifact, save_as(params, run)).url)
    else
      _not_downloadable ->
        conn
        |> put_status(:not_found)
        |> put_view(html: GoodFlowsWeb.ErrorHTML)
        |> render(:"404")
    end
  end

  defp save_as(%{"download" => "1", "artifact_id" => id}, run) do
    %{"path" => path} = Enum.find(run.document["artifacts"], &(&1["id"] == id))
    [save_as: Path.basename(path)]
  end

  defp save_as(_params, _run), do: []
end
