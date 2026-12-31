defmodule GoodFlowsWeb.Schemas.Verdict do
  @moduledoc "OpenAPI schema for a change request verdict."
  require OpenApiSpex

  alias GoodFlowsWeb.Schemas.{VerdictReason, WorkflowEvidence}
  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "Verdict",
    description: "Act on a verdict only while its `head` and `policy_version` are still current.",
    type: :object,
    required: [:state, :head, :policy_version, :reasons, :inputs, :review, :computed_at],
    properties: %{
      state: %Schema{type: :string, enum: ~w(pending blocked needs_review mergeable)},
      head: %Schema{type: :string, nullable: true},
      policy_version: %Schema{type: :integer, minimum: 0},
      reasons: %Schema{type: :array, items: VerdictReason},
      inputs: %Schema{
        type: :object,
        description:
          "Digests of the inputs. Other keys (`git_facts`, `claims`, `required_workflows`, " <>
            "`approved_intent_digest`, `diff_baseline_digest`, `counted_runs`, " <>
            "`feature_index_version`, `dependencies`) are as before. `workflow_evidence` and " <>
            "`resolution_workflow_evidence` are absent on a verdict stored before they existed, " <>
            "and so is `code_review`.",
        properties: %{
          code_review: %Schema{
            type: :string,
            format: :uuid,
            nullable: true,
            description:
              "The `review_id` of the code review that decides: the newest one of committed " <>
                "code (`dirty` false), on any commit, whether or not the policy asks for " <>
                "reviews. Null when no review counts."
          },
          workflow_evidence: %Schema{
            type: :object,
            additionalProperties: WorkflowEvidence,
            description:
              "Each required workflow (key) assessed on the head: the run that decides it " <>
                "and how it stands. Empty when the policy requires no workflow or the change " <>
                "request has no head."
          },
          resolution_workflow_evidence: %Schema{
            type: :object,
            nullable: true,
            additionalProperties: WorkflowEvidence,
            description:
              "The same assessments on the applying merge resolution's commit. Null when " <>
                "no resolution applies."
          }
        }
      },
      scenarios: %Schema{
        type: :object,
        description:
          "Per set (`intent`, `diff`, null when absent): `version`, `digest`, `approved`, " <>
            "`graded`, and per scenario `id`, `priority`, `result` and the `run_id` it came " <>
            "from. The diff set also has `accepted` (its digest's latest decision is " <>
            "`approve`) and `baseline_version` (the newest accepted diff version, else 1). " <>
            "`approved` is absent when the policy's `scenarios.require_approved_intent` is false",
        properties: %{
          intent: %Schema{type: :object, nullable: true},
          diff: %Schema{type: :object, nullable: true}
        }
      },
      coverage: %Schema{
        type: :object,
        description:
          "Feature index `version`, `unmapped_areas` (changed paths) and mapped `features` " <>
            "(`id`, `driven`). Public keys see `unmapped_areas` and feature `id` as null.",
        properties: %{
          version: %Schema{type: :integer, nullable: true},
          unmapped_areas: %Schema{type: :array, items: %Schema{type: :string}, nullable: true},
          features: %Schema{
            type: :array,
            items: %Schema{
              type: :object,
              properties: %{
                id: %Schema{type: :string, nullable: true},
                driven: %Schema{type: :boolean}
              }
            }
          }
        }
      },
      counted_runs: %Schema{
        type: :array,
        items: %Schema{type: :string},
        description: "Verification run IDs that counted for this verdict"
      },
      review: %Schema{
        type: :object,
        description:
          "The number of review packet `items` at the head, how many are `cleared` " <>
            "(a current `approve` or `choose` answer at the head), and how many have " <>
            "`requested_changes` (a current `request_change` or `reject` answer at the head). " <>
            "A `needs_review` verdict with `requested_changes` above 0 is `blocked`, with " <>
            "its reasons unchanged. A `scenario_set_approval` item is counted in `items` but " <>
            "never in `cleared` or `requested_changes`: the set's approval removes it. " <>
            "`requested_changes` is 0 on a verdict stored before the count existed.",
        required: [:items, :cleared, :requested_changes],
        properties: %{
          items: %Schema{type: :integer},
          cleared: %Schema{type: :integer},
          requested_changes: %Schema{type: :integer}
        }
      },
      computed_at: %Schema{type: :string, format: :"date-time"}
    }
  })
end
