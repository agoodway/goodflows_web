---
format: goodflows-verification/1
change: prune-webhooks-at-limit
base: 159c8a1e20fb743412e21cef0cb479bc5ef9ce65
deltas:
  "project-event-webhooks": 1e9e2c677d44dc80f825ed26c3a0bf219f649da2d4e7d88fc0c51dc10a208e9e
files:
  ".agents/skills/verify-goodflows/features/project-webhooks.md": c33b44d289c2dbbc3a5507ffa9008d1a3338beeaa6210a304b57fa824569a783
  "app/lib/good_flows/webhooks.ex": 5db1e51a664d6c36b5370459f76957084297f728407b80f0916ce5ddc2e2ac64
  "app/lib/good_flows_web/controllers/api/v1/webhook_controller.ex": 5616329ad51c9bb99f9a749bb1ee158aaf86ae1921933ffe7f599e301b7bba1d
  "app/test/good_flows/webhooks_concurrency_test.exs": d803758bb5afeae55ab5f35c2377bfb0c0c4558250515a75df8c425afb9a077d
  "app/test/good_flows_web/controllers/api/v1/webhook_controller_test.exs": 3354c5e08195910ca8d7410f67cf38cf5474c4856e4c8dd0dcbe1b74004a4845
  "app/test/good_flows_web/controllers/api/v1/webhook_settings_test.exs": a2ded95fbe73847d901e25ab3a0c5986a6507394f82372e98046cff254bf64de
open:
  - "test app/test/good_flows_web/controllers/api/v1/webhook_controller_test.exs::a full project of open change request webhooks still refuses | question | .goodflows/build/prune-webhooks-at-limit/gs-review-1.md | gs-review marks this test a duplicate and would delete it; it is the dedicated test for Must scenario 1. Delete it? | Recommend: keep it"
---

# Verification: prune-webhooks-at-limit

## Spec to code (verify-spec-1)

The verifier traced both requirements in the delta to `app/lib/good_flows/webhooks.ex`. A new webhook at 100 calls `make_room/1`. It deletes at most one prunable webhook: disabled ones first by earliest `disabled_at`, then active webhooks of merged or closed change requests by earliest finish, with ties broken by `inserted_at` and then `id`. When nothing is prunable, it rolls back with a 422 on `detail`. Re-registration never prunes. The project feed lock serializes registrations, and the pick locks no `change_requests` row. The FK cascade removes pending deliveries. The info log names the project and the pruned id, never the URL or token. Rows: none.

## Code to spec (verify-drift-2)

After fix-1, every behavior in the diff traces to the ADDED or MODIFIED requirement or to a left_to_builder bar. `change.md` matches the approved copy, and the delta has no unrecorded edits. Rows: none.

## Decisions and bars (verify-bars-2)

`change.md` keeps every `by: user` decision unchanged. D1, D2, D3, D5, D8 and D9, the anti-goal and the non-goals hold in the code. The repaired disabled-order test fails under each wrong ordering the verifier checked. The verifier read these by hand and ran no mutation. Must scenarios 1 to 4 and Should scenario 5 each have a test. Rows: none.

## QA run (verify-qa-1)

The verifier drove all five scenarios over the JSON API in run `.verify/goodflows/20261204T135944Z-159c8a1/` and all five passed. That run used a dirty tree, so it was not uploaded. It reported one row, qa-1: the verify feature map still said the 101st webhook is always 422.

## Review (gs-review-1)

The review confirmed one finding: no test pinned the earliest-`disabled_at` order. It also suggested deleting three comments and the test "a full project of open change request webhooks still refuses" as a duplicate. That test is the dedicated test for Must scenario 1. The deletion is held for a person and is the one open item.

## Fix (fix-1)

fix-1 changed two things. First, it changed the disabled-order test so that the webhook registered later is disabled first and must be the one pruned. That test fails when the code orders by `inserted_at`. Second, it reworded `webhooks-register` in `.agents/skills/verify-goodflows/features/project-webhooks.md` and added the change's globs to its `paths`. The full test suite passed: 2293 tests, 0 failures.

## Close

`goodflows run ci --env orb` passed all 8 jobs. No verifier reported a check as not_verified.
