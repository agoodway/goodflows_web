---
format: goodflows-verification/1
change: add-merge-conflict-resolution-report
base: ae7086bc3aa6d6c5e443ed804544d7cd1c3a82c2
deltas:
  "change-request-dashboard": b12c8f97d8f6298973f7b6a69671d4d28a705b4aabbb75d59d597c248e542564
  "change-request-review": 75cac42aeba2f1fe0016f65bc2962365a2f09e40279e216291a1cb4493669a62
  "change-requests": bf72495bf7c7180ca06b56f34ae92ff001457ed7f4e55994ec08f20bc2aea337
  "merge-coordination": f9a7e34f0f3a6298efe28c2935ec537cc403b3bd2f237cc0ce3bd6079fccab9e
  "project-events": 976e057b7ac5c8178664c183699448c3c2bf79237513cf8f691c4beefa7061a4
files:
  "app/lib/good_flows/change_requests.ex": 24198cad31399ac8aa179dec6e6caef022425d717bd1ac4a3efa1ced1d820d14
  "app/lib/good_flows/change_requests/change_request.ex": f46d1ab310310e063e67af3b2d875db70c387639ec0d1ca86e7fea76538385fb
  "app/lib/good_flows/change_requests/git_facts_validator.ex": c6b6c61364bb8457d69f2ee9590829309e1389aa49d8cca02bf7c6b834dff31d
  "app/lib/good_flows/change_requests/grading.ex": cc044068e9f2c53fbb51f289ced398c3b2d88604f482fa617e377f980c40025e
  "app/lib/good_flows/change_requests/params.ex": 996283dfaae1b3ae86161de13c030c6a60143a124a6babae74ff72f03390f66e
  "app/lib/good_flows/change_requests/rules.ex": e0625784b18ed6dff17e2495365c99f46a47583227285140c6dcf0df4c1c619d
  "app/lib/good_flows/merge_leases.ex": a1e23ed8736bd63430b04c81c329705cd8d0ad30651ffc06b38d6061fbfb5f39
  "app/lib/good_flows/merge_leases/lease.ex": 07e2a4273b38863c3c1e8c49374c6cf45c60eb41d6ca953233e781614e15b540
  "app/lib/good_flows/merge_leases/resolution.ex": 9bac6cee0084781ace6cafef0194500a269fd4bc03e4c4355e373e660b84afde
  "app/lib/good_flows/project_events.ex": 46659c02957eb76f5247c7a128aacabddd2e218acaf09d39f04b79944c08113a
  "app/lib/good_flows/review/items.ex": b8719e6e1587de5694352e97e56c3bdf1dc5b0893065f216cd24e2f58f8c8e91
  "app/lib/good_flows/review/packet.ex": 919a58561f77aac4758cb1b1bba54cc4a476573c23d110b44c00a32fab6687a1
  "app/lib/good_flows_web/api_spec.ex": 78b54dd52a189e29ddca6de02542815569b26ba9ef1a64125d7b0c978ebbf2e4
  "app/lib/good_flows_web/controllers/api/v1/change_request_controller.ex": da0b86265ec86d248bf03b2851873d49a4b4f0ea30beb4ee40afa5ba06a7a98f
  "app/lib/good_flows_web/controllers/api/v1/change_request_json.ex": bc72a386b46615a02fa44456f56f70e96f243086562c241d9be69050d4cd81d6
  "app/lib/good_flows_web/controllers/api/v1/merge_lease_controller.ex": 5be014694adc764d8cd602e5e8ea85e8f3c43d62523832a13d0ad37110610e34
  "app/lib/good_flows_web/controllers/api/v1/merge_lease_json.ex": 7a8e1a64340d5dda7819d0dcdfc0d1d249b2d004d9710c2f9aa3c02e3a8e7140
  "app/lib/good_flows_web/controllers/fallback_controller.ex": 2daa1a3d67de31f03f38b111afbd070b5fa82b035eaa5e9cb9d56e192e643dce
  "app/lib/good_flows_web/live/change_request_live/reason_text.ex": af8932a1f1d4605a35f7a88bb69c05b85ec4065aa7b132ce626d6513aa7eb8f1
  "app/lib/good_flows_web/live/change_request_live/show.ex": 5edd251fcc90fe786ce3bc99158d4820264b21a7ede0332255850a89ec4dd9f1
  "app/lib/good_flows_web/plugs/body_parsers.ex": 360badeef915714f0f368618b27f15c999b2c9ec873b0ea8e8916b9306d0b101
  "app/lib/good_flows_web/router.ex": fb82ebf8ee265e5d78804e83c222fafc88436a820c551d7403fd5d11113fa373
  "app/lib/good_flows_web/schemas/change_request_merge.ex": 19f6b498a0a938e6f6ff1b1020e408dfcc9ada265bbed8cfefce41c931e65503
  "app/lib/good_flows_web/schemas/coded_conflict_response.ex": 3844563450443f7a21b67ccf3deea7e2cf1303d98f67c8cd54cd162170300b8a
  "app/lib/good_flows_web/schemas/merge_lease.ex": bfa2845b8f1effa1497f3fb7c7ede89d6fd830a35ee910084e2485dba49cca2c
  "app/lib/good_flows_web/schemas/merge_resolution_request.ex": 681be3894c5aa3a641d27237c069884425658c4165629e6cd2ce700186c6dfb9
  "app/lib/good_flows_web/schemas/merge_resolution_response.ex": ebabc1c433c350b51d67f2aea038053e15d3484c949d8e63f9144b06ccd3283d
  "app/lib/good_flows_web/schemas/project_event.ex": 4762802ad56606a6ac6f5fceabc675bde7999c80ce7fca7055c6b1ad341b784c
  "app/lib/good_flows_web/schemas/review_item.ex": 1400e619ca80679fefa5879f41b4bfb770444eab26ab19e2560964e1308f7801
  "app/lib/good_flows_web/schemas/verdict_reason.ex": 1076cecb5102d2410516feb6cefe32c132b10d1c3da6218e93724e20d89280a6
  "app/priv/repo/migrations/20261204111334_create_merge_resolutions.exs": 9982deb02375cf9b26979404b47512725bbdd410e21de7fd718b819b4f067cac
  "app/priv/repo/migrations/20261204130000_add_merged_resolution_to_change_requests.exs": a978231b628ab05f9fd24eaa641ccc7e91b6cf259b8be69b2e7d3858a0458400
  "app/test/good_flows/migrations/create_merge_resolutions_migration_test.exs": 738365b4ace28e90982bbdc26933ce7d7d9c645ef36ba6f97e63b2a0662da510
  "app/test/good_flows/migrations/create_projects_migration_test.exs": f22269dfc1072f3eebcd14ebf82f25f48edfe1557d6cd58b8f43f32e6c1c80d2
  "app/test/good_flows/review/items_test.exs": 6feef01cb54b42569fa427866220da8113459c0da658102622ae36aeadfedeb1
  "app/test/good_flows_web/controllers/api/v1/merge_resolution_test.exs": 081cd89919da2a2f4c86bf76c3045077031da5a8901d7d91313f43143cae2958
  "app/test/good_flows_web/controllers/api/v1/openapi_test.exs": 8ae4982a1c97e0ee37e800d89e5a1386a4c2ab1372adfa658c59cd76843fbe13
  "app/test/good_flows_web/live/change_request_live_test.exs": 04c3c3c9408717b1ca89e86e672d9bc5c7d6b1ff76570bd37f0e0c273056d357
open:
  - "A lease holder reports a conflict resolution | question | .goodflows/build/add-merge-conflict-resolution-report/build-1.md | The spec allows bodies of about 41 MB (10,000 paths of 4,096 bytes), but the route uses the 16 MiB git-facts body limit, so a larger legal body gets 413. Is that limit acceptable on this one-way-door wire contract? | Recommend: add \"A body larger than the Git facts body limit MUST return 413\" to the requirement"
  - "Public keys see redacted change request data | question | .goodflows/build/add-merge-conflict-resolution-report/build-2.md | A pk_ key now sees merge.resolution.paths, though the same paths are redacted from pk_ keys elsewhere; should pk_ responses null them? (a durable requirement the delta does not touch) | Recommend: add \"and merge.resolution has paths null (commit, base and patch_id stay)\" to that durable requirement"
  - "Resolved paths that match a review-gated glob need review | question | .goodflows/build/add-merge-conflict-resolution-report/verify-review-1.md | With a null patch_id the item subject keys only on base:<base> (D4, by: user), so a different resolution commit at the same head and base with the same paths reuses an approval nobody gave it (anti-goal A1). Change D4 and the subject wording of this requirement and of 'Resolved paths in a driven feature need review' so a null patch_id keys on the commit? | Recommend: key on patch_id, else on commit:<commit>, so an approval of a resolution without a patch_id covers that merge commit only"
  - "A lease holder reports a conflict resolution (unknown key name fallback) | question | .goodflows/build/add-merge-conflict-resolution-report/verify-drift-2.md | An unknown key that is not 1 to 64 letters, digits or underscores gets its 422 on body, not on that key; the requirement does not state this fallback on a one-way-door wire contract. Add it? | Recommend: add \"…or on body when the key is not 1 to 64 letters, digits or underscores, without echoing submitted values\""
---

## What each verifier checked

Round 1 ran on the first build of the branch (`git diff 159c8a1` plus the untracked files). Round 3 and QA run 2 ran on the same scope after fix-2.

- verify-spec-1 traced each requirement in the five spec deltas to the code and found all of them built. It raised one row: `recompute_for_commit/3` recorded `workflow_run_stored` for change requests whose head was not the run's commit. A later fix limited the event to head matches.
- verify-spec-3 rechecked every requirement after fix-2 and confirmed that a merged change request's `merge_conflict_resolved` item keeps the resolution's commit, base and patch ID. It ran 174 targeted tests and the full suite (2327 tests), with 0 failures.
- verify-drift-1 mapped each behavior in the diff to the requirement that states it. It found the same `workflow_run_stored` event recorded outside the durable project-events requirement.
- verify-drift-3 confirmed that `change.md` is byte-identical to `change-approved.md`, that the build edited no spec text, and that the two behaviors fix-2 added map to "Item data per kind" and to wording the change leaves to the builder.
- verify-bars-1 checked decisions D1 to D7, the non-goals, the anti-goals and the left_to_builder bars. It raised three rows: unknown keys got their 422 on `body`, the control character test had no C1 case, and the 409 details on the resolution route named no next step.
- verify-bars-3 confirmed that D1 to D7, A1 and A2 still hold. It checked that the new `merge_result_workflow_failed` wording names acquiring the lease again when no lease is held, and that the API, LiveView and packet tests would fail on a wrong implementation.
- verify-review-1 checked the 7 candidates from gs-review round 1. It confirmed five, found one plausible and refuted one. It raised rows for the run event, the untested migration rollback, the untested heartbeat on an expired lease and the aborted-merge text. It routed the null `patch_id` item key to a person.
- verify-review-3 refuted all 5 candidates from gs-review round 3 and confirmed that rows bars-1 and drift-1 from findings-2 are fixed. Its second opinion came from the host, because no other provider was reachable.
- verify-qa-1 ran the 12 QA scenarios in `.verify/goodflows/20261204T114429Z-1c6c335/`. Must scenario 1 failed at step 5, because an extra key got its 422 on `body` and not on that key.
- verify-qa-2 ran the 12 scenarios again in `.verify/goodflows/20261204T122110Z-1c6c335/`, and all 11 Must scenarios and the Should scenario passed. Scenario 10 recorded a merge on a server built from `159c8a1`, migrated that database and read the merge back on the branch server.

## Not verified

No verifier reported a check as not_verified. verify-review-3 ran no tests because a QA run was going on at the same time. Both QA runs used an uncommitted tree, so neither was uploaded. Each predicts the verdict and does not stand in for an uploaded run.

## Open

The four entries under open are questions for a person in held.md: the 16 MiB body limit on the resolution route, pk_ redaction of `merge.resolution.paths`, the `base:<base>` item key when `patch_id` is null, and the `body` fallback for an unknown key that is not a plain name.
