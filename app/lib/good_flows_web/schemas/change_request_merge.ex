defmodule GoodFlowsWeb.Schemas.ChangeRequestMerge do
  @moduledoc "OpenAPI schema for a recorded merge and the verdict at its head."
  require OpenApiSpex

  alias GoodFlowsWeb.Schemas.VerdictReason
  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "ChangeRequestMerge",
    description: "Written once when the merge is reported; never changes afterwards.",
    type: :object,
    nullable: true,
    required: [
      :merged_commit,
      :target_branch,
      :merged_at,
      :head,
      :verdict_state,
      :policy_version,
      :reasons,
      :merged_without_mergeable_verdict,
      :merged_without_lease,
      :head_count,
      :fix_iterations,
      :conflict_resolved,
      :resolution
    ],
    properties: %{
      merged_commit: %Schema{type: :string},
      target_branch: %Schema{type: :string},
      merged_at: %Schema{type: :string, format: :"date-time"},
      head: %Schema{type: :string, nullable: true},
      verdict_state: %Schema{type: :string, enum: ~w(pending blocked needs_review mergeable)},
      policy_version: %Schema{type: :integer, minimum: 0},
      reasons: %Schema{type: :array, items: VerdictReason},
      merged_without_mergeable_verdict: %Schema{type: :boolean},
      merged_without_lease: %Schema{
        type: :boolean,
        description:
          "True unless the report named the change request's active, unexpired merge lease"
      },
      head_count: %Schema{
        type: :integer,
        minimum: 0,
        nullable: true,
        description:
          "Distinct heads with Git facts at the merge; null for a merge recorded before it existed"
      },
      fix_iterations: %Schema{
        type: :integer,
        minimum: 0,
        nullable: true,
        description:
          "Head changes of kind fast_forward or rewrite away from a head whose verdict was " <>
            "blocked or needs_review; null when part of the history predates the count"
      },
      conflict_resolved: %Schema{
        type: :boolean,
        nullable: true,
        description:
          "True when a reported merge conflict resolution applied at merge, false otherwise; " <>
            "null for a merge recorded before it existed"
      },
      resolution: %Schema{
        type: :object,
        nullable: true,
        description:
          "The resolution that applied at merge, or null. Its commit can differ from " <>
            "merged_commit. paths is null for a public key.",
        required: [:commit, :base, :paths, :patch_id],
        properties: %{
          commit: %Schema{type: :string},
          base: %Schema{type: :string},
          paths: %Schema{type: :array, items: %Schema{type: :string}, nullable: true},
          patch_id: %Schema{type: :string, nullable: true}
        }
      }
    }
  })
end
