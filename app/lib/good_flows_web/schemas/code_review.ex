defmodule GoodFlowsWeb.Schemas.CodeReview do
  @moduledoc "OpenAPI schema for a stored code review with its findings and report."
  require OpenApiSpex

  alias GoodFlowsWeb.Schemas.{CodeReviewFinding, CodeReviewParts}
  alias OpenApiSpex.Schema

  @properties Map.merge(CodeReviewParts.summary(), %{
                findings: %Schema{
                  type: :array,
                  nullable: true,
                  items: CodeReviewFinding,
                  description: "As sent. Null for public keys."
                },
                report: %Schema{
                  type: :string,
                  nullable: true,
                  description: "The Markdown report as sent. Null for public keys."
                }
              })

  OpenApiSpex.schema(%{
    title: "CodeReview",
    type: :object,
    required: Map.keys(@properties),
    properties: @properties
  })
end
