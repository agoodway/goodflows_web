defmodule GoodFlowsWeb.Schemas.StoredChangeWorkFields do
  @moduledoc """
  The work fields a stored change read and list row carry, as OpenAPI properties.
  """

  alias GoodFlowsWeb.Schemas.{ChangeTag, StoredChangeAssignee, StoredChangePriority}
  alias OpenApiSpex.Schema

  @doc "The names of the work fields."
  def required, do: [:assignee, :priority, :tags, :updated_at]

  @doc "The work fields' properties."
  def properties do
    %{
      assignee: StoredChangeAssignee,
      priority: StoredChangePriority,
      tags: %Schema{
        type: :array,
        items: ChangeTag,
        description: "The change's tags, by name ignoring case"
      },
      updated_at: %Schema{
        type: :string,
        format: :"date-time",
        description: "The time of the change's last field edit, push or move"
      }
    }
  end
end
