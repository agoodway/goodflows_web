defmodule GoodFlowsWeb.Schemas.StoredChangeValidationResponse do
  @moduledoc "OpenAPI schema: the result of validating files without storing them."
  require OpenApiSpex

  alias GoodFlowsWeb.Schemas.StoredChangeValidation

  OpenApiSpex.schema(%{
    title: "StoredChangeValidationResponse",
    type: :object,
    required: [:data],
    properties: %{data: StoredChangeValidation}
  })
end
