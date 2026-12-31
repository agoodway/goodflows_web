---
format: goodflows-verification/1
change: fix-member-removal-and-test-flakes
base: bb966ed4d66a6376c8aac92e8ef09b25067a69e8
deltas:
  "account-dashboard-routing": d58062ca201c503f8b66311e69d1cda41f7ec15367087dd7b84b0b724ee76748
  "account-members": a88fc929f5ab14d791d5ff51a8e7dac0751366b954541c6fe9a3111fafde4bbb
  "test-suite": 42e4a98f8243ddca16e19f24048da591698e8c779d97257d00658db73c054f8c
files:
  "app/config/test.exs": 39a73432e3a1e9f79cd46b2547572678503ec1b1749d7b6686a466930dbd9ab9
  "app/lib/good_flows/account_context.ex": 8d5f5e53023b4d9f8c0085ca692e465afdaafaccbb88090aa7acfd29240d6852
  "app/lib/good_flows/accounts.ex": 5196305d40041978882efdc55c02a070d59584414589f04e86f6f5f8324a6adb
  "app/lib/good_flows_web/components/account_switcher.ex": 44e24e8d03ff8ee49623fb743b584ed4ad9d7b4aff41c8c0357315f43da0f985
  "app/lib/good_flows_web/components/layouts.ex": 2ff9eb4a96cc9d72f55db02757cc693fcb3e19ff166dab20b44d23906ac08f62
  "app/lib/good_flows_web/components/layouts/dashboard.html.heex": 10f0ebaf7a25da15c3d4aae21607815155da3d47db9c74dcf5ebab41f5d21f9c
  "app/lib/good_flows_web/user_auth.ex": 2b7a489ae356f22ab74057f00c148806fb7ee8b1465a5ebda4c3615f9c432557
  "app/test/good_flows/accounts/member_removal_test.exs": 94a37c45bfb0b27a2accf09e392a73d6a6feda037c4f9ebf3582c58ce1af1276
  "app/test/good_flows/test_repo_config_test.exs": 38a82ffc16d02627a0e1b3fe82796184151b938be55716089eb2a660b11c2fa9
  "app/test/good_flows_web/components/account_switcher_test.exs": e3ac9a101628e712aa3b87cd8a6a8464c4308cbeb73ff0ede1eaeca2bd36d6ee
open:
  - "test app/test/good_flows/test_repo_config_test.exs::the test repo waits up to 5 seconds for a connection | question | .goodflows/build/fix-member-removal-and-test-flakes/verify-review-1.md | gs-review would delete this test because it only repeats the config literals; it is also the automated test behind Must scenario 2 (the test bar) | Recommend: keep it"
---

# Verification

Round 2 ran after fix round 1, which repaired review-1 in `app/test/good_flows/accounts/member_removal_test.exs`. Every verifier left out the held review-2 question about `test_repo_config_test.exs`, which stays open above.

- Spec check (verify-spec-2). It traced all five ADDED requirements to the code. Removal locks the membership, unassigns stored changes, deletes every key of the membership and then deletes the membership, all in one transaction (`accounts.ex:567-586`). The dashboard mount loads the account and the user's memberships in one call, and the switcher reads them without a query. The test pool sets `queue_target: 5000` and `queue_interval: 10_000`. It found nothing missing.
- Drift check (verify-drift-2). It read the diff from `bb966ed` plus the untracked tests and mapped each behavior to a requirement. `change.md` is byte-identical to the approved version, and the builder did not edit the deltas. Fix round 1 changed only the test file and stays inside left_to_builder.
- Bars check (verify-bars-2). It confirmed decisions D1 to D10, the goals and the left_to_builder bars. In a scratch copy, removing the key delete from removal failed 2 of the 3 member removal tests, one with the original `Ecto.ConstraintError`.
- QA run (verify-qa-2). It ran the four scenarios in `.verify/goodflows/20261231T145855Z-b03744a/` and all four passed. `goodflows run ci --jobs test` passed with 3812 passing tests, the test pool reported `{5000, 10000}`, and the switcher showed the right account, roles and links in the browser and in the static HTML. The switcher also showed a role change after a reload.
- Review (gs-review-2). It gave the verdict Ship with no findings. The renamed trigger `~~api_keys_cascade_last` sorts after every generated `RI_ConstraintTrigger_a_<oid>` name under `COLLATE "C"`. The rename rolls back with the sandbox transaction, and a mutant with the old removal still fails the test.
- Round 1 (verify-spec-1, verify-drift-1, verify-bars-1, verify-qa-1, verify-review-1) raised review-1, which fix round 1 repaired, and the review-2 question that is held.
- Full gate. `goodflows run ci --env orb` passed all ten jobs in 6m47s and uploaded its run history.

Not verified:
- The forced-order test was not run against the shared test database after its OID counter gained a digit, because that would mean advancing the shared cluster's counter (fix-1, gs-review-2). A throwaway cluster check in fix-1 and the byte-order comparison in gs-review-2 cover that case.
