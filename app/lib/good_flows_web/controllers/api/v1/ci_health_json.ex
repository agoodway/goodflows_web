defmodule GoodFlowsWeb.Api.V1.CiHealthJSON do
  @moduledoc "Renders the CI health of one workflow. Its environments are rendered as read."

  @doc "Renders a `GoodFlows.CiHealth.health()`."
  def show(%{health: health}) do
    %{
      data: %{
        current: window(health.current),
        previous: window(health.previous),
        environments: health.environments
      }
    }
  end

  defp window(window) do
    %{window | from: DateTime.to_iso8601(window.from), to: DateTime.to_iso8601(window.to)}
  end
end
