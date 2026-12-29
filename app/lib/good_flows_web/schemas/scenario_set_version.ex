defmodule GoodFlowsWeb.Schemas.ScenarioSetVersion do
  @moduledoc "OpenAPI schema: One version of an intent or diff set."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "ScenarioSetVersion",
    description:
      "One version of an intent or diff set. Public keys see `content`, `front_matter` and `sections` as null; `scenarios` keeps IDs and priorities.",
    type: :object,
    required: [:source, :version, :digest, :inserted_at, :scenarios],
    properties: %{
      source: %Schema{type: :string, enum: ~w(intent diff)},
      version: %Schema{type: :integer, minimum: 1},
      digest: %Schema{type: :string, description: "Lowercase hex SHA-256 of `content`"},
      approved: %Schema{
        type: :boolean,
        description:
          "An intent version whose digest's latest decision is `approve`; false for diff. " <>
            "Absent when the policy's `scenarios.require_approved_intent` is false"
      },
      accepted: %Schema{
        type: :boolean,
        description:
          "The digest's latest decision is `approve`. Equals `approved` for intent; a diff " <>
            "version is accepted only through `diff_set_weakened` review answers. Absent on " <>
            "intent versions when the policy's `scenarios.require_approved_intent` is false"
      },
      inserted_at: %Schema{type: :string, format: :"date-time"},
      scenarios: %Schema{
        type: :array,
        items: %Schema{
          type: :object,
          properties: %{
            id: %Schema{type: :string},
            priority: %Schema{type: :string, enum: ~w(must should could)}
          }
        }
      },
      content: %Schema{type: :string, nullable: true},
      front_matter: %Schema{type: :object, nullable: true},
      sections: %Schema{type: :array, items: %Schema{type: :object}, nullable: true},
      decisions: %Schema{type: :array, items: GoodFlowsWeb.Schemas.ScenarioSetDecision},
      duplicate: %Schema{
        type: :boolean,
        description: "On uploads: the digest equals the current version's"
      },
      change_approval: %Schema{
        type: :object,
        description:
          "On uploads with `approval` only: whether the change approval stands, and why not",
        required: [:recorded],
        additionalProperties: false,
        properties: %{
          recorded: %Schema{type: :boolean},
          added: %Schema{
            type: :array,
            items: %Schema{type: :string},
            description:
              "Only when `recorded` is true: the ids of the scenarios the standing change " <>
                "approval recorded as added to the approved file, in the set's order; empty " <>
                "when there are none"
          },
          reason: %Schema{
            type: :string,
            enum:
              ~w(digest_rejected no_approved_change_version content_differs approver_forbidden),
            description:
              "Only when `recorded` is false: the digest's latest decision is a rejection; " <>
                "the change has no approving move behind an approved or archived version; " <>
                "the file differs from the approved file and does not only add covering " <>
                "scenarios to it, adds scenarios while `scenarios.approver` is not `any`, or " <>
                "has a stored section digest that does not match its section; or " <>
                "`scenarios.approver` refuses " <>
                "the mover, whose membership is gone or whose key is revoked or expired"
          }
        }
      }
    }
  })
end
