---
format: goodflows-verification/1
change: add-webhook-auth-and-signing
base: b87416b37662f53a9b57a6be6a89f3f0f4d5ae55
deltas:
  "project-event-webhooks": 7a0ac7b4b7fe1c7ff3a2ef3475b41e59a00e4fa531ad751d604ba98a435211d6
files:
  "app/lib/good_flows/webhooks.ex": ab45f1735373ec500831a4a04faa277d5f10c8b725369c182775e1b33d95259e
  "app/lib/good_flows/webhooks/sender.ex": 20f8f141d140fd2168762529b6d8d2443d37f29b3958279f1c44a24e3828a2ab
  "app/lib/good_flows/webhooks/signature.ex": 932b24f078376f347540203ab32780baf19d985cc31d094bfa055bcc08e80a21
  "app/lib/good_flows/webhooks/webhook.ex": b0f6ed0a2366f9f192075fe9796d01d2daba5bfe9eaa37e1bf83ee3104dea6d0
  "app/lib/good_flows_web/api_spec.ex": d01b02261b6066ccedbf372e888e3b03e57f5356325b1cb83d1157005e25de93
  "app/lib/good_flows_web/controllers/api/v1/webhook_controller.ex": ee2badc32b72ad6591956d9d81f0ad558cc31bea46f39bf06e0ca674bffe40d5
  "app/lib/good_flows_web/controllers/api/v1/webhook_json.ex": 83cb16fb36eb1863d554fd8f09d87fa1937e9c32c7fa247ec8bb1671f8185df9
  "app/lib/good_flows_web/plugs/body_parsers.ex": 0ff46403870400bd74263f9f926d5d165330b1c17a0c2fd1e99f1a64e1b65df0
  "app/lib/good_flows_web/router.ex": aa4e2d4fd9266b93132ddbdde771643cdf1ac7684ec0bafbd479c75c1036504e
  "app/lib/good_flows_web/schemas/webhook.ex": b314728b2c59d805964d3626c9df68555c8b00eaeafb20bdb6e300f04f949a2f
  "app/lib/good_flows_web/schemas/webhook_delivery.ex": e50ff7db6fa3530a31aca450066ddc6ddf956df7fee1ed5f1217cd238f2f54f8
  "app/lib/good_flows_web/schemas/webhook_request.ex": e2f62ebc6d3e26f27a4dad6ccebad897278bd2cc9474c0f1256b27fc7ab8d595
  "app/lib/good_flows_web/schemas/webhook_secret_response.ex": 7c655d730cf2561f524d81678fe02a02962429e31c5bc231e453c9b1c0788f0b
  "app/lib/good_flows_web/schemas/webhook_with_secret.ex": 50ee29745654b59599cbcce45649a4bf79041e8495ef8455bf282b63805b3eba
  "app/priv/repo/migrations/20261202130000_add_signing_and_auth_to_project_webhooks.exs": 83bb47a8d102e443a6e684d4f4f8524d151799186c69f2bbde76fcd8a67becd3
  "app/test/good_flows/webhooks_concurrency_test.exs": 3880f81bb5c59af5055d8339f0ca415a839fc76df4f2ae4f0c88540d654b3d01
  "app/test/good_flows/webhooks_delivery_test.exs": cb5829465ac6936e13b58b2f6837b179ce1fa488cb78ec4622f685e22b6f81dc
  "app/test/good_flows_web/controllers/api/v1/openapi_test.exs": 06e204457942ccecc6de813ff9c6a6830c7aa5f53abbd290eed1071584b56028
  "app/test/good_flows_web/controllers/api/v1/webhook_controller_test.exs": 820c9400b3d9b9fa201910fbd7b202ad52dad4b34b5c1d6ba9c6d798e1b27ce2
  "app/test/support/standard_webhooks.ex": ce865e31e8eae94a5b7a92c9b4291010e0512ba1c09ec9b1129bd26bd563f808
open: []
---

# Verification: add-webhook-auth-and-signing

## What each verifier checked

- **verify-spec-1.** Read the code against every requirement in the `project-event-webhooks` delta (2 ADDED, 5 MODIFIED): Standard Webhooks v1 signing, secret rotation, register with `auth_token`, no token or secret in webhook objects or logs, delivery headers, 401/403 disabling, and the OpenAPI routes. Ran the four touched webhook test files: 108 tests, 0 failures. Found every requirement built as written. No rows.
- **verify-drift-1.** Mapped every observable behavior in the diff to a requirement or decision. Found no unstated behavior and nothing built beyond the change. `change.md` is identical to `change-approved.md`. No rows. This was a static read with no tests run.
- **verify-bars-1.** Checked decisions D1–D19, the goals, non-goals and anti-goals (A1–A3), and the left_to_builder bars. Used mutation probes: the `log: false` and auth_token regex mutants were caught, but a `[\x21-\x7F]` mutant passed. Rows: bars-1, untested DEL and C0 auth_token bytes; bars-2, the generic 404 on rotating an unknown id. Both were fixed in fix-1.
- **verify-qa-1.** Drove all 13 QA scenarios in the running app (`.verify/goodflows/20261202T103915Z-b87416b/`, outcome pass) and checked signatures with the official `standardwebhooks` Python library. All 13 passed. Row qa-1 (suggestion): the verify skill's feature map does not cover auth/signing. Row qa-2 (not_verified): scenario 3 was run on a simulated pre-change row, not on a real migration upgrade path.
- **verify-repair-2.** Checked fix-1. bars-1 was fixed, and bars-2 was fixed apart from a test gap. Rows: repair-1, a non-UTF-8 rotate id (`%FF`) raised `Jason.EncodeError` and returned 500 instead of 404; repair-2, the 404 test did not assert the whole body. Webhook tests: 114 tests, 0 failures. Both rows were fixed in fix-2.
- **verify-qa-2.** Re-drove scenarios 3, 5 and 9 (`.verify/goodflows/20261202T105313Z-b87416b/`, outcome partial; the other scenarios were not_run because they passed in qa-1 and fix-1 did not touch them). Scenario 3 ran on a real upgrade path: a database built and used by base `b87416b` code, then migrated forward. The first delivery got a secret and verified after rotation. Scenarios 5 and 9 passed, including the DEL, SOH and ESC refusals. qa-1 is carried over as a suggestion.
- **verify-repair-3.** Checked fix-2 with 25 rotate-id probes: invalid UTF-8, unknown, other-project and other-account ids, escaping and long ids. Every probe returned 404 with exactly `{"errors": {"detail": …}}`, and none leaked another project or touched another webhook's secrets. Three mutations confirmed that the tests catch the regressions. No drift. Webhook and openapi tests: 116 tests, 0 failures. No rows.

## Not verified

- verify-qa-1 marked scenario 3 not_verified because it ran on a simulated pre-change row rather than a real migration upgrade. verify-qa-2 later drove it on a real upgrade path from `b87416b`, and it passed.
- verify-drift-1 did not run tests, because the database was shared with the other verifiers.
- verify-repair-3 did not run the `:slow`-tagged test or the full gate. The full gate (`goodflows run ci`) passed at close-2.

## Open suggestions (not blocking)

- qa-1: `.agents/skills/verify-goodflows/features/project-webhooks.md` should describe auth_token, the signing headers, rotate_secret and the 401/403-with-token disable, and list the new paths.
