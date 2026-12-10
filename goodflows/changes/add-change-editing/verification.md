---
format: goodflows-verification/1
change: add-change-editing
base: c8a39a7e899503331bd450ca9c2de6f54cbd41f4
deltas:
  "change-artifacts": 41efc35cc04c883776b5b64fd60f7b6859c68b1033f8e5ebfb0b38a9bb3bf602
  "stored-changes-dashboard": b6081efc81aec8afe252c816ae1be43687b1c6e165e32900119ec0524b724127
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
  "app/lib/good_flows_web/live/stored_change_live/editor.ex": 8d6abd71d8086c6590f1599d7902102ed7cc5e48824e61781c6697025f40f09d
  "app/lib/good_flows_web/live/stored_change_live/show.ex": 3e268aefad77711f7d5317b1db87d0b353f5b04555179f8dd2965f0a69afd239
  "app/lib/good_flows_web/plugs/csp_nonce.ex": 8507be84396aeaa186b7b13960818e9bb15ec7f8310011da42d5572083d421ad
  "app/lib/good_flows_web/scenario_markdown.ex": 6724891113cd255e12adece4902febc32693f7063bd410fe1e3dd2fd2eeaf5f9
  "app/priv/repo/migrations/20261209220513_add_account_user_to_stored_change_pushes.exs": 960e216adfbd750412cf88bd6a616dab5ac0fbe5d287b8d82787fd534113cf95
  "app/test/good_flows/stored_changes/dashboard_push_test.exs": 8dbd868ebb39a8a8074909956aa857dc4664069ea95311483d59f1cc0299c979
  "app/test/good_flows_web/live/stored_change_editor_live_test.exs": 6e6a9072b68ddc8296a9662021a3b07a646256e041c780959751dc541b1e2aaa
  "app/test/good_flows_web/live/stored_change_editor_settings_live_test.exs": 3a887488de8e83945e6d34f2cfc5135fce4b7c5756b2f6f8f3d16af84f053b02
  "app/test/good_flows_web/live/stored_change_live_test.exs": 06964a97cfc3457f893173cca8ff1be7d8e2e9bd928180461ea0a491f912dcdf
  "app/test/good_flows_web/plugs/csp_nonce_test.exs": 29c447ebae7036f81de07f4584f3ce1ffdcff8e152d877d2898eecfbd9a427ed
  "app/test/support/object_store_fake.ex": 28ed272c44a365d69ea16f9df095f59e4095e8660cb5ec5c2adb6f9c9fc73577
open:
  - "Missing artifacts upload before the version exists | question | merge of origin/main c8a39a7 (orchestrator) | This delta predates add-change-states' archive. As written it would replace main's durable text that a repeated commit, and a resend whose digests are all stored, answer \"with that commit's status, version and `replaced_version`, carrying the change's current `state` and `approved_version`\" with \"answer as that commit did\" / \"the resend's status and body\", which would let a repeated commit report a stale state. Should the delta start from main's text and add only D22's dashboard-save parts? | Recommend: yes. Rebased text: main's paragraph, with after \"a `pk_` key's `403`.\" the sentence \"A pending push started by a dashboard save SHALL belong to the membership that saved it: only a dashboard save by that member SHALL resend or commit it, the membership SHALL be checked again at commit, and every API key's commit of it SHALL be `404`.\", and \"Sending the same body again from the same key, or for a dashboard save from the same member, while it is pending ...\" in place of \"Sending the same body again from the same key while it is pending ...\"; recorded as a by: user decision cited on its Refs: line"
  - "Dashboard writes are made as the signed-in member | question | merge of origin/main c8a39a7 (orchestrator) | This delta predates add-change-board's archive. As written it would drop main's \"`/dashboard`, which opens an account they still belong to\" and change \"the move it records SHALL read `key_id` null on the change's moves list\" to \"`key` null\"; the transitions JSON field is `key_id`. Should the delta start from main's text and add only the save and the stored version's pusher? | Recommend: yes. Rebased text: main's paragraph with \"field edit, tag change and save\" in the first list, and \"..., the move it records SHALL read `key_id` null on the change's moves list, a version it stores SHALL have the member as pusher and no key, and the event it records ...\" in the last sentence"
  - "The detail page shows the version it opens | question | merge of origin/main c8a39a7 (orchestrator) | This delta predates add-server-change-validation's archive. As written it would drop main's \"stored\" validation errors and warnings, \"the full count of errors or of warnings when the server stored fewer than it found\", \"A validation error or warning with a null path SHALL be shown as about no single file, and a version validated with no snapshot SHALL say that no specs were uploaded instead of a snapshot commit.\" Should the delta start from main's text and change only D25's no-version ending? | Recommend: yes. Rebased text: main's paragraph with its last clause \"and show no file or History panel\" changed to \"and show its History panel and no file panel\", as D25 decided"
  - "Members add artifacts to the draft | question | .goodflows/build/add-change-editing/verify-bars-2.md | The editor's browser code (hashing, presigned uploads, failure reports, reconnect restore, leave guards) is tested only by a scripted browser check in the verify skill (scripts/check-editor-hook), which goodflows run ci never runs, because the repo has no JS test runner. Does that meet the bar that breaking any Must scenario fails an automated test? | Recommend: yes for this change: the script is automated and passed all 8 checks in three runs; adding a CI job that launches a verify run and runs it is separate tooling work"
  - "app/lib/good_flows_web/live/stored_change_live/editor.ex | question | .goodflows/build/add-change-editing/verify-drift-6.md | After the five-round fix limit, one wording suggestion is left: for a Write the change draft that hits a conflict, the paragraph under the conflict title still says \"what that save changed since your version\", though the draft builds on no stored version. Change it? | Recommend: yes: when the base is 0, say \"Below is what that save stored, next to your draft of each file\""
---

# Verification of add-change-editing

The full check gate passed on the final tree: `goodflows run ci --env orb` ran compile, test, deps, format, credo, doctor, sobelow and dialyzer, and all 8 jobs passed on the first run. `goodflows change validate add-change-editing` reported 1 checked, 1 ok.

## What each verifier checked

- Spec (verify-spec-6). It checked the two fix-5 repairs against their requirements. The page subtitle over an open Write the change editor now reads "Draft on no stored version · version M is the latest", and a base-0 conflict title says the draft builds on no stored version. Both are message wording that change.md leaves to the builder. No spec delta changed after fix-4. The editor test file passed with seeds 31 and 4242, 54 tests and 0 failures each.
- Drift (verify-drift-6). It confirmed that fix-5 touched only show.ex, editor.ex and the editor test file, and that no decision, goal, non-goal or anti-goal changed. It left one suggestion: the paragraph under a base-0 conflict title still says "what that save changed since your version". That suggestion is the last open item below.
- Bars (verify-bars-6). It mutated the code back to the old subtitle and the old conflict title in a throwaway copy of app/. Each mutant failed its new test, and the code as built passed both. The editor tests under two seeds, the format check and a warnings-as-errors compile all passed.
- QA (verify-qa-3, run folder .verify/goodflows/20261210T010400Z-c255689/). It drove all 8 Must scenarios and Should scenario 9 in a browser on an isolated server, and all 9 passed. The checks covered the new-change template, save as version 1 with the member as pusher, refusals and safe preview, the approval withdrawal on save, conflicts with Keep and Discard, artifact uploads that go only to the store origin, locked and deleted changes, a store outage with a resumed pending push, History, and speed. The speed medians were validation 1,058 ms, preview 318 ms and save 220 ms. `goodflows cr validate` passed on the run folder. The tree was dirty, so the run was not uploaded. It also raised two suggestions about the verify skill's object store and launch readiness check.
- Review (verify-review-4). The gs-review of fix-3 raised 7 findings and refuted all 7, leaving no rows.

## Checks reported not_verified

None remain open. Three checks were earlier reported not_verified: the leave dialog on a dirty editor, editing speed in a browser, and no artifact bytes reaching the app's origin. Verifiers drove all three in a browser from verify round 1 onward, and each passed.

## Open items

The open list holds the five questions from held.md. Three ask whether to rebase the spec deltas onto main's text after the merge of origin/main c8a39a7. One asks whether the scripted browser check in the verify skill meets the automated test bar. One asks whether to reword the base-0 conflict paragraph. Because the list is not empty, the change is not archived.
