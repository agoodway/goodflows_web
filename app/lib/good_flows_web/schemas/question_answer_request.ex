defmodule GoodFlowsWeb.Schemas.QuestionAnswerRequest do
  @moduledoc "OpenAPI schema for answering a question."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "QuestionAnswerRequest",
    description:
      "Each text is 1 to 10,000 UTF-8 bytes and not only whitespace. A null `note` counts " <>
        "as absent. Any other key is `422`.",
    type: :object,
    required: [:answer],
    additionalProperties: false,
    properties: %{
      answer: %Schema{type: :string, minLength: 1, maxLength: 10_000},
      note: %Schema{type: :string, minLength: 1, maxLength: 10_000, nullable: true}
    }
  })
end
