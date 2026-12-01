---
format: goodflows-verification/1
change: add-project-event-webhooks
base: 0c4d0b8988352ec44758fa57b53b66100089ce69
deltas:
  "project-event-webhooks": 2c7d9cf07df7ab3d1164fea4c674bb962e8190591af17c777225baf91b320cf1
  "project-events": 34d3ba4c6684f644dd3a1226514ac0db42050dbf72b19dd7d880f8e9f926b93b
files:
  ".agents/skills/verify-goodflows/SKILL.md": af8e325d4fee01dfdd8ae27ece08cf714f5739ab4bb1499052c9b2ad47905a5f
  ".agents/skills/verify-goodflows/features/README.md": f35e5d35ca620a0623a081eabe84ef04dffa5a7cd247f62848ade2d5a77e96e9
  ".agents/skills/verify-goodflows/features/project-webhooks.md": 2cf4c21c045bacceb3bb822e4c0ed7d38c1d02b4ccae0e065e41126a3dbbd956
  ".agents/skills/verify-goodflows/scripts/webhook-receiver": 5bf82ea79f42c1febdd9eaf5455bd7bf2820271b63282d5b03cd768c2aab13ce
  "app/config/config.exs": 043a205b69e2f086ac3adda7f777d1e81a0a2b284d7e57cc7ee087427ebe55c3
  "app/config/dev.exs": 2d11309a13a64caefccf47ff2acfcca743648411ccd9409ef6ec9abdd3f06fcb
  "app/config/test.exs": 63ec0619255614213dd68ff8b6501d1e864f4d0e29d59fe701f99f32888c8cf0
  "app/lib/good_flows/accounts.ex": 3fbc745136720cef9efc8699710c0c55bdedc4bfd330641a84e9866adef4209d
  "app/lib/good_flows/application.ex": c142368d16f5466fd1064c98d71152fb983092f3e02f6a3a70081547c00ca193
  "app/lib/good_flows/caches/sweep_job.ex": a7a44dce7c99d9bd7b1aa474b826f76681073a09fd8fc0e999b081ad6a578415
  "app/lib/good_flows/project_events.ex": 37772f926d1ff36428e546678e43038bcb6cd79fd72fce3ae0b14e5123b0ada5
  "app/lib/good_flows/webhooks.ex": bb0e98c3781d6e983ee3bb47e316c2cafa762fc049f2e9298cca3b996308e1be
  "app/lib/good_flows/webhooks/address.ex": 9445930f93168233514e72d44e65e061b13873da6a7d932210c1c1f6b4a23756
  "app/lib/good_flows/webhooks/delivery.ex": ae863658806c14f3f57b8cbf4cb35de15914a27a4e26e5792909f349dda44cff
  "app/lib/good_flows/webhooks/dispatcher.ex": 1a0dcb3b541d62012c3f0148e6623929204634aa1fb73737463ae2120bab3ca4
  "app/lib/good_flows/webhooks/sender.ex": ba46cbdc3436a43d2f9baae85a364966fa7e0b717c88ab1b57556986eea5bc18
  "app/lib/good_flows/webhooks/webhook.ex": 886eb4d95054afe0fd6a2e5fef8840b90ce6fa27067f7b908cf43df22c8cc8ad
  "app/lib/good_flows_web/api_spec.ex": ff2fff9857006e3c43650d2b78db948d1e48892d3f66d0608ee551f3d8de2df2
  "app/lib/good_flows_web/controllers/api/v1/event_controller.ex": 38b3f2ac70d276f2ef6baac5c0bc7e11ed53c3711445198ae442a1735a095928
  "app/lib/good_flows_web/controllers/api/v1/event_json.ex": c6f8b19b8f14de2b6e52ba99fddfd78ebf657b9917f6b5d179767acef6304a2b
  "app/lib/good_flows_web/controllers/api/v1/webhook_controller.ex": 81089dab37d5af248c421fb6f6d78d5e2896082fdafbb1e51b00133197ff1746
  "app/lib/good_flows_web/controllers/api/v1/webhook_json.ex": 6036591f63e7ebedc48ad260e27e04180bafdab6479b6fe9dad417c90f6c5f69
  "app/lib/good_flows_web/plugs/body_parsers.ex": 800b08fa0bb9e06ab7f6148a1eeb8f21e25eafb808285591b35a55337f67c989
  "app/lib/good_flows_web/router.ex": 9be9a86c606291b5796e71e21d5d72cbc25102159224a0eac7388436cd5755b7
  "app/lib/good_flows_web/schemas/project_event_list_response.ex": 68b0ab4969e2e059cc1752cbd91f9fce77a768a3b562934e10a059181bcdd084
  "app/lib/good_flows_web/schemas/webhook.ex": 30e554e4dd27095cbe202ea4f76001ee79755ccc4140f741cafdb933d336a7da
  "app/lib/good_flows_web/schemas/webhook_delivery.ex": 305090f66b6e24bbc0103ea6f1c5d8a22a47b075bd64931b759f496db89419ae
  "app/lib/good_flows_web/schemas/webhook_list_response.ex": 0415e510c5a1d907edf1b4d18d35a2af8af8113fb599035ac0cf259895bd8aee
  "app/lib/good_flows_web/schemas/webhook_request.ex": d137634b4df2802dd62b630b8edeca0960b4c298ba93a949527cfe0f4398c302
  "app/lib/good_flows_web/schemas/webhook_response.ex": 05ff3c5441d9eed3e88e33f365eabd6056114043eab5e98e5b6146024e97b21c
  "app/priv/repo/migrations/20261130174330_add_change_request_index_to_project_events.exs": 49dfcaab87b26a33143ef96b7fea5fafa0325b8a0237e7fc8bb13ae6e4cbf243
  "app/priv/repo/migrations/20261130190000_create_project_webhooks.exs": fff95eba9e396cdf99dc23e97408c27c0e284ea7f47c7c7b4df75d47472b50ad
  "app/test/good_flows/migrations/create_projects_migration_test.exs": 7618624f2d5337f2e4e86fa7c868f0331a3704ed4a17a682b21dd491fb91e6dc
  "app/test/good_flows/project_events_test.exs": 7a2043bfa6d7d69ba2b6f2f628e6eb7684fa2199c14a28677a5b1ef8d475f7e6
  "app/test/good_flows/webhooks_cleanup_test.exs": 086b8635b342c4c81b97263fc6bdc73c1aff63ab535c85a9ec1acfbf76285959
  "app/test/good_flows/webhooks_concurrency_test.exs": 211c326d07130c36c05a8438715a1adb9fa0302aa687573211437b2c6e5f5ff2
  "app/test/good_flows/webhooks_delivery_test.exs": eb0b7ab17f976eb78226748f4884808d155842094f77525af605ad8e5ea9e03b
  "app/test/good_flows_web/controllers/api/v1/event_controller_test.exs": ecbb42c9c9cc020f226e3739b71766f0b70b28381a1cd4bc8d2a95f0587a5844
  "app/test/good_flows_web/controllers/api/v1/openapi_test.exs": d04848d5d2d58674d29eb7081529f2526900bba67424e55fd7c05c6d525f03dc
  "app/test/good_flows_web/controllers/api/v1/webhook_controller_test.exs": 74804afe8880977fb0949d265e04cb668dba314f75fa6f482b630873780e56ad
  "app/test/good_flows_web/controllers/api/v1/webhook_settings_test.exs": 6ca3ac6a561babb9490e74fc4d717fd483070f91987f57b4166ba0af082fd74a
  "app/test/support/webhook_receiver.ex": 3735e722d7a35d08b234c8d9b8b7c2923004164181a9fed21785fa37612a4b67
  "app/test/test_helper.exs": e1080149efc658933ad6efc028a09c5023546b1dc81878af6d8045258f67eed7
  "goodflows/specs/project-events/spec.md": b054f4fc893484bb873084567b07f879828e07751340d5ac5b0ae4c1e2b13c8b
open: []
---

# Verification: add-project-event-webhooks

The full gate `goodflows run ci --env orb` passed on the final tree: compile, test (`mix test --include slow`), deps, format, credo, doctor, sobelow and dialyzer. `goodflows change validate` reports 1 ok. The four questions that were held earlier were answered yes on change request #15 and applied as D26–D29 (by: user), so nothing is open.

## Verify rounds

- **verify-spec-1 (spec → code):** read both deltas, D1–D24 and qa-scenarios, ran the webhook and event test files (104 tests, 0 failures), and probed `Sender.send/3` against real https hosts to check TLS to the pinned IP. Found 2 rows: a leftover delivery survived re-registration, and a dead receiver held a dispatcher slot.
- **verify-drift-1 (code → spec):** mapped every behavior in the diff to a requirement or decision. Raised 3 wire-contract gaps for a person (limit 422 keyed `detail`, strict-JSON body rules, URL userinfo). They are held in `held.md`.
- **verify-bars-1 (decisions, goals, test bar):** ran the webhook tests, doctor, sobelow and dialyzer, and probed `retry_after/2` and TLS checks. Found 6 rows: an invalid Retry-After crashed delivery, dialyzer failed on the test receiver, a Req exception killed the task, the change_request error had no next step, short-form IPv4 literals were accepted, and there was no 10-concurrent-delivery test.
- **verify-qa-1:** drove all 11 Must scenarios on a running instance with real loopback receivers. 11 of 11 passed.
- **verify-spec-2 (after fix-1):** confirmed the 8 fix-1 rows (116 tests, 0 failures). Found a huge-integer Retry-After crash/hang and a trailing-dot IP literal that registered.
- **verify-bars-2 (after fix-1):** checked the new tests against the wrong implementations, the error-wording bar, dialyzer, credo, sobelow and doctor, and drove Must scenarios 2, 4 and 8 again (all passed). Found a flaky concurrency test.
- **verify-spec-3 (after fix-2):** confirmed the 3 fix-2 rows (84 tests, 0 failures, dialyzer and credo clean). Found that a far-future HTTP-date Retry-After was still honored, and that the spec left "invalid" undefined.
- **verify-spec-4 (after fix-3):** confirmed both fix-3 rows and D25, and compared the requirement text with the code case by case. Found that zero-padded delay-seconds were rejected.
- **verify-spec-5 (repair for D26–D29):** checked the four requirements the answers changed, from the spec to the code, with probes against `ProjectEvents.read/3`, `Address.check_url/1` and HTTP (38 tests, 0 failures). The filtered cursor never falls below `after`, a URL with userinfo is 422 on `url`, the 101st webhook is 422 on `detail`, and `POST /webhooks` follows the strict-JSON rules. Found 3 suggestions: the OpenAPI text omitted the userinfo refusal, a percent-encoded `@` in a host is accepted (spec-2), and the strict-JSON test missed Content-Encoding and nesting depth.
- **verify-drift-2 (code → spec, repair round):** mapped each repaired behavior to the requirement that cites D26–D29 (73 tests, 0 failures). Found 3 suggestions: the `next_cursor` OpenAPI description contradicted the filtered rule, the requirement did not name an empty `@` userinfo, and the OpenAPI URL rules omitted userinfo.
- **verify-bars-3 (decisions, test bar, repair round):** confirmed only D23–D29 were appended to the approved decisions and that D26–D29 match the answers, and read each new test against a plausible wrong implementation. Found 1 warning (no test for depth over 8 or a non-identity Content-Encoding on this route) and 2 suggestions (the 64 KiB limit was not pinned from below, and the userinfo message wording).

## Fix rounds

- **fix-1:** fixed 8 rows: safe Retry-After parsing, dialyzer, rescuing Req exceptions, the change_request next step, lenient IP-literal checks, a 10-receiver concurrency test, deleting stale deliveries when a webhook is re-registered, and `:stop` after a connection error. While adding the concurrency test it found and fixed a real bug: `claim/3` could lease more webhooks than its limit, so the claim now uses a MATERIALIZED CTE.
- **fix-2:** bounded delay-seconds to 86,400 (1–6 digits) and stripped a trailing dot before the IP-literal check. It showed the flaky test came from test isolation (two `mix test` runs on one database, 13 of 25 reproduced), then made the test drain the outbox and assert outbox rows exist.
- **fix-3:** applied the 24 h bound to HTTP dates as well, and tightened the requirement text with decision D25 (by: agent, "Found while building:").
- **fix-4:** changed the delay-seconds regex to `\A0*\d{1,6}\z` so zero-padded values within 24 h are honored. It was checked by its own red/green unit test and by this full gate, not by a separate verify round.
- **fix-5:** fixed 7 rows from the repair round: Content-Encoding gzip → 415, 9-level nesting → 422 on `body` and a body just under 64 KiB that is not 413 were added to the strict-JSON test; the userinfo message now says "send the URL without the part before @ in its host"; the `next_cursor` description states the filtered rule; "Register a webhook" names an empty `@`; and the webhook create description and `WebhookRequest.url` mention the userinfo refusal (55 tests, 0 failures). spec-2 (refusing `%` in a host) was left unfixed: it adds behavior beyond D29 and was only a suggestion. fix-5 was checked by its own tests and by this full gate, not by a separate verify round.

## Not verified

- A1 on unexpected crash paths (a raise inside `Req.post` whose message inspects its options) was read, not provoked. No concrete trigger was found. (verify-spec-1)
- Multi-node behavior (leases across nodes) was judged from the SQL (`FOR UPDATE SKIP LOCKED`, lease token), not run on two nodes. (verify-spec-1)
- The claim-limit test could not be made to fail against the old `claim/3` SQL, because the bad plan depends on table statistics. It still catches a claim with no limit. (fix-1)
- verify-drift-1 judged everything except the two webhook controller test files by reading the code.
- verify-bars-2 drove only Must scenarios 2, 4 and 8. The other 8 were `not_run` ("Not driven in this run") because that round was scoped to the repair. All 11 passed in verify-qa-1.
- verify-spec-5 did not probe the delivery side of "Webhook URLs reach only public https hosts" again, because the repair did not change it.
- verify-bars-3 judged the new tests by reading them, not by mutation, because that round was read-only.
- No QA scenario was driven again after the D26–D29 repair. The repaired behavior was checked by tests, probes and this full gate.
- The QA runs used a dirty tree, so they predict the verdict and were not uploaded.
