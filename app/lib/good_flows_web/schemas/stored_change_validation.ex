defmodule GoodFlowsWeb.Schemas.StoredChangeValidation do
  @moduledoc "OpenAPI schema: a stored change version's validation result."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  @problem %Schema{
    type: :object,
    required: [:path, :message],
    properties: %{
      path: %Schema{
        type: :string,
        nullable: true,
        description:
          "The file within the change, such as specs/stored-changes/spec.md; null for a " <>
            "problem about no single file"
      },
      message: %Schema{type: :string, description: "A line number, when any, is in the message"}
    }
  }

  OpenApiSpex.schema(%{
    title: "StoredChangeValidation",
    description:
      "goodflows 0.15.0's `goodflows change validate` rules, with the rules of the change's " <>
        "`type`, applied on the server against the " <>
        "project's specs snapshot. `errors` and `warnings` hold at most 200 each, in 0.15.0's " <>
        "order; `errors_total` and `warnings_total` count them all. `specs_commit` is the " <>
        "snapshot used, null when the project had none.",
    type: :object,
    required: ~w(valid errors warnings errors_total warnings_total specs_commit validated_at)a,
    properties: %{
      valid: %Schema{type: :boolean},
      errors: %Schema{type: :array, items: @problem, maxItems: 200},
      warnings: %Schema{type: :array, items: @problem, maxItems: 200},
      errors_total: %Schema{type: :integer, minimum: 0},
      warnings_total: %Schema{type: :integer, minimum: 0},
      specs_commit: %Schema{type: :string, nullable: true},
      validated_at: %Schema{type: :string, format: :"date-time"}
    }
  })
end
