---
format: goodflows-verification/1
change: add-merge-conflict-resolution-report
base: 043a9c5a3d69b87f6f0a8b65e8956a1edea870e0
deltas:
  "change-request-dashboard": b12c8f97d8f6298973f7b6a69671d4d28a705b4aabbb75d59d597c248e542564
  "change-request-review": 75cac42aeba2f1fe0016f65bc2962365a2f09e40279e216291a1cb4493669a62
  "change-requests": d548f3a570693f05f3e57126a5b8e291ab6d8dcd1546ccb46fa020769a0938c7
  "merge-coordination": 3d5520841c132a946251edb027b4c94e2bc8220c8b0f9da27d2073a177fd174e
  "project-events": 6ddf1805d84bb2fbd50ae2bc55494d798d3a4fd16831f2ee82578e622c53661f
files:
  "app/lib/good_flows/change_requests.ex": 24198cad31399ac8aa179dec6e6caef022425d717bd1ac4a3efa1ced1d820d14
  "app/lib/good_flows/change_requests/change_request.ex": f46d1ab310310e063e67af3b2d875db70c387639ec0d1ca86e7fea76538385fb
  "app/lib/good_flows/change_requests/git_facts_validator.ex": c6b6c61364bb8457d69f2ee9590829309e1389aa49d8cca02bf7c6b834dff31d
  "app/lib/good_flows/change_requests/grading.ex": cc044068e9f2c53fbb51f289ced398c3b2d88604f482fa617e377f980c40025e
  "app/lib/good_flows/change_requests/params.ex": 996283dfaae1b3ae86161de13c030c6a60143a124a6babae74ff72f03390f66e
  "app/lib/good_flows/change_requests/rules.ex": 2e8317cac6388ec180f8a3c9db48bd20663f19c724f987d22324d66f7ad15d38
  "app/lib/good_flows/merge_leases.ex": a1e23ed8736bd63430b04c81c329705cd8d0ad30651ffc06b38d6061fbfb5f39
  "app/lib/good_flows/merge_leases/lease.ex": 07e2a4273b38863c3c1e8c49374c6cf45c60eb41d6ca953233e781614e15b540
  "app/lib/good_flows/merge_leases/resolution.ex": 9bac6cee0084781ace6cafef0194500a269fd4bc03e4c4355e373e660b84afde
  "app/lib/good_flows/project_events.ex": 46659c02957eb76f5247c7a128aacabddd2e218acaf09d39f04b79944c08113a
  "app/lib/good_flows/review/items.ex": b8719e6e1587de5694352e97e56c3bdf1dc5b0893065f216cd24e2f58f8c8e91
  "app/lib/good_flows/review/packet.ex": 919a58561f77aac4758cb1b1bba54cc4a476573c23d110b44c00a32fab6687a1
  "app/lib/good_flows_web/api_spec.ex": aa62cc60f19ac37c5867f3fb6db8246058ae82070585104f152769ebf33b24a4
  "app/lib/good_flows_web/controllers/api/v1/change_request_controller.ex": da0b86265ec86d248bf03b2851873d49a4b4f0ea30beb4ee40afa5ba06a7a98f
  "app/lib/good_flows_web/controllers/api/v1/change_request_json.ex": adbbd5a14936b7b939ace8769e79e0ef2855cce84f97ccbebd5afe86a9ff37fc
  "app/lib/good_flows_web/controllers/api/v1/merge_lease_controller.ex": 5be014694adc764d8cd602e5e8ea85e8f3c43d62523832a13d0ad37110610e34
  "app/lib/good_flows_web/controllers/api/v1/merge_lease_json.ex": 7a8e1a64340d5dda7819d0dcdfc0d1d249b2d004d9710c2f9aa3c02e3a8e7140
  "app/lib/good_flows_web/controllers/fallback_controller.ex": 2daa1a3d67de31f03f38b111afbd070b5fa82b035eaa5e9cb9d56e192e643dce
  "app/lib/good_flows_web/live/change_request_live/reason_text.ex": af8932a1f1d4605a35f7a88bb69c05b85ec4065aa7b132ce626d6513aa7eb8f1
  "app/lib/good_flows_web/live/change_request_live/show.ex": 081d5a22233aa66acc8f4355aa86364a8948cb819827f6cc69b9f3989cf6ad02
  "app/lib/good_flows_web/plugs/body_parsers.ex": 360badeef915714f0f368618b27f15c999b2c9ec873b0ea8e8916b9306d0b101
  "app/lib/good_flows_web/router.ex": fb82ebf8ee265e5d78804e83c222fafc88436a820c551d7403fd5d11113fa373
  "app/lib/good_flows_web/schemas/change_request_merge.ex": 7814cfd170bb4dc55354d50518ab8561fc8da8b453c020fc6b4645b73bb74c91
  "app/lib/good_flows_web/schemas/coded_conflict_response.ex": 3844563450443f7a21b67ccf3deea7e2cf1303d98f67c8cd54cd162170300b8a
  "app/lib/good_flows_web/schemas/merge_lease.ex": bfa2845b8f1effa1497f3fb7c7ede89d6fd830a35ee910084e2485dba49cca2c
  "app/lib/good_flows_web/schemas/merge_resolution_request.ex": 681be3894c5aa3a641d27237c069884425658c4165629e6cd2ce700186c6dfb9
  "app/lib/good_flows_web/schemas/merge_resolution_response.ex": ebabc1c433c350b51d67f2aea038053e15d3484c949d8e63f9144b06ccd3283d
  "app/lib/good_flows_web/schemas/project_event.ex": e75b5ed4c8a89c444f32c692b3358127df6af15fcd6228d6dbea50c4e1d9625b
  "app/lib/good_flows_web/schemas/review_item.ex": 1400e619ca80679fefa5879f41b4bfb770444eab26ab19e2560964e1308f7801
  "app/lib/good_flows_web/schemas/verdict_reason.ex": 7904da176bfcf2e99e3649faed516850875ba04ad2da1b626b55f16f05b563ca
  "app/priv/repo/migrations/20261204111334_create_merge_resolutions.exs": 9982deb02375cf9b26979404b47512725bbdd410e21de7fd718b819b4f067cac
  "app/priv/repo/migrations/20261204130000_add_merged_resolution_to_change_requests.exs": a978231b628ab05f9fd24eaa641ccc7e91b6cf259b8be69b2e7d3858a0458400
  "app/test/good_flows/migrations/create_merge_resolutions_migration_test.exs": 738365b4ace28e90982bbdc26933ce7d7d9c645ef36ba6f97e63b2a0662da510
  "app/test/good_flows/migrations/create_projects_migration_test.exs": f22269dfc1072f3eebcd14ebf82f25f48edfe1557d6cd58b8f43f32e6c1c80d2
  "app/test/good_flows/review/items_test.exs": 6feef01cb54b42569fa427866220da8113459c0da658102622ae36aeadfedeb1
  "app/test/good_flows_web/controllers/api/v1/merge_resolution_test.exs": a0c2ceb9e3bd6f10d5574a514cadcd78b0f046990c50388ab07fbcac0fac4f7a
  "app/test/good_flows_web/controllers/api/v1/openapi_test.exs": 520fc177ede3ea5b8ef0aec8d7db4ba6e28ece761ccbf5edca41cda733daf677
  "app/test/good_flows_web/live/change_request_live_test.exs": 075a144a66234162ffa1e534208f38680a596e3f3ac2aa980036d61f25e97821
open: []
---

## What each verifier checked

Round 1 checked the first build of the branch (`git diff 159c8a1` plus the untracked files). The later rounds checked the same scope after each fix. The round-4 spec, drift and review checks and the round-5 bars check ran after fix-3 and fix-4, which built tbrewer's CR #34 answers D4, D18, D19 and D20.

- verify-spec-1 traced each requirement in the five spec deltas to the code and found all of them built. It raised one row: `recompute_for_commit/3` recorded `workflow_run_stored` for change requests whose head was not the run's commit. A later fix limited the event to head matches.
- verify-spec-4 rechecked the four answer rows. The resolution route returns 413 over the Git facts body limit. A `pk_` read of a merge has `resolution.paths` null and keeps `commit`, `base` and `patch_id`. A null `patch_id` keys the item on `commit:<commit>` in both the glob rule and the feature rule. An unknown key that is not a plain name gets its 422 on `body`. It found every other requirement still built and ran the full suite: 2347 tests, 0 failures.
- verify-drift-1 mapped each behavior in the diff to the requirement that states it and found the same `workflow_run_stored` event outside the durable project-events requirement.
- verify-drift-4 confirmed that `change.md` is byte-identical to `change-approved.md` and that the build made no delta edit. Each behavior fix-3 added maps to a requirement, and no other `pk_` response shows resolution paths. Full suite: 2347 tests, 0 failures.
- verify-bars-1 checked decisions D1 to D7, the non-goals, the anti-goals and the left_to_builder bars. It raised three rows: unknown keys got their 422 on `body`, the control character test had no C1 case, and the 409 details on the resolution route named no next step.
- verify-bars-5 confirmed that D1 to D7 and D18 to D20 hold, that nothing from N1 to N5 was built, and that A1 and A2 hold. It confirmed the round-4 row is fixed: a test reports a path on a driven feature with a null `patch_id` and asserts the `commit:<commit>` key. Full suite: 2348 tests, 0 failures.
- verify-review-1 checked the 7 candidates from gs-review round 1. It confirmed five, found one plausible and refuted one. It raised rows for the run event, the untested migration rollback, the untested heartbeat on an expired lease and the aborted-merge text, and sent the null `patch_id` item key to a person.
- verify-review-4 checked the fix-3 repair. gs-review round 4 raised 5 candidates and refuted all 5, and none of the four answer rows still holds. Its second opinion came from the host, because no other provider was reachable. It ran the resolution and OpenAPI test files (37 and 36 tests, 0 failures) and left QA to the ship step.
- verify-qa-1 ran the 12 QA scenarios in `.verify/goodflows/20261204T114429Z-1c6c335/`. Must scenario 1 failed at step 5, because an extra key got its 422 on `body` and not on that key.
- verify-qa-2 ran the 12 scenarios again in `.verify/goodflows/20261204T122110Z-1c6c335/`, and all 11 Must scenarios and the Should scenario passed. Scenario 10 recorded a merge on a server built from `159c8a1`, migrated that database and read the merge back on the branch server.
- The close ran `goodflows run ci --env orb` after the rebase onto `043a9c5`. The first run failed one test outside this change, `claims_document_test.exs:132`, which timed out waiting for a trace message under load. That test passed 3 times when run alone, and the second full run passed all 8 jobs.

## Not verified

No verifier reported a check as not_verified. verify-review-4 ran no full suite, because its task asked for the targeted files only. No QA run covers the fix-3 and fix-4 code: verify-qa-2 ran before tbrewer's answers were built, so its scenario 5 still shows the old `base:<base>` key. The new QA scenario 10.4 for the `pk_` paths has a test but no QA run. Both QA runs used an uncommitted tree, so neither was uploaded.

## Open

None. held.md is empty, because tbrewer answered all four questions on CR #34 (D4, D18, D19 and D20) and the build implements each answer.
