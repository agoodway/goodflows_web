---
format: goodflows-verification/1
change: add-change-editing
base: c8a39a7e899503331bd450ca9c2de6f54cbd41f4
deltas:
  "change-artifacts": 84aaf2d3dacfc17dedaea50a151dcda1ee9eaade44bc2ee1f1825a04eec20cac
  "stored-changes-dashboard": 5c4498bf4f415cfda19b0e5153a381dd3e8e9d9654605b58c679259b5815ecae
files:
  ".agents/skills/deploying-goodflows/SKILL.md": ff8f6a0be5a91d83b0e8f07f585232ec27343ed3a49bace916145ceeb31895b7
  ".agents/skills/verify-goodflows/SKILL.md": 6b4c2b641df88868db17d416bbf4911e37062c4c2e8981e6441f5a280c87184f
  ".agents/skills/verify-goodflows/features/README.md": ddaa725fe934fafb412ee0c8ce506474914d620023942fccaeef26d4c50f90e3
  ".agents/skills/verify-goodflows/features/stored-changes-dashboard.md": 070c5941dbc6d9764e3c5205bcd6c70cfc5bd57acb4c946fa1ceed23efb0ef2e
  ".agents/skills/verify-goodflows/scripts/check-editor-hook": 7c25f33c02d6141719bb3478bdbdb67600c3cf44c10e72bc7689d2b56aff2314
  ".agents/skills/verify-goodflows/scripts/control-goodflows": 5d90246dfcf7d04b3ac6fbf892e4b1ceca0e8cb5097123ca226a7f8fee297675
  ".agents/skills/verify-goodflows/scripts/object-store": c3159cb51ea8edca64f419ca2bc83e34fbd0331cff76518b975f2763774cf925
  "app/.env.sample": f1f84b28302a0b41026f50df9c3af96f3ffef84ffd76be81c994f24be552f62f
  "app/assets/js/app.js": 57869f231a6d39755c8ba6fe6a5d38342a4f5b2c8b6878f17401a69c533d825d
  "app/config/test.exs": 31d6379d40347efeb515f8ebef67e5c07f93294221482d4c07a3b519ab009bcd
  "app/lib/good_flows/caches/object_store.ex": 50ffde11e28d3876bb4886b39289242b9a08b41c9f778506626384ad5b964a13
  "app/lib/good_flows/caches/object_store/s3.ex": 4f166ab336ffcee809397006e3f89944b7b0afc16bb007a3fe57b34a261fbdbc
  "app/lib/good_flows/project_events.ex": b65353c2ce77bc3828e934e01230e2e2c986e4218f2a359da79290f1bc1e9073
  "app/lib/good_flows/stored_changes.ex": b0c2d955cc42fa33d7bfa869a99c3d86b00cb1154674863190b529e7fcdec739
  "app/lib/good_flows/stored_changes/pending_push.ex": e6c174c9f5e909125d292a9db21902e144a3049e60efc753d21037ae571edae1
  "app/lib/good_flows/stored_changes/push.ex": 1a81b629a3c6018d4fd430e1f4adf479305a95ef226d27703e3b9e198ab5ee96
  "app/lib/good_flows_web/live/stored_change_live/editor.ex": 465eda9d7a3d035244d042512217a6525cb21bf72903a1223dc37c87defdd71f
  "app/lib/good_flows_web/live/stored_change_live/show.ex": b5ff1da5647718c9ee95b92b803610b841a54651528dfd174e4d1d8b8fa948b6
  "app/lib/good_flows_web/plugs/csp_nonce.ex": 8507be84396aeaa186b7b13960818e9bb15ec7f8310011da42d5572083d421ad
  "app/lib/good_flows_web/scenario_markdown.ex": 6724891113cd255e12adece4902febc32693f7063bd410fe1e3dd2fd2eeaf5f9
  "app/priv/repo/migrations/20261209220513_add_account_user_to_stored_change_pushes.exs": 960e216adfbd750412cf88bd6a616dab5ac0fbe5d287b8d82787fd534113cf95
  "app/test/good_flows/stored_changes/dashboard_push_test.exs": 8dbd868ebb39a8a8074909956aa857dc4664069ea95311483d59f1cc0299c979
  "app/test/good_flows_web/live/stored_change_editor_live_test.exs": b3d5ad214e710444e7aadc43ccb159bc0eb89765ce24f5192716d40779476f36
  "app/test/good_flows_web/live/stored_change_editor_settings_live_test.exs": 3a887488de8e83945e6d34f2cfc5135fce4b7c5756b2f6f8f3d16af84f053b02
  "app/test/good_flows_web/live/stored_change_live_test.exs": 06964a97cfc3457f893173cca8ff1be7d8e2e9bd928180461ea0a491f912dcdf
  "app/test/good_flows_web/plugs/csp_nonce_test.exs": 29c447ebae7036f81de07f4584f3ce1ffdcff8e152d877d2898eecfbd9a427ed
  "app/test/support/object_store_fake.ex": 28ed272c44a365d69ea16f9df095f59e4095e8660cb5ec5c2adb6f9c9fc73577
open: []
---

# Verification of add-change-editing

The full check gate passed on the final tree. `goodflows run ci --env orb` ran compile, test, deps, format, credo, doctor, sobelow and dialyzer. On the first run the test job failed 1 of 2843 tests: "a report without failures shows every test; search narrows the list" in app/test/good_flows_web/live/test_report_live/show_test.exs:68, a test this change did not touch. It passed 30 of 30 runs alone, and on the rerun of the full gate all 8 jobs passed. `goodflows change validate add-change-editing` reported 1 checked, 1 ok.

## What each verifier checked

- Spec (verify-spec-6). It checked the two fix-5 repairs against their requirements. The page subtitle over an open Write the change editor now reads "Draft on no stored version · version M is the latest", and a base-0 conflict title says the draft builds on no stored version. Both are message wording that change.md leaves to the builder. No spec delta changed after fix-4. The editor test file passed with seeds 31 and 4242, 54 tests and 0 failures each.
- Drift (verify-drift-6). It confirmed that fix-5 touched only show.ex, editor.ex and the editor test file, and that no decision, goal, non-goal or anti-goal changed. It left one suggestion: the paragraph under a base-0 conflict title still said "what that save changed since your version". Answer 5 below settled it.
- Bars (verify-bars-6). It mutated the code back to the old subtitle and the old conflict title in a throwaway copy of app/. Each mutant failed its new test, and the code as built passed both. The editor tests under two seeds, the format check and a warnings-as-errors compile all passed.
- QA (verify-qa-3, run folder .verify/goodflows/20261210T010400Z-c255689/). It drove all 8 Must scenarios and Should scenario 9 in a browser on an isolated server, and all 9 passed. The checks covered the new-change template, save as version 1 with the member as pusher, refusals and safe preview, the approval withdrawal on save, conflicts with Keep and Discard, artifact uploads that go only to the store origin, locked and deleted changes, a store outage with a resumed pending push, History, and speed. The speed medians were validation 1,058 ms, preview 318 ms and save 220 ms. `goodflows cr validate` passed on the run folder. The tree was dirty, so the run was not uploaded. It also raised two suggestions about the verify skill's object store and launch readiness check.
- Review (verify-review-4). The gs-review of fix-3 raised 7 findings and refuted all 7, leaving no rows.

## Review answers

tbrewer answered all five held questions with "Yes to all: ... 1-5 on add-change-editing, ship both", and fix-6 applied them. Answers 1 to 3 rebased three MODIFIED requirements onto main's durable text, recorded as the by: user decisions D44, D45 and D46. Answer 4 accepts the scripted browser check .agents/skills/verify-goodflows/scripts/check-editor-hook as the test of the editor's browser code. `goodflows run ci` does not run that script, and tbrewer accepted that for this change. Answer 5 changed the base-0 conflict paragraph to "Below is what that save stored, next to your draft of each file." Verify round 7 checked the answers. verify-spec-7 diffed each rebased requirement against main and found only the decided additions, and its one suggestion, a stale show.ex moduledoc, was fixed in fix-7. verify-drift-7 found no drift in D44 to D46 or the new wording. verify-bars-7 found change.md unchanged since approval apart from the added decisions, and found every MODIFIED header in main's specs and no ADDED header there.

## Checks reported not_verified

None remain open. Three checks were earlier reported not_verified: the leave dialog on a dirty editor, editing speed in a browser, and no artifact bytes reaching the app's origin. Verifiers drove all three in a browser from verify round 1 onward, and each passed. verify-bars-7 reported the merge into goodflows/specs as not_verified because archive has no dry run. The archive of this change runs that merge.

## Open items

None.
