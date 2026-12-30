defmodule GoodFlowsWeb.Schemas.Question do
  @moduledoc "OpenAPI schema for a builder's question on a change request."
  require OpenApiSpex

  alias GoodFlowsWeb.Schemas.DecisionMaker
  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "Question",
    type: :object,
    required: [
      :id,
      :question,
      :recommendation,
      :risk,
      :state,
      :asked_by,
      :inserted_at,
      :answer
    ],
    properties: %{
      id: %Schema{type: :string},
      question: %Schema{type: :string},
      recommendation: %Schema{type: :string, nullable: true},
      risk: %Schema{
        type: :string,
        enum: ~w(ordinary risky),
        description:
          "The builder's label. `risky` is for public APIs and commands, stored data, " <>
            "security, and files the policy marks as sensitive."
      },
      state: %Schema{type: :string, enum: ~w(open answered)},
      asked_by: DecisionMaker,
      inserted_at: %Schema{type: :string, format: :"date-time"},
      answer: %Schema{
        type: :object,
        nullable: true,
        description: "Null while the question is `open`",
        required: [:answer, :note, :by_orchestrator, :answered_by, :answered_at],
        properties: %{
          answer: %Schema{type: :string},
          note: %Schema{type: :string, nullable: true},
          by_orchestrator: %Schema{
            type: :boolean,
            description: "Whether the answerer was the project's orchestrator when it answered"
          },
          answered_by: DecisionMaker,
          answered_at: %Schema{type: :string, format: :"date-time"}
        }
      }
    }
  })
end
