defmodule GoodFlowsWeb.Api.V1.ProjectJSON do
  @moduledoc "Renders projects for the JSON API. Never includes `account_id`."

  alias GoodFlows.Projects.Project
  alias GoodFlowsWeb.Endpoint

  @fields [:id, :slug, :inserted_at, :updated_at] ++ Project.editable_fields()

  @doc "Renders a list of projects."
  def index(%{projects: projects, current_account: account}) do
    %{data: Enum.map(projects, &data(&1, account))}
  end

  @doc "Renders one project."
  def show(%{project: project, current_account: account}), do: %{data: data(project, account)}

  defp data(%Project{} = project, account) do
    public_url =
      if project.visibility == :public, do: "#{Endpoint.url()}/p/#{account.slug}/#{project.slug}"

    project |> Map.take(@fields) |> Map.put(:public_url, public_url)
  end
end
