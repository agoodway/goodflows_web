defmodule GoodFlows.ChangeTags.Tag do
  @moduledoc """
  A tag of a project (`project_tags`): a `name`, unique in the project
  ignoring case and stored trimmed, and a `color` from `colors/0`. Stored
  changes link to tags through `stored_change_tags`; deleting a tag deletes
  its links, and deleting the project deletes its tags.
  """
  use Ecto.Schema

  alias GoodFlows.Projects.Project

  @type t :: %__MODULE__{}

  @colors ~w(gray red orange yellow green teal blue purple pink)

  @doc "Every tag color, `gray` (the default) first."
  @spec colors() :: [String.t()]
  def colors, do: @colors

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "project_tags" do
    field :name, :string
    field :color, :string, default: "gray"

    belongs_to :project, Project

    timestamps(type: :utc_datetime_usec)
  end
end
