defmodule GoodFlowsWeb.Schemas.CodeReviewParts do
  @moduledoc "The properties the code review schemas share."

  alias GoodFlows.CodeReviews.Document
  alias GoodFlowsWeb.Schemas.DecisionMaker
  alias OpenApiSpex.Schema

  @doc "The reviewer a document names. Option `nullable: true` for responses."
  @spec reviewer(keyword()) :: Schema.t()
  def reviewer(opts \\ []) do
    nullable? = Keyword.get(opts, :nullable, false)

    %Schema{
      type: :object,
      nullable: nullable?,
      description:
        "Who reviewed, as the review says; the server cannot check it. Each value is 1 to " <>
          "128 UTF-8 bytes, not blank and without control characters. `model` is left out, " <>
          "never null, when there is none." <>
          if(nullable?, do: " The whole object is null for public keys.", else: ""),
      required: [:name],
      additionalProperties: false,
      properties: %{
        name: %Schema{type: :string, minLength: 1, maxLength: 128},
        model: %Schema{type: :string, minLength: 1, maxLength: 128}
      }
    }
  end

  @doc "What a list says about a stored review; every property is required."
  @spec summary() :: %{atom() => Schema.t()}
  def summary do
    count = %Schema{type: :integer, minimum: 0, maximum: Document.max_findings()}
    decision_maker = DecisionMaker.schema()

    %{
      review_id: %Schema{type: :string, format: :uuid},
      commit: %Schema{type: :string, description: "The full reviewed commit"},
      dirty: %Schema{
        type: :boolean,
        description: "Whether the reviewed code included uncommitted changes"
      },
      covers_head: %Schema{
        type: :boolean,
        description:
          "Whether the review read committed code that is still the current head: its commit " <>
            "is the head, or every later commit changes only files the policy's " <>
            "`evidence.ignore_paths` and `builtin_ignore_paths` match. The policy is the one " <>
            "the stored verdict used, so the answer stays after merge or close."
      },
      outcome: %Schema{type: :string, enum: Document.outcomes()},
      reviewer: reviewer(nullable: true),
      finding_counts: %Schema{
        type: :object,
        required: [:blocker, :should_fix, :note],
        properties: %{blocker: count, should_fix: count, note: count}
      },
      # OpenAPI 3.0 applies `nullable` only beside a `type`, so this repeats
      # the DecisionMaker object instead of referring to it.
      posted_by: %Schema{
        type: :object,
        nullable: true,
        required: decision_maker.required,
        properties: decision_maker.properties,
        description:
          "The member and key that posted the review, each null once that member left the " <>
            "account or that key was deleted. The whole object is null for public keys."
      },
      inserted_at: %Schema{
        type: :string,
        format: :"date-time",
        description: "When the server stored the review"
      }
    }
  end
end
