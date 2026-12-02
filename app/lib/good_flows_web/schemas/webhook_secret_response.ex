defmodule GoodFlowsWeb.Schemas.WebhookSecretResponse do
  @moduledoc "OpenAPI schema for one webhook with its new signing secret."
  require OpenApiSpex

  OpenApiSpex.schema(%{
    title: "WebhookSecretResponse",
    type: :object,
    required: [:data],
    properties: %{data: GoodFlowsWeb.Schemas.WebhookWithSecret}
  })
end
