---
paths:
  - "app/lib/good_flows/merge_queue.ex"
  - "app/lib/good_flows/merge_queue/**"
  - "app/lib/good_flows_web/controllers/api/v1/merge_queue_*.ex"
  - "app/lib/good_flows_web/schemas/merge_queue_*.ex"
  - "app/lib/good_flows_web/schemas/coded_conflict_response.ex"
  - "app/priv/repo/migrations/*_create_merge_queue_entries.exs"
  - "app/test/good_flows/merge_queue*.exs"
  - "app/test/good_flows_web/controllers/api/v1/merge_queue_*.exs"
  - ".agents/skills/verify-goodflows/features/merge-queue.md"
---

# Merge queue

A change request that is eligible to merge can wait in line for its target branch's merge slot instead of polling for the lease. The first in line gets a five-minute turn when the slot is free, and only that change request may then acquire the lease. Project members see each target's lease holder and line in a Merge queue panel on the project's change request list.

## Sub-features

- `mq-join` joins a change request to its target's line with `POST …/change-requests/<n>/merge-queue` and `{"head","target_branch"}`: 201 for a new entry, 200 with the same `entry_id` for a repeat join. It refuses with 409 `not_open`, `stale_head`, `target_changed`, `already_leased` or `not_mergeable`.
- `mq-status` reads one change request's entry with `GET …/change-requests/<n>/merge-queue`: `position`, `state` (`waiting` or `ready`), `claim_by`, or `data: null` when it is not in line. A turn past its `claim_by` reads null at once.
- `mq-leave` removes the entry with `DELETE …/change-requests/<n>/merge-queue`, which answers 200 `data: null` every time and records one `merge_queue_removed` event with reason `left`.
- `mq-list` lists every line of the project with `GET /api/v1/projects/<slug>/merge-queue`, by `target_branch` and with one-based positions. Lease holders are not listed. A `pk_` key gets 403.
- `mq-turn` promotes the first entry to `ready` with `claim_by` five minutes later, at once when the slot is free. A turn nobody claims is removed as `claim_expired` within a minute of its deadline, and a new head (`head_changed`), a retarget (`retargeted`), a close, a move to draft or lost eligibility removes the entry with its reason.
- `mq-acquire` covers the lease route with a line: while a line exists, an acquire by anyone but the ready entry gets 409 `slot_taken` naming `next_change_request` (and its `position` when it is queued). The ready entry acquires with `queue_entry` set to its `entry_id`, which leaves the line with no removal event. A stale `queue_entry` gets 409 `stale_queue_entry`.
- `mq-events` covers the `merge_queue_ready` and `merge_queue_removed` events in the change request's feed and their webhook deliveries.
- `mq-panel` is the Merge queue panel (`#merge-queue`) on the change request list. It shows one table per target (`#merge-queue-line-<i>`, `Into <branch>`): the holder as `Merging`, the first entry as `1 Next`, the others by position, with the status `Lease until …`, `Turn ready until …` or `Waiting`. It updates without a reload and has no controls.

## How to get to it (user POV)

- The API routes under `$GF_URL/api/v1/projects/<slug>/`, also in Swagger UI at `$GF_URL/api/v1/docs` under `Merge queue`. Every route needs an `sk_` key of the account.
- The panel: sign in, open `$GF_URL/dashboard/accounts/acme-corp/projects/<slug>/change-requests`. It appears above the list only when some target has a holder or a line.

## Driving it with control-goodflows

Preconditions:

- Baseline state, with the run's `verify-cli` key exported as `GF_API_KEY`.
- A project, such as `$C api mq-project POST /api/v1/projects '{"slug":"mq1"}'`.
- Change requests A, B and C on `main`, each mergeable at its own head: create each with `POST …/change-requests` (`title`, `source_branch`, `target_branch` `main`), move it out of draft with `POST …/change-requests/<n>/ready`, report `git-facts/1` for a distinct 40-hex head, and upload a `change-claims/2` file for that head with one `ran` fact. Without a policy, `GET …/verdict` then reads `mergeable`.
- For events, a loopback receiver from `scripts/webhook-receiver` and a webhook filtered to one change request's `merge_queue_ready` and `merge_queue_removed`, as in [Project event webhooks](./project-webhooks.md).

- **Fill a line.** Acquire A with `POST …/change-requests/<A>/merge-lease` (`head`, `base`) and keep its lease `id`, then join B and C with their heads and `"target_branch":"main"`. `GET …/merge-queue` lists B at 1 and C at 2, both `waiting` with null `claim_by`.
- **Panel.** `$C login`, open the change request list and take `$C browser snapshot -s '#merge-queue'`. It shows `Into main`, A as `Merging`, B as `1 Next` and C as `2`. Leave B with `DELETE …/change-requests/<B>/merge-queue`; without a reload the panel shows C as `1 Next`.
- **Refusals.** Joining A answers 409 `already_leased`. Joining with another head answers `stale_head`, and with another `target_branch` `target_changed`. Acquiring C while A holds the slot answers 409 `slot_taken` with A's number and `expires_at` and no lease id. The list with a `pk_` key created in the dashboard answers 403.
- **Turn and acquire.** Release A with `DELETE /api/v1/projects/<slug>/merge-leases/<lease id>`. `GET …/change-requests/<C>/merge-queue` shows `ready` with `claim_by` five minutes out, and the feed (`GET …/events?change_request=<C>&wait=0`) has one `merge_queue_ready`. An acquire by any other change request answers `slot_taken` naming C as `next_change_request`. Acquiring C with `"queue_entry":"<entry_id>"` answers 201, and C's status reads null with no `merge_queue_removed` event.
- **Expiry.** Join a change request with the slot free and send it no traffic. After `claim_by` its status reads null at once, and within a minute the feed has a `merge_queue_removed` with reason `claim_expired` and the next entry's `merge_queue_ready`.
- **Proof.** `$C db "select change_request_id, state, removal_reason from merge_queue_entries order by joined_at"` shows each entry's end state. Record with `$C record <sub-feature> …`, keeping the API files in `merge-queue/`.

## Gotchas

- Joining needs the change request to be eligible to acquire. A draft answers `not_open`, and a verdict that is not `mergeable` answers `not_mergeable` with its `state`. A retained conflict resolution does not count against it.
- A lease on another target branch does not affect this target's line, and a direct acquire of a change request not in line is refused only while a line exists for its target.
- Expiry runs on a sweep about once a minute, so the `claim_expired` event can come up to a minute after `claim_by`. Status and the list hide the expired turn at once. Scenarios that wait for a deadline take more than five minutes each.
- Joining again after a turn expired starts at the back of the line with a new `entry_id`.
