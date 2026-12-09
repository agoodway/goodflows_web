defmodule GoodFlowsWeb.Api.V1.ChangeTagJSON do
  @moduledoc "Renders tags (`GoodFlowsWeb.Schemas.ChangeTag`) as their `name` and `color`."

  alias GoodFlows.ChangeTags.Tag

  @doc "Renders one tag."
  def show(%{tag: tag}), do: %{data: tag(tag)}

  @doc "Renders a list of tags."
  def index(%{tags: tags}), do: %{data: Enum.map(tags, &tag/1)}

  defp tag(%Tag{} = tag), do: %{name: tag.name, color: tag.color}
end
