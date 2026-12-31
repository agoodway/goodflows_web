defmodule GoodFlowsWeb.Schemas.StoredChangeVersion do
  @moduledoc """
  OpenAPI schema: one stored change version without its files.
  `properties/0` and `required/0` are shared with the responses that add
  fields to it.
  """
  require OpenApiSpex

  alias GoodFlows.StoredChanges.Change
  alias GoodFlowsWeb.Schemas.{StoredChangeSource, StoredChangeValidation, WorkflowRunParts}
  alias OpenApiSpex.Schema

  @properties %{
    change_id: %Schema{type: :string, pattern: "^[a-z0-9][a-z0-9-]*$", maxLength: 64},
    version: %Schema{type: :integer, minimum: 1},
    archived: %Schema{
      type: :boolean,
      description: "True only for the version an archive push stored"
    },
    approved: %Schema{type: :boolean, description: "True only for the change's approved_version"},
    type: %Schema{
      type: :string,
      enum: Change.types(),
      description:
        "What kind of work the change is, from `change.md`; `feature` when it names no known " <>
          "type, and for versions stored before types were read"
    },
    size: %Schema{type: :string, enum: ~w(small project), nullable: true},
    door: %Schema{type: :string, enum: ~w(one_way two_way), nullable: true},
    capabilities: %Schema{type: :array, items: %Schema{type: :string}, nullable: true},
    depends_on: %Schema{type: :array, items: %Schema{type: :string}, nullable: true},
    pushed_at: %Schema{type: :string, format: :"date-time"},
    validation: %Schema{
      allOf: [StoredChangeValidation],
      nullable: true,
      description: "The version's latest validation result; null for a version not validated"
    },
    source: StoredChangeSource,
    pushed_by: %Schema{
      type: :object,
      nullable: true,
      description: "Null for public keys; `user_id` null once the membership is gone",
      properties: %{user_id: %Schema{type: :string, nullable: true}}
    }
  }

  @required [
    :change_id,
    :version,
    :archived,
    :approved,
    :type,
    :size,
    :door,
    :capabilities,
    :depends_on,
    :pushed_at,
    :source,
    :pushed_by,
    :validation
  ]

  @doc "The version's properties."
  @spec properties() :: map()
  def properties, do: @properties

  @doc "The version's required properties."
  @spec required() :: [atom()]
  def required, do: @required

  @doc """
  The version's properties, each nullable but `type`, for the read of a
  change that has no version yet.
  """
  @spec nullable_properties() :: map()
  def nullable_properties do
    Map.new(@properties, fn
      {:type, schema} -> {:type, schema}
      {key, %Schema{} = schema} -> {key, %{schema | nullable: true}}
      {key, module} -> {key, %Schema{allOf: [module], nullable: true}}
    end)
  end

  @doc """
  The `links` property of the change and version reads: the workflow-run
  `links` object, as given in `change.md`, or null.
  """
  @spec links() :: Schema.t()
  def links do
    %{
      WorkflowRunParts.document().properties["links"]
      | nullable: true,
        description:
          "`links` from `change.md`'s front matter, as given, when it passes every rule a " <>
            "workflow run's `links` passes; null when it is missing or breaks any of them, " <>
            "and for versions stored before links were read"
    }
  end

  OpenApiSpex.schema(%{
    title: "StoredChangeVersion",
    description:
      "One version: `size`, `door`, `capabilities` and `depends_on` are read from " <>
        "`change.md` and null when missing or malformed.",
    type: :object,
    required: @required,
    properties: @properties
  })
end
