defmodule GoodFlowsWeb.Schemas.ReviewPolicyDocument do
  @moduledoc "OpenAPI schema for a `review-policy/1` document."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  @outcome %Schema{type: :string, enum: ~w(needs_review blocked ignore)}
  @review %Schema{type: :string, enum: ~w(needs_review ignore)}
  @answers ~w(none ordinary any)

  OpenApiSpex.schema(%{
    title: "ReviewPolicyDocument",
    description:
      "Every section and key except `format` may be omitted and takes its version 0 " <>
        "value; `orchestrator.user_id` has none and stays left out. Unknown keys and " <>
        "nulls are `422`.",
    type: :object,
    additionalProperties: false,
    required: [:format],
    properties: %{
      format: %Schema{type: :string, enum: ["review-policy/1"]},
      scenarios: %Schema{
        type: :object,
        additionalProperties: false,
        properties: %{
          require_approved_intent: %Schema{type: :boolean},
          should_failures: @review,
          spec_gaps: @review,
          approver: %Schema{type: :string, enum: ~w(any other_member admin)},
          diff_only: %Schema{
            type: :string,
            enum: ~w(needs_review weakening ignore),
            description:
              "With `require_approved_intent` true, how a change request with only a diff " <>
                "set is reviewed: `needs_review` on every head, `weakening` only when the " <>
                "diff set removes or demotes a Must of its baseline, or `ignore`"
          }
        }
      },
      evidence: %Schema{
        type: :object,
        additionalProperties: false,
        properties: %{
          required_workflows: %Schema{type: :array, maxItems: 32, items: %Schema{type: :string}},
          required_jobs: %Schema{
            type: :object,
            additionalProperties: %Schema{
              type: :array,
              minItems: 1,
              maxItems: 64,
              uniqueItems: true,
              items: %Schema{type: :string, minLength: 1, maxLength: 64}
            },
            description:
              "Opt-in job floors, absent by default. When set, its keys are exactly the " <>
                "workflows in `required_workflows` (any other key set is `422` at " <>
                "`policy.evidence.required_jobs`), each with 1 to 64 distinct job names " <>
                "that must pass in that workflow. A workflow with a floor is judged by the " <>
                "strict evidence rule: only a clean, enforced, complete `full` root run from " <>
                "a producer the server verifies counts. Strict floors are advisory (never " <>
                "qualify) while `strict_authorization` is `unavailable`"
          },
          ignore_paths: %Schema{
            type: :array,
            maxItems: 100,
            items: %Schema{type: :string},
            description:
              "Globs of files that need no evidence. They also decide whether review " <>
                "answers carry to a new head: answers carry across commits that touch only " <>
                "these paths, the built-in ignore paths, goodflows/changes/** and " <>
                "goodflows/specs/**, unless a `paths` glob whose outcome is not `ignore` " <>
                "matches one of the files"
          }
        }
      },
      claims: %Schema{
        type: :object,
        additionalProperties: false,
        properties: %{
          one_way_door: @outcome,
          min_proof_level: %Schema{type: :string, enum: ~w(stated pointed walked ran)},
          open_items: @outcome
        }
      },
      paths: %Schema{
        type: :array,
        maxItems: 100,
        description:
          "`**` matches whole segments, `*` within a segment, `?` one character; " <>
            "`[ ] { } \\` are rejected. The server also applies the version's " <>
            "`builtin_paths` (root `goodflows.toml` needs review); an entry with exactly " <>
            "the same glob replaces a built-in entry, whatever its outcome",
        items: %Schema{
          type: :object,
          additionalProperties: false,
          properties: %{
            glob: %Schema{type: :string, minLength: 1, maxLength: 1024},
            outcome: @outcome
          }
        }
      },
      size: %Schema{
        type: :object,
        additionalProperties: false,
        properties: %{
          max_changed_files: %Schema{type: :integer, minimum: 1},
          max_changed_lines: %Schema{type: :integer, minimum: 1}
        }
      },
      coverage: %Schema{
        type: :object,
        additionalProperties: false,
        properties: %{
          unmapped_areas: @outcome,
          undriven_features: @outcome,
          ignore_paths: %Schema{
            type: :array,
            maxItems: 100,
            items: %Schema{type: :string},
            description:
              "Globs of files left out of the feature mapping only, in addition to " <>
                "`evidence.ignore_paths`; they still need evidence. When omitted, version 0's " <>
                "list: Markdown, text, TOML, YAML, INI, CFG and CONF files and `goodflows/changes/**`"
          }
        }
      },
      merge: %Schema{
        type: :object,
        additionalProperties: false,
        properties: %{
          lease_ttl: %Schema{type: :string, description: "`<n>s`, `<n>m` or `<n>h`, 1m to 1h"},
          regrade_merge_result: %Schema{type: :boolean}
        }
      },
      review: %Schema{
        type: :object,
        additionalProperties: false,
        properties: %{
          carry: %Schema{
            type: :string,
            enum: ~w(identical_diff unchanged_items),
            description:
              "How review answers carry to a new head. `identical_diff` (the default) carries \
an item's `approve` or `choose` answer from the previous head when both heads have the same \
`diff.patch_id`, or when the commits since it touch only goodflows docs and ignored paths. \
`unchanged_items` also carries an item's latest earlier answer when the item and its files \
did not change since that answer: the same content, and equal file `blob`s or no later \
commit on the first-parent chain touching its paths. Switching back to `identical_diff` \
removes no answer already carried"
          }
        }
      },
      code_review: %Schema{
        type: :object,
        additionalProperties: false,
        description:
          "Whether a change request needs a code review and what a failed one does. Only " <>
            "reviews of committed code (`dirty` false) count, on any commit, and the newest " <>
            "decides. `required` and `failed_outcome` work independently",
        properties: %{
          required: %Schema{
            type: :boolean,
            description:
              "Hold the verdict `pending` until a code review counts; false is the default"
          },
          failed_outcome: %Schema{
            type: :string,
            enum: ~w(ignore needs_review blocked),
            description:
              "What a deciding review with outcome `fix_first` or `dont_ship` does: " <>
                "`ignore` (the default) nothing, `needs_review` sends it to a person, and " <>
                "`blocked` blocks the merge until a newer review passes or `max_failed` is " <>
                "reached. A new head does not clear a failed review"
          },
          max_failed: %Schema{
            type: :integer,
            minimum: 1,
            maximum: 10,
            description:
              "With `failed_outcome` `blocked`, how many failed reviews since the last " <>
                "passing one send the change request to a person; 3 is the default"
          },
          cover_head: %Schema{
            type: :boolean,
            description:
              "With `required` true, the deciding review must also cover the current head " <>
                "(its `covers_head`), and with `review.carry` `unchanged_items` an approval " <>
                "past a failed review no longer carries once the code changes; false is " <>
                "the default"
          }
        }
      },
      orchestrator: %Schema{
        type: :object,
        additionalProperties: false,
        description:
          "The one member who decides for builders, and what the server refuses from it, " <>
            "on top of `scenarios.approver`. The limits bind no other member, and do " <>
            "nothing without a `user_id`. A refused decision is `403` with " <>
            "`orchestrator_forbidden`",
        properties: %{
          user_id: %Schema{
            type: :string,
            format: :uuid,
            description:
              "The orchestrator's user id. It must be a plain member of the account: anyone " <>
                "else is `422`, and an orchestrator who becomes an owner or admin later is " <>
                "refused every decision these limits cover. Left out when the policy names " <>
                "none, and for public keys"
          },
          approve_changes: %Schema{
            type: :string,
            enum: ~w(none small_two_way two_way any),
            description:
              "Which changes it may approve, by the `size` and `door` of the version. " <>
                "`two_way` (the default) allows any size"
          },
          merge: %Schema{
            type: :string,
            enum: ~w(none two_way any),
            description:
              "Which merges it may approve, by the `door` of the linked change's approved " <>
                "version; `two_way` is the default"
          },
          answer_questions: %Schema{
            type: :string,
            enum: @answers,
            description: "Which builders' questions it may answer; `ordinary` is the default"
          },
          answer_reviews: %Schema{
            type: :string,
            enum: @answers,
            description:
              "Which review items and scenario sets it may decide. `ordinary` (the default) " <>
                "leaves out items about sensitive paths, one-way changes, claims questions, " <>
                "code reviews and merge conflicts resolved under a policy glob"
          }
        }
      }
    }
  })
end
