defmodule GoodFlowsWeb.Api.V1.DeploymentJSON do
  @moduledoc "Renders deployments and environments."

  alias GoodFlows.Deployments.Deployment

  @doc "Renders one page of deployments."
  def index(%{deployments: deployments, next_cursor: next_cursor}) do
    %{data: Enum.map(deployments, &data/1), next_cursor: next_cursor}
  end

  @doc "Renders one deployment."
  def show(%{deployment: deployment}), do: %{data: data(deployment)}

  @doc "Renders the project's environments with their current release."
  def environments(%{environments: environments}) do
    %{
      data:
        Enum.map(environments, fn env ->
          %{name: env.name, current: current(env.current)}
        end)
    }
  end

  defp current(nil), do: nil

  defp current(current),
    do: %{
      version: current.version,
      commit: current.commit,
      deployment_id: current.deployment_id,
      deployed_at: time(current.deployed_at)
    }

  defp data(%Deployment{} = deployment) do
    %{
      id: deployment.id,
      version: deployment.release.version,
      commit: deployment.release.commit,
      environment: deployment.environment,
      status: deployment.status,
      url: deployment.url,
      external_id: deployment.external_id,
      started_at: time(deployment.started_at),
      finished_at: time(deployment.finished_at)
    }
  end

  defp time(nil), do: nil
  defp time(datetime), do: DateTime.to_iso8601(datetime)
end
