defmodule GoodFlowsWeb.Schemas.MergeApprovalRequest do
  @moduledoc "OpenAPI schema for approving a merge."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "MergeApprovalRequest",
    description:
      "An object holding nothing or a `note` of 1 to 10,000 UTF-8 bytes that is not only " <>
        "whitespace. A null `note` counts as absent. Any other key is `422`.",
    type: :object,
    additionalProperties: false,
    properties: %{
      note: %Schema{type: :string, minLength: 1, maxLength: 10_000, nullable: true}
    }
  })
end
