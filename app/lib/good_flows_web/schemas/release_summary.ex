defmodule GoodFlowsWeb.Schemas.ReleaseSummary do
  @moduledoc "OpenAPI schema: one release in a list."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "ReleaseSummary",
    description: "One release of a project, without its notes and files.",
    type: :object,
    required: [:version, :commit, :status, :published_at, :inserted_at, :file_count],
    properties: %{
      version: %Schema{type: :string},
      commit: %Schema{type: :string, description: "40 or 64 lowercase hex characters"},
      status: %Schema{type: :string, enum: ~w(draft published)},
      published_at: %Schema{type: :string, format: :"date-time", nullable: true},
      inserted_at: %Schema{type: :string, format: :"date-time"},
      file_count: %Schema{type: :integer, minimum: 0, maximum: 100}
    }
  })
end
