---
format: goodflows-change/2
id: add-merge-queue
size: project
door: one_way
capabilities: [merge-coordination, project-events, change-request-dashboard]
depends_on: []
links:
  threads: ["https://ampcode.com/threads/T-582c90f5-1710-4e77-85d9-a7b0cdccd634"]
goals:
  - {id: G1, text: "A CR keeps its place while its implementation thread sleeps and the next eligible CR gets the next lease."}
  - {id: G2, text: "Agents learn when to wake and members see who is next."}
non_goals:
  - {id: N1, text: "Server-side Git operations, per-agent credentials, merge report changes and queue management controls."}
anti_goals:
  - {id: A1, text: "A sleeping client blocks every later CR indefinitely or a direct acquire jumps ahead."}
decisions:
  - id: D1
    question: Who gets priority?
    answer: Queue CRs in arrival order by project and target, binding each to its head. Keep the existing holder retry and enforce priority on every new lease.
    by: user
    why: "Accepted recommendation: keep existing lease clients working without letting them bypass the line."
    rejected: ["Separate ownership credentials"]
  - id: D2
    question: When does a turn end?
    answer: Give the first eligible CR five minutes from promotion. Remove stale or ineligible entries and advance within a minute without client activity. Evaluate eligibility like acquire without consuming a retained resolution.
    by: user
    why: "Accepted recommendation: a missing thread cannot block the branch and a retained resolution must not prevent rejoining."
    rejected: ["Waiting heartbeats", "Using only the stored verdict"]
  - id: D3
    question: Who learns about queue changes?
    answer: Emit merge_queue_ready and merge_queue_removed on the affected CR and refresh the read-only project list even on join.
    by: user
    why: "Accepted recommendation: the waiting agent and project members need the current order without polling."
    rejected: []
  - id: D4
    question: How does the CLI coordinate with Web?
    answer: Use project-scoped private-key queue routes, a single current entry per CR, one-based positions, typed refusal and removal reasons, and slot_taken without a holder for a reserved slot.
    by: agent
    why: A separate join keeps refused acquires from enrolling a CR. A ready CR has no lease to expose.
    rejected: ["Implicit enrollment on every acquire"]
  - id: D6
    question: How can a delayed notification be distinguished from a later turn at the same head?
    answer: Give each enrollment a public opaque entry_id. Hide expired entries on reads immediately. Accept an optional queue_entry on acquire and reject a stale conditional claim with 409 stale_queue_entry.
    by: agent
    why: A stale notification or delayed cleanup must not make an old turn appear ready.
    rejected: ["Match only the head and target"]
  - id: D5
    question: How can the next turn start without deadlocking a concurrent release?
    answer: Commit the request to advance with the release or removal. Promote separately under the branch lock and recover missed work on the existing expiry sweep.
    by: user
    why: "Accepted recommendation: release already holds CR rows and cannot take the branch lock after them."
    rejected: ["Promote inside release"]
left_to_builder:
  - Storage and project list presentation, keeping the holder, next CR and positions distinct without a manual refresh.
  - Error wording that identifies the failed input or state and the next action.
  - Test design, provided a regression in any Must scenario fails an automated test.
---

## Why

An agent can exhaust its lease retries while another CR is still verifying. It needs a durable place while its thread sleeps.

## Context

The server coordinates leases and delivers project events. Deploy this change on all nodes before the combined release of add-merge-queue-cli and wake-merge-queue-agents in agoodway/goodflows. Older servers reject unknown event filters. No other project owns a prerequisite spec here.

## Approaches

Client retries race for each opening. A server-side runner would need Git access. A waiting line ahead of the existing lease lets the original agent keep its checkout and verification context.
