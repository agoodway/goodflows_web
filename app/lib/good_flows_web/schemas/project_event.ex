defmodule GoodFlowsWeb.Schemas.ProjectEvent do
  @moduledoc "OpenAPI schema for one project event."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "ProjectEvent",
    description: """
    One event of the project feed. `data` holds only the type's own fields:

    - `cr_state_changed`: `from`, `to`
    - `cr_retargeted`: `from`, `to` (the old and new target branch)
    - `cr_parent_changed`: `from`, `to` (the old and new parent number, null for none)
    - `cr_dependencies_changed`: `from`, `to` (the old and new change id lists, `[]` for none)
    - `verdict_changed`: `from` (null for the first verdict), `to`, `head`, `policy_version`.
      Written whenever anything the verdict shows changes (state, head, policy version,
      reasons, scenarios, coverage, counted runs or review counts), so `from` may equal `to`
    - `scenario_set_uploaded`: `source`, `digest`, `version`
    - `scenario_set_approved`: `source`, `digest` (`source` `diff` when `diff_set_weakened`
      answers accept a diff digest); a change approval (an intent upload whose bytes equal
      the `qa-scenarios.md` the change's approving move approved) adds
      `via` `change`, `change_id`, `change_version`, and every other approval carries none
      of the three
    - `scenario_set_rejected`: `source`, `digest`, `note`
    - `answer_recorded`: `item_id`, `kind`, `head`, `answer`, `option`, `note`,
      `carried_from_head` (null unless the answer carried from that head because both
      heads have the same `diff.patch_id`, or because the commits since that head touch
      only goodflows change and spec files and paths the policy ignores; `actor` is then
      the key that reported `head`),
      `reapplied_from_head` (null unless the answer re-applies the earlier answer given at
      that head; `actor` is then whoever re-applied it)
    - `answer_withdrawn`: `item_id`, `kind`, `head`, `answer` (a member withdrew the item's
      current answer at the head in the dashboard)
    - `task_created`: `task_id`, `item_id`, `head`, `note`
    - `task_completed`: `task_id`, `item_id`
    - `policy_version_created`: `version`, `note` (`number` is null)
    - `lease_acquired`, `lease_renewed`, `lease_expired`: `lease_id`, `target_branch`,
      `expires_at` (the lease's expiry after the change; `actor` is null for expiry)
    - `lease_released`: `lease_id`, `target_branch`, `expires_at`, `release_reason`
      (`released`, `merged`, `closed`, or `needs_review` for a heartbeat while the verdict
      needs review)
    - `merge_queue_ready`: `entry_id`, `head`, `target_branch`, `claim_by` (the change
      request's merge queue entry became first in line with the slot free; it may acquire
      until `claim_by`, passing `entry_id` as `queue_entry`; `actor` is null)
    - `merge_queue_removed`: `entry_id`, `head`, `target_branch`, `reason` (the entry left
      the line without acquiring: `left`, `closed`, `merged`, `head_changed`, `retargeted`,
      `ineligible` (lost acquisition eligibility or moved back to draft) or `claim_expired`
      (missed its turn);
      `head` and `target_branch` are the queued ones; `actor` is the request that removed it,
      null when the server removed it). A successful acquire records no removal
    - `merge_resolution_reported`: `lease_id`, `target_branch`, `base`, `commit`,
      `path_count` (a lease holder reported a new or changed merge conflict resolution;
      `base` is the lease's base, `commit` the resolution's merge commit)
    - `question_asked`: `question_id`, `risk` (`ordinary` or `risky`; a builder's question was
      stored)
    - `question_answered`: `question_id`, `by_orchestrator` (whether the project's orchestrator
      gave the answer)
    - `merge_approved`: `change_id` (the orchestrator approved the merge; the change the
      change request links, or null). None of these three carries the text of a question,
      recommendation, answer or note; a private key reads it from the change request's
      `questions` and `merge-approval` routes
    - `defect_recorded`: `defect_id`, `commit`, `attribution`, `severity`, `ticket`
      (`number` is the attributed change request, or null)
    - `workflow_run_stored`: `run_id`, `workflow`, `outcome`, `commit` (one per `draft` or
      `open` change request whose head is the run's commit)
    - `verify_run_stored`: `run_id`, `commit`, `source`, `digest` (one per `draft` or `open`
      change request with a set version on the run's digest, when the run becomes `final`)
    - `code_review_posted`: `review_id`, `commit`, `dirty`, `outcome`, `finding_counts` (a code
      review was stored; `finding_counts` has the number of `blocker`, `should_fix` and `note`
      findings, and `dirty` says whether the review read uncommitted code). It carries no
      reviewer, finding or report; a private key reads them from the change request's
      `code-reviews` routes
    - `change_created`: `change_id`, `title` (a stored change was created; `number` is null)
    - `change_pushed`: `change_id`, `version`, `archived`, `valid` (a push that stored a new
      version of a stored change, `archived` true for an archive push, `valid` the stored
      version's validation result; `number` is null)
    - `change_state_changed`: `change_id`, `from`, `to`, `cause` (`person`, `push` or
      `change_request`), `version` (the version the move named, or null),
      `change_request_number` and `verdict_state` (the change request that made a
      `change_request` move and its verdict state after the action, else null) (a recorded
      move of a stored change other than its creation; `number` is null, and `actor` is null
      for a `change_request` move)
    - `change_updated`: `change_id` and only the fields the edit changed, each with its new
      value, from `title`, `description` (null when cleared), `assignee` (the member's
      `user_id`, or null when unassigned),
      `priority`, `tags` (the change's tag names) and `rank` (the neighbour as sent,
      `{"before": <id>}` or `{"after": <id>}`). A member leaving the account unassigns their
      changes with one event each holding `assignee` null and `actor` null; `number` is null
    - `change_deleted`: `change_id` (a stored change and every version deleted; `number` is null)
    - `tag_created`: `name`, `color` (`number` is null)
    - `tag_updated`: `from_name`, `name`, `color` (the tag's name before the edit, and its name
      and color after; `number` is null)
    - `tag_deleted`: `name` (the tag was removed from every change, with no `change_updated`
      for them; `number` is null)
    - `release_published`: `version`, `commit`, `file_count` (a draft release was published;
      `number` is null)
    - `deployment_status_changed`: `deployment_id`, `version`, `environment`, `from`, `to` (a
      deployment started, with `from` null and `to` `in_progress`, or finished, with `from`
      `in_progress` and `to` `succeeded` or `failed`; `number` is null)
    - `specs_uploaded`: `commit`, `files` (an upload that changed the project's current specs
      snapshot; `files` is the number of spec files; `number` is null)

    `actor` is null for server-made events. Otherwise it has `user_id`, `key_id` and
    `channel`, the channel of the action that recorded the event: `cli` with the API key's
    `key_id`; `dashboard` (a signed-in member in the dashboard) or `mcp` (a member through an
    MCP client) with `key_id` null; `carried` for the `answer_recorded` event of an answer
    carried to a new head, with the key that reported that head; `change` for the
    `scenario_set_approved` event of a change approval, with the member and key that made the
    change's approving move into `ready_for_agent`, not the pusher of the version (the
    `scenario_set_uploaded` event of that upload keeps the uploader).
    New channel values may be added; accept unknown ones. `channel` is null for events
    recorded before it was stored; treat a missing `channel` like null. After the member or key
    is deleted, `user_id` or `key_id` is null; an event without a `channel` whose member and key
    are both deleted has `actor` null.
    Public keys see every `note`, the `ticket` of `defect_recorded`, the `description` of
    `change_updated` and `actor` as null.
    Later phases may add types.
    """,
    type: :object,
    required: [:id, :type, :number, :data, :actor, :inserted_at],
    properties: %{
      id: %Schema{type: :integer, description: "The event's cursor"},
      type: %Schema{
        type: :string,
        enum: ~w(cr_state_changed cr_retargeted cr_parent_changed cr_dependencies_changed
          verdict_changed
          scenario_set_uploaded scenario_set_approved scenario_set_rejected answer_recorded
          answer_withdrawn
          task_created task_completed policy_version_created lease_acquired lease_renewed
          lease_expired lease_released merge_queue_ready merge_queue_removed merge_resolution_reported
          question_asked question_answered merge_approved defect_recorded workflow_run_stored verify_run_stored
          code_review_posted
          change_created change_pushed change_state_changed change_updated change_deleted release_published
          deployment_status_changed specs_uploaded tag_created tag_updated tag_deleted)
      },
      number: %Schema{type: :integer, nullable: true, description: "Change request number"},
      data: %Schema{type: :object},
      actor: %Schema{
        type: :object,
        nullable: true,
        description:
          "Null for server-made events, for public keys, and for an event without a channel " <>
            "whose member and key were deleted; user_id or key_id is null once deleted",
        properties: %{
          user_id: %Schema{type: :string, nullable: true},
          key_id: %Schema{type: :string, nullable: true},
          channel: %Schema{
            type: :string,
            nullable: true,
            enum: ["cli", "dashboard", "mcp", "carried", "change", nil],
            description: "How the member acted; null for events recorded before it was stored"
          }
        }
      },
      inserted_at: %Schema{type: :string, format: :"date-time"}
    }
  })
end
