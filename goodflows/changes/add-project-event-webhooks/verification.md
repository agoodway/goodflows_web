---
format: goodflows-verification/1
change: add-project-event-webhooks
base: 0c4d0b8988352ec44758fa57b53b66100089ce69
deltas:
  "project-event-webhooks": a24b9d8b70a6cd0121dd34787d7913c549e7c10ce16ff538fb4db195afbae40f
  "project-events": 74c842f69d6c96adbeef2fea275a3b15a64c5062e0b422945d09d741720d3267
files:
  "app/config/config.exs": 043a205b69e2f086ac3adda7f777d1e81a0a2b284d7e57cc7ee087427ebe55c3
  "app/config/dev.exs": 2d11309a13a64caefccf47ff2acfcca743648411ccd9409ef6ec9abdd3f06fcb
  "app/config/test.exs": 63ec0619255614213dd68ff8b6501d1e864f4d0e29d59fe701f99f32888c8cf0
  "app/lib/good_flows/accounts.ex": 3fbc745136720cef9efc8699710c0c55bdedc4bfd330641a84e9866adef4209d
  "app/lib/good_flows/application.ex": c142368d16f5466fd1064c98d71152fb983092f3e02f6a3a70081547c00ca193
  "app/lib/good_flows/caches/sweep_job.ex": a7a44dce7c99d9bd7b1aa474b826f76681073a09fd8fc0e999b081ad6a578415
  "app/lib/good_flows/project_events.ex": cab83880d13b8bd19ff66d6e48f9c4afb9a26cbc57243aec4191d181cda6462f
  "app/lib/good_flows/webhooks.ex": bb0e98c3781d6e983ee3bb47e316c2cafa762fc049f2e9298cca3b996308e1be
  "app/lib/good_flows/webhooks/address.ex": 96024e2f458e869e9b0d1d615f172aa142661c3d32ca499857c2215e087f4297
  "app/lib/good_flows/webhooks/delivery.ex": ae863658806c14f3f57b8cbf4cb35de15914a27a4e26e5792909f349dda44cff
  "app/lib/good_flows/webhooks/dispatcher.ex": 1a0dcb3b541d62012c3f0148e6623929204634aa1fb73737463ae2120bab3ca4
  "app/lib/good_flows/webhooks/sender.ex": ba46cbdc3436a43d2f9baae85a364966fa7e0b717c88ab1b57556986eea5bc18
  "app/lib/good_flows/webhooks/webhook.ex": 886eb4d95054afe0fd6a2e5fef8840b90ce6fa27067f7b908cf43df22c8cc8ad
  "app/lib/good_flows_web/api_spec.ex": ff2fff9857006e3c43650d2b78db948d1e48892d3f66d0608ee551f3d8de2df2
  "app/lib/good_flows_web/controllers/api/v1/event_controller.ex": 43f780d907d265da9960f21ddb01eb7c89206a4c7521c18c0a0f13d4447190a9
  "app/lib/good_flows_web/controllers/api/v1/event_json.ex": c6f8b19b8f14de2b6e52ba99fddfd78ebf657b9917f6b5d179767acef6304a2b
  "app/lib/good_flows_web/controllers/api/v1/webhook_controller.ex": 2e5eb0b5ab2651f7c97e52101818ae4e615772121673aa8e927d0bd9278ed601
  "app/lib/good_flows_web/controllers/api/v1/webhook_json.ex": 6036591f63e7ebedc48ad260e27e04180bafdab6479b6fe9dad417c90f6c5f69
  "app/lib/good_flows_web/plugs/body_parsers.ex": 800b08fa0bb9e06ab7f6148a1eeb8f21e25eafb808285591b35a55337f67c989
  "app/lib/good_flows_web/router.ex": 9be9a86c606291b5796e71e21d5d72cbc25102159224a0eac7388436cd5755b7
  "app/lib/good_flows_web/schemas/webhook.ex": 30e554e4dd27095cbe202ea4f76001ee79755ccc4140f741cafdb933d336a7da
  "app/lib/good_flows_web/schemas/webhook_delivery.ex": 305090f66b6e24bbc0103ea6f1c5d8a22a47b075bd64931b759f496db89419ae
  "app/lib/good_flows_web/schemas/webhook_list_response.ex": 0415e510c5a1d907edf1b4d18d35a2af8af8113fb599035ac0cf259895bd8aee
  "app/lib/good_flows_web/schemas/webhook_request.ex": e0b4e6e91e78f769fe5d02a40c63b326d51ad6f4419f7631b9d72bd00171ceca
  "app/lib/good_flows_web/schemas/webhook_response.ex": 05ff3c5441d9eed3e88e33f365eabd6056114043eab5e98e5b6146024e97b21c
  "app/priv/repo/migrations/20261130174330_add_change_request_index_to_project_events.exs": 49dfcaab87b26a33143ef96b7fea5fafa0325b8a0237e7fc8bb13ae6e4cbf243
  "app/priv/repo/migrations/20261130190000_create_project_webhooks.exs": fff95eba9e396cdf99dc23e97408c27c0e284ea7f47c7c7b4df75d47472b50ad
  "app/test/good_flows/migrations/create_projects_migration_test.exs": 7618624f2d5337f2e4e86fa7c868f0331a3704ed4a17a682b21dd491fb91e6dc
  "app/test/good_flows/project_events_test.exs": e928330471c4145302aff28721b001838844e31bc1d329584781e59401ae7146
  "app/test/good_flows/webhooks_cleanup_test.exs": 086b8635b342c4c81b97263fc6bdc73c1aff63ab535c85a9ec1acfbf76285959
  "app/test/good_flows/webhooks_concurrency_test.exs": 211c326d07130c36c05a8438715a1adb9fa0302aa687573211437b2c6e5f5ff2
  "app/test/good_flows/webhooks_delivery_test.exs": eb0b7ab17f976eb78226748f4884808d155842094f77525af605ad8e5ea9e03b
  "app/test/good_flows_web/controllers/api/v1/event_controller_test.exs": ecbb42c9c9cc020f226e3739b71766f0b70b28381a1cd4bc8d2a95f0587a5844
  "app/test/good_flows_web/controllers/api/v1/openapi_test.exs": d04848d5d2d58674d29eb7081529f2526900bba67424e55fd7c05c6d525f03dc
  "app/test/good_flows_web/controllers/api/v1/webhook_controller_test.exs": 33b2f7d3db09c2d97ed70f2160e7061ee6ef007791e86b8a283e222116438870
  "app/test/good_flows_web/controllers/api/v1/webhook_settings_test.exs": 6ca3ac6a561babb9490e74fc4d717fd483070f91987f57b4166ba0af082fd74a
  "app/test/support/webhook_receiver.ex": 3735e722d7a35d08b234c8d9b8b7c2923004164181a9fed21785fa37612a4b67
  "app/test/test_helper.exs": e1080149efc658933ad6efc028a09c5023546b1dc81878af6d8045258f67eed7
  "goodflows/specs/project-events/spec.md": b054f4fc893484bb873084567b07f879828e07751340d5ac5b0ae4c1e2b13c8b
open:
  - "A filtered read moves its cursor past the events it skips | question | .goodflows/build/add-project-event-webhooks/build-1.md | With change_request and an after above the project's newest event, should next_cursor stay at after instead of falling back to the newest id? | Recommend: yes, next_cursor = highest of after, last returned id and newest id read before the page"
  - "A project holds at most 100 webhooks | question | .goodflows/build/add-project-event-webhooks/verify-drift-1.md | The limit 422 is keyed `detail`, which the CLI relies on; pin it in the requirement (\"422 with its error on detail, not on url, types or change_request\")? | Recommend: yes"
  - "Register a webhook | question | .goodflows/build/add-project-event-webhooks/verify-drift-1.md | POST /webhooks follows the strict-JSON body rules (64 KiB 413, 415, 400, 422 on body); state them in the requirement as the other strict-JSON routes do? | Recommend: yes"
  - "Webhook URLs reach only public https hosts | question | .goodflows/build/add-project-event-webhooks/verify-drift-1.md | A URL with userinfo (user:pass@host) registers, and delivery silently drops the userinfo. Refuse it with 422 on url? | Recommend: yes, refuse with 422 on url"
---

# Verification: add-project-event-webhooks

The full gate `goodflows run ci --env orb` passed on the final tree: compile, test (`mix test --include slow`), deps, format, credo, doctor, sobelow and dialyzer. `goodflows change validate` reports 1 ok. Four questions stay open (see `open`). They are held for a person and do not block the build.

## Verify rounds

- **verify-spec-1 (spec → code):** read both deltas, D1–D24 and qa-scenarios, ran the webhook and event test files (104 tests, 0 failures), and probed `Sender.send/3` against real https hosts to check TLS to the pinned IP. Found 2 rows: a leftover delivery survived re-registration, and a dead receiver held a dispatcher slot.
- **verify-drift-1 (code → spec):** mapped every behavior in the diff to a requirement or decision. Raised 3 wire-contract gaps for a person (limit 422 keyed `detail`, strict-JSON body rules, URL userinfo). They are held in `held.md`.
- **verify-bars-1 (decisions, goals, test bar):** ran the webhook tests, doctor, sobelow and dialyzer, and probed `retry_after/2` and TLS checks. Found 6 rows: an invalid Retry-After crashed delivery, dialyzer failed on the test receiver, a Req exception killed the task, the change_request error had no next step, short-form IPv4 literals were accepted, and there was no 10-concurrent-delivery test.
- **verify-qa-1:** drove all 11 Must scenarios on a running instance with real loopback receivers. 11 of 11 passed.
- **verify-spec-2 (after fix-1):** confirmed the 8 fix-1 rows (116 tests, 0 failures). Found a huge-integer Retry-After crash/hang and a trailing-dot IP literal that registered.
- **verify-bars-2 (after fix-1):** checked the new tests against the wrong implementations, the error-wording bar, dialyzer, credo, sobelow and doctor, and drove Must scenarios 2, 4 and 8 again (all passed). Found a flaky concurrency test.
- **verify-spec-3 (after fix-2):** confirmed the 3 fix-2 rows (84 tests, 0 failures, dialyzer and credo clean). Found that a far-future HTTP-date Retry-After was still honored, and that the spec left "invalid" undefined.
- **verify-spec-4 (after fix-3):** confirmed both fix-3 rows and D25, and compared the requirement text with the code case by case. Found that zero-padded delay-seconds were rejected.

## Fix rounds

- **fix-1:** fixed 8 rows: safe Retry-After parsing, dialyzer, rescuing Req exceptions, the change_request next step, lenient IP-literal checks, a 10-receiver concurrency test, deleting stale deliveries when a webhook is re-registered, and `:stop` after a connection error. While adding the concurrency test it found and fixed a real bug: `claim/3` could lease more webhooks than its limit, so the claim now uses a MATERIALIZED CTE.
- **fix-2:** bounded delay-seconds to 86,400 (1–6 digits) and stripped a trailing dot before the IP-literal check. It showed the flaky test came from test isolation (two `mix test` runs on one database, 13 of 25 reproduced), then made the test drain the outbox and assert outbox rows exist.
- **fix-3:** applied the 24 h bound to HTTP dates as well, and tightened the requirement text with decision D25 (by: agent, "Found while building:").
- **fix-4:** changed the delay-seconds regex to `\A0*\d{1,6}\z` so zero-padded values within 24 h are honored. It was checked by its own red/green unit test and by this full gate, not by a separate verify round.

## Not verified

- A1 on unexpected crash paths (a raise inside `Req.post` whose message inspects its options) was read, not provoked. No concrete trigger was found. (verify-spec-1)
- Multi-node behavior (leases across nodes) was judged from the SQL (`FOR UPDATE SKIP LOCKED`, lease token), not run on two nodes. (verify-spec-1)
- The claim-limit test could not be made to fail against the old `claim/3` SQL, because the bad plan depends on table statistics. It still catches a claim with no limit. (fix-1)
- verify-drift-1 judged everything except the two webhook controller test files by reading the code.
- verify-bars-2 drove only Must scenarios 2, 4 and 8. The other 8 were `not_run` ("Not driven in this run") because that round was scoped to the repair. All 11 passed in verify-qa-1.
- The QA runs used a dirty tree, so they predict the verdict and were not uploaded.
