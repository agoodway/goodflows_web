defmodule GoodFlowsWeb.Schemas.ScenarioSetUploadRequest do
  @moduledoc "OpenAPI schema: A scenario set upload: the raw `qa-scenarios/2` Markdown file and one section digest per scenario."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "ScenarioSetUploadRequest",
    description:
      "A scenario set upload: the raw `qa-scenarios/2` Markdown file, one section digest per scenario, and optionally `approval`.",
    type: :object,
    required: [:content, :sections],
    additionalProperties: false,
    properties: %{
      approval: %Schema{
        type: :string,
        enum: ["change"],
        description:
          "Intent sets only: ask for the change's approval. The set is approved, credited " <>
            "to the approving move, when the version that move named holds the same " <>
            "`qa-scenarios.md` bytes or, under `scenarios.approver` `any`, a file this set " <>
            "only adds scenarios covering that version's delta requirements to; the " <>
            "response's `change_approval` says whether it was"
      },
      content: %Schema{
        type: :string,
        description:
          "The set file, byte for byte. Only its YAML front matter is read, except that a " <>
            "change approval splits its body to check that it only adds scenarios"
      },
      sections: %Schema{
        type: :array,
        maxItems: 200,
        items: %Schema{
          type: :object,
          required: [:id, :sha256],
          additionalProperties: false,
          properties: %{
            id: %Schema{
              oneOf: [%Schema{type: :integer, minimum: 1}, %Schema{type: :string}],
              description: "Scenario ID, compared in string form"
            },
            sha256: %Schema{type: :string, pattern: "^[0-9a-f]{64}$"}
          }
        }
      }
    }
  })
end
