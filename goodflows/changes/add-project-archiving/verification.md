---
format: goodflows-verification/1
change: add-project-archiving
base: 7eca3ffec3b2024d5cc9de7a3ad12426c286eaac
deltas:
  "merge-coordination": 7ba03a79057607c1457693a2a199ae594b645a194284aa05eb94a9cbfa1d2010
  "projects": 32a92bf39f547fa340b7ba39ac916bab8e6297453739f3907c397435890841cc
  "public-pages": d94058564550d3891a3e0a51a46234724da9918ae548edd3856827f6077a9b08
files:
  "app/lib/good_flows/change_requests.ex": 4a62b4213e580df1c647d727fdf68002c8ca47bce0b294f85aee88cd05da5e6e
  "app/lib/good_flows/merge_leases.ex": e182381c86778f603b44d59fe37fd3a963c7addb89995048109c9c0d674dc67c
  "app/lib/good_flows/merge_queue.ex": 3167040d2ef08c3d24bf6763938e27dabb856f711248c8010f34f975d671acae
  "app/lib/good_flows/projects.ex": c09e40ce626d7f1868f5018bb530d7a13fb2a4e434497f4846f8df1edad31b30
  "app/lib/good_flows/projects/project.ex": 0b3bbdf819d151269db009a0715544658c546502f0d8d91655a47e2d9e3f13d0
  "app/lib/good_flows/public_projects.ex": 39a805faf8aab9bc865706c3861e36c3c060e129b8ce1fa63f23b5526f6f2538
  "app/lib/good_flows_web/api_spec.ex": ed2b43bcc88a6e740802bce6a8f84a2683b864231b5da3f5a4d666c5caa490d5
  "app/lib/good_flows_web/api_version.ex": 00a7a05c1367df1dce62902ecbbaebd865a4c84e77fb47118b8e793d9e9b4c75
  "app/lib/good_flows_web/archived_project.ex": ca8f5eab1565b4886e357762bfe20798783a899d2f756cd650cbede5dd51cfb6
  "app/lib/good_flows_web/components/core_components.ex": 11ab788faaa3cd80abfe0517746ca94d07214141d5537769ccd3cadea568d42f
  "app/lib/good_flows_web/components/layouts.ex": 5d626484ddff2373b402be24ca765380fc163458cd3e3db88624c5c9dc0279cd
  "app/lib/good_flows_web/components/layouts/dashboard.html.heex": 670d3940b884925d2da396425f1ccec7e7f7909d709a4796dee09a4a38570cc8
  "app/lib/good_flows_web/controllers/api/v1/cache_entry_controller.ex": 7e44997193fdb324d72e1ee6f0d405e37e8bb548561b4cf77d210981beb78ba7
  "app/lib/good_flows_web/controllers/api/v1/cache_upload_controller.ex": aab1599aa82be4f80c2f9262aaddc4f4412808845085d950599a4f2d09e247e6
  "app/lib/good_flows_web/controllers/api/v1/project_controller.ex": a73c42cc13b812cd87a1a827d1c29199d0656991836796cb43c9079c3bfd4e21
  "app/lib/good_flows_web/controllers/api/v1/project_json.ex": 2313f77c93b9d56f0a3d46df771beeffb4b840d0eb47b141f59138617e0d3779
  "app/lib/good_flows_web/controllers/api/v1/review_policy_controller.ex": c024fa9f7c1924a6f9b62abe858f8e0811d3a3f04acb7c4ee1d5f141c4714e28
  "app/lib/good_flows_web/controllers/fallback_controller.ex": 74fc008670e5861644df9fc4b31d534b595b8f922c0cd121fe0d20a3bed256cf
  "app/lib/good_flows_web/live/change_request_live/show.ex": 43a74cc00fe490dfe8185466a31ebdb6a3cef1a935024806be73d220b06e4bf5
  "app/lib/good_flows_web/live/change_tag_live/index.ex": 84228529651e9eac78c6a4e41d113eab4673b109ca248b749fa892d38f8cb79e
  "app/lib/good_flows_web/live/project_live/index.ex": 4aba0416c428c1fd534baf2ad440d9a6870c3b1631b85e739c5f8666de983e49
  "app/lib/good_flows_web/live/project_live/settings.ex": ff406ce6a85dbf3a99fb3a4f1845e2035894c9b9a33f58134f6a3635d571c520
  "app/lib/good_flows_web/live/project_live/show.ex": ecb29b289721b771fc4110d5076e4dcf28334b039b456615d7c8f46a957bf529
  "app/lib/good_flows_web/live/stored_change_live/editor.ex": 53683671986d9bacf1bcbebce82bf8156436199441a79acfee6b7bf21988ea36
  "app/lib/good_flows_web/live/stored_change_live/index.ex": da8dcd278550fae43550b8bd0f1ba1be27d9d31e4e3a781707b0919095f20e84
  "app/lib/good_flows_web/live/stored_change_live/show.ex": 8716c5e1817ca7a90b165c1c7c4e8da28708e0712572e5b1cc9b421d37b52bb4
  "app/lib/good_flows_web/mcp/tools.ex": cd659d28b28e318dafa55736a99179c7463c56c719854f6db9f424782ceadd35
  "app/lib/good_flows_web/plugs/deployment_start.ex": 0f65c11d9109897f4f2ac51a82477292a51ab0821f3e84849963d48f3a294064
  "app/lib/good_flows_web/plugs/refuse_archived_project.ex": d0c1dc1674ef55ea80e3491e7801c04d8055371718b434ae9d557a270dc2fad4
  "app/lib/good_flows_web/router.ex": 6eac6b43bc7dbd041ceca460e9e8076456dce33ce4d2a204af1c2e6e828c79a1
  "app/lib/good_flows_web/schemas/project.ex": 68aa899f5c3ed2438e3ae669c89aaed95f7546d2d99ddbfb70f9bbfbe6a953f9
  "app/lib/good_flows_web/schemas/project_archived_response.ex": 8afe77f3b4703f353f2b1327c262251fa2acc3235c2e57462a80ef013b1f90ce
  "app/priv/repo/migrations/20261230120000_add_archived_at_to_projects.exs": 1e30817285196172fa7b5e933a8a4111f331b23d630dcc113d664bc51978b381
  "app/test/good_flows/change_requests/inline_recompute_limit_test.exs": 1528498fb0f42f83c014bdb0ab7e8be39627b6d58b221705221ab04ef73a3bf3
  "app/test/good_flows/mcp/mcp_archived_project_test.exs": 82738946deb3415e7cc7ad500bccc29e9a912f84fa4d5afff67c093dd8c2f618
  "app/test/good_flows/merge_queue_concurrency_test.exs": c24e73921eb223b4e06bbb431496e651692b49bcbc09c928369cac9a3c2465a9
  "app/test/good_flows/projects_archive_recompute_test.exs": ef8d5766d45c5d9900e9127f2c3207787f456efae49fe3a3feb86bffb3b87ecd
  "app/test/good_flows_web/controllers/api/v1/merge_queue_archive_test.exs": ea2ed2fe5932434317e8770782f62066328269b228021085888081cfe3be5b97
  "app/test/good_flows_web/controllers/api/v1/openapi_test.exs": 37911cd16073b1d02b6873ab8562c393f3f4b78d9845320d1b91c73ba559660c
  "app/test/good_flows_web/controllers/api/v1/project_archive_test.exs": e14a9f9fb1686ce27dd061e4ff5637e0743c224069e5eb77e547618b0b98a989
  "app/test/good_flows_web/controllers/api/v1/stored_change_validation_test.exs": ba96d94abcaa6acd39d459c200de9a4ff1801aa8023ff8ff92ea2f70b495a387
  "app/test/good_flows_web/controllers/api/v1/stored_change_work_fields_test.exs": 7b907a07465285fdf34535baae7810f9b33de76153bfb332603c27ee5cf9208a
  "app/test/good_flows_web/controllers/api/v1/version_controller_test.exs": fdb4bfdbf29f03331f8199838a3fd293ec253e3333dab9d1e12eac701efca983
  "app/test/good_flows_web/controllers/public_controller_test.exs": f6b4ce0b01669fb3b8de965fcde1aa756f305c2612a2e1a27b1310e6e7153262
  "app/test/good_flows_web/live/project_archive_live_test.exs": 1da2b68f89a3e9b27864993b215e7256a8bbc2018e3e998d0bb006c449d8417a
open:
  - "An archived project's merge queue stands still | question | .goodflows/build/add-project-archiving/build-3.md | On unarchive, a ready entry gets a new claim window and no new merge_queue_ready event is recorded (D36). Should unarchiving record a merge_queue_ready event for the renewed turn instead? | Recommend: keep it as built, with no new event"
  - "Owners and admins archive and unarchive a project | question | .goodflows/build/add-project-archiving/verify-spec-1.md | The requirement says unarchiving adds no feed event (D11). The catch-up verdict recompute (D30) and the queue advance on unarchive can still record verdict_changed and merge_queue_ready/removed events, which reach webhooks. Does the no-event rule cover only an archive/unarchive event of its own, so those catch-up events are allowed? | Recommend: yes; reword the requirement to say the catch-up recompute and queue advance record their usual events"
  - "An archived project refuses writes | question | .goodflows/build/add-project-archiving/verify-drift-1.md | The 409 is to come before any check of the request body, but body parsing runs first, so a malformed body on an archived project gets 400 and an unparsed content type 415. Accept that order and say so in the requirement? | Recommend: yes, reword to '...and any check of the request body other than parsing it (400 for a body that does not parse, 415 for an unparsed content type)'"
  - "test app/test/good_flows_web/controllers/api/v1/project_archive_test.exs::projects start active | question | .goodflows/build/add-project-archiving/verify-review-1.md | The review would delete this test as a duplicate: another test already asserts archived_at is nil on a fresh project. Delete it? | Recommend: yes, delete it"
  - "unarchive enqueue failure | question | .goodflows/build/add-project-archiving/verify-drift-2.md | When unarchive's catch-up recompute job can't be queued, the unarchive now rolls back, the project stays archived, and the API answers 503 (the dashboard flashes that it is still archived). No requirement states this. Allow it? | Recommend: yes; add to \"Owners and admins archive and unarchive a project\": when the recompute can't be queued, unarchiving changes nothing and responds 503 with retry-after and a message naming the project, described in OpenAPI"
  - "The overview links to project settings and the public page | question | .goodflows/build/add-project-archiving/verify-drift-2.md | The overview now hides \"View public page\" for an archived public project, but the durable project-overview requirement says the link shows whenever the project is public. Add project-overview to the change and modify that requirement? | Recommend: yes; the link shows only while the project is public and not archived"
---

# Verification of add-project-archiving

Three verify rounds checked the build, a credo-only fix followed them, and the full check gate then passed.

## Round 1 (whole branch)

- Spec to code (verify-spec-1) read every ADDED and MODIFIED requirement of the projects, public-pages and merge-coordination deltas against the code, and ran 115 targeted tests with 0 failures. Every requirement is built. It raised two suggestions: the overview's public link on an archived project, and whether the no-feed-event rule allows the catch-up events on unarchive.
- Code to spec (verify-drift-1) mapped each behavior in the diff to a requirement and checked the builder's delta edits D35 and D36. It found that Settings hid the /p URL with no requirement saying so, that unarchive advances the queues at once, and that body parsing answers 400 or 415 before the 409.
- Bars (verify-bars-1) checked every by: user decision, the goals, non-goals, anti-goals and left_to_builder constraints, and the test bar. It found that the test for Must scenario 15 did not cover the board's move controls, and that two dashboard flashes named no project.
- QA (verify-qa-1) drove all 20 Must scenarios through verify-goodflows in run 20261230T004849Z-5082a11, and all 20 passed.
- Review (verify-review-1, from gs-review-1) ran eight roles. It confirmed seven Should fix findings and found two plausible ones, mainly a missing create_change guard on the change page and gaps in the tests.

fix-1 repaired those rows.

## Round 2 (fix-1)

- verify-spec-2 found all 11 rows resolved. It noted that the new 503 on unarchive is not described in OpenAPI.
- verify-drift-2 reproduced that 503 with a scratch test. It also found that the overview link change contradicts the durable project-overview requirement, and that above the inline limit the recompute is queued instead of run inline.
- verify-bars-2 confirmed that the decisions and anti-goals still hold. It flagged the 503 message, which talks about a run and names no project.
- verify-qa-2 drove the Must scenarios that fix-1 could affect (1, 6, 13, 15, 16, 17, 18, 22) in run 20261230T012719Z-5082a11, and all of them passed.
- verify-review-2 (from gs-review-2) found three issues in the editor on the change page: restore_draft was refused, a save in the middle of an upload froze the editor, and no test sent the editor's save events.

fix-2 repaired the three editor rows.

## Round 3 (fix-2)

verify-round3-3 checked fix-2 from spec to code, from code to spec, against the bars, and for production risk. It ran 92 LiveView tests with 0 failures, refuted five candidate risks, and found no rows.

## After the last verify round

fix-3 changed code only to clear the 7 `mix credo --strict` issues found by close-1. It moved nested code into helpers, sorted an alias list and added two aliases, and it changed no behavior. No verify round reran after fix-3. The full gate `goodflows run ci --env orb` then passed all 10 jobs: compile, deps, format, credo, doctor, sobelow, dialyzer, api-version, minimum-cli and test.

The open list holds the six questions in held.md that need a person's answer.

## Not verified

- Should scenarios 14 and 21 did not run. They need a plain member of Acme Corp, and the verify skill does not seed one.
- Should scenario 20 did not run, because every QA check covered Must scenarios only.
- Should scenario 23 was not driven in the app. Only the automated tests merge_queue_archive_test.exs and merge_queue_concurrency_test.exs cover it.
- The second opinion in both gs-review rounds came from a same-vendor subagent (Claude), not from a model of another vendor. Grok CLI is not installed.
- verify-review-2 ran no tests. Its findings come from reading the code.
- Keyboard focus after the archive-offer dialog closes was checked in a browser only. The LiveView test checks only the data-return-focus attribute.
