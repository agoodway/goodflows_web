defmodule GoodFlowsWeb.Schemas.ReviewItem do
  @moduledoc "OpenAPI schema for one review packet item."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "ReviewItem",
    description: """
    One reason that needs a person. `id` is `<rule>:<sha256 of the subject's canonical
    JSON>` (a `sensitive_path` item's digest covers its glob and the `blob` of each
    matched file that has one, else the matched paths) and identifies the item only
    together with the head it was read at.
    `data` per kind:

    - `scenario_set_approval`: `digest`, `version`, `approved_digest` (last approved, or
      null), `changes` (weakening first)
    - `diff_only_set`: `digest`, `version` (the graded diff version), `graded` (whether
      that version names the head), `revision`, `scenarios` (`id`, `priority`, `result`,
      `run_id`). A new diff version supersedes its answer
    - `diff_set_weakened`: `id`, `change` (`removed` or `demoted`), `from_priority`,
      `to_priority`, `version` and `digest` (the current diff version), `baseline`
      (`version`, `digest`), `edited_musts` (IDs that are `must` in both versions with a
      different section digest). Answers are `approve` or `reject` under
      `scenarios.approver`; approving every one accepts the diff digest
    - `failed_scenario`: `id`, `priority`, `digest`, `run_id`, `commit`, `failed_step`,
      `reason`, `artifacts`
    - `not_run`: `id`, `priority`, `digest`, `run_id`, `reason`
    - `spec_gap`: `capability`, `requirement`, `scenario`, `digest`, `version`,
      `covering_claims` (`fact`, `proof`, `evidence`)
    - `one_way_door`: `door_reason`, `reach`, `decisions` (`id`, `path`, `hunk`, `note`)
    - `unproven_claim`: `min_proof_level`, `claims` (`fact`, `location`, `proof`,
      `evidence`, `covers`)
    - `open_item`: `risk`, `location`, `affected`
    - `question`: `id`, `text`, `options`, `recommendation`
    - `sensitive_path`: `glob`, `files` (`path`, `old_path`, `additions`, `deletions`),
      `decisions`
    - `size`: `limit`, `changed_files`, `changed_lines`, `max_changed_files`,
      `max_changed_lines`
    - `unmapped_area`: `paths`, `feature_index_version`
    - `undriven_feature`: `id`, `title`, `paths`
    - `merge_conflict_resolved`: `glob`, or the feature's `id` and `title`, the matched
      resolved `paths`, and the resolution's `commit`, `base` and `patch_id`
    - `code_review`: the review's `review_id`, `commit`, `dirty`, `outcome`, `reviewer`
      (`name`, `model` when given; self-reported) and `finding_counts` (`blocker`,
      `should_fix`, `note`), and `failed_reviews` (how many reviews of committed code
      failed since the last one that said `ship`). Read the findings from the review

    Each artifact has `id`, `content_type`, `size`, `url` and `expires_at` (a GET URL
    presigned on this read, valid 15 minutes; null without object storage) and
    `expired` (true, with no URL, once retention deleted the object).
    """,
    type: :object,
    required: [:id, :kind, :rule, :subject, :message, :data, :answers, :answer, :earlier_answer],
    properties: %{
      id: %Schema{type: :string},
      kind: %Schema{
        type: :string,
        enum: ~w(scenario_set_approval diff_only_set diff_set_weakened failed_scenario not_run
          spec_gap one_way_door unproven_claim open_item question sensitive_path size
          unmapped_area undriven_feature merge_conflict_resolved code_review)
      },
      rule: %Schema{type: :string},
      subject: %Schema{type: :array, items: %Schema{type: :string}},
      message: %Schema{type: :string},
      data: %Schema{type: :object},
      answers: %Schema{
        type: :array,
        items: %Schema{type: :string, enum: ~w(approve reject request_change choose)}
      },
      answer: %Schema{
        type: :object,
        nullable: true,
        description: "The current answer at the head (a `ReviewAnswer`), or null"
      },
      earlier_answer: %Schema{
        type: :object,
        nullable: true,
        description:
          "Null when no current answer to the same item `id` exists at another head. " <>
            "Otherwise the most recently stored one (`answer`, a `ReviewAnswer` with its own " <>
            "`head`), which never counts, and whether it can be re-applied at this head " <>
            "through `POST .../review/reapply`",
        required: [
          :answer,
          :reapplicable,
          :not_reapplicable_reason,
          :changed_since,
          :content_changed
        ],
        properties: %{
          answer: GoodFlowsWeb.Schemas.ReviewAnswer,
          reapplicable: %Schema{
            type: :boolean,
            description:
              "True when the kind is none of `scenario_set_approval`, `diff_set_weakened` and " <>
                "`diff_only_set`, the answer is `approve` or `choose`, a chosen option is " <>
                "still offered, and no answer to the item was ever stored at this head"
          },
          not_reapplicable_reason: %Schema{
            type: :string,
            nullable: true,
            enum: ["kind", "answer", "option_removed", "answered_at_head", nil],
            description: "The first failing check, in this order; null when `reapplicable`"
          },
          changed_since: %Schema{
            type: :object,
            nullable: true,
            description:
              "Null unless the earlier answer's head is a commit of this head's Git facts. " <>
                "`commits` is the number of commits after it; `item_paths` are an " <>
                "`open_item`'s location without its `:<line>` suffix or a `sensitive_path` " <>
                "item's matched paths (null for other kinds); `item_paths_changed` is whether " <>
                "the later commits changed any of them (`path` or `old_path`), null without " <>
                "item paths or when an `open_item`'s location names no path in the Git facts",
            required: [:commits, :item_paths, :item_paths_changed],
            properties: %{
              commits: %Schema{type: :integer, minimum: 0},
              item_paths: %Schema{
                type: :array,
                nullable: true,
                items: %Schema{type: :string}
              },
              item_paths_changed: %Schema{type: :boolean, nullable: true}
            }
          },
          content_changed: %Schema{
            type: :boolean,
            nullable: true,
            description:
              "Whether the item's content differs from when the earlier answer was given, " <>
                "as carried answers compare it; null when that answer recorded no content"
          }
        }
      }
    }
  })
end
