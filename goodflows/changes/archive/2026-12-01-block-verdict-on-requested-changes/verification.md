---
format: goodflows-verification/1
change: block-verdict-on-requested-changes
base: 1f1f47ac04f53282feadf08478f1cef4996dda79
deltas:
  "change-request-dashboard": 7d8fefd7426d5b2c4a43e1d5d42087267e19fdc7c73372538f2e6b2859f919c9
  "change-request-review": d732c225134ed39bd30fe278b3720f99f62de215bad8039e2b3366cd0919dc8a
files:
  ".agents/skills/verify-goodflows/features/change-request-page.md": 5c6467c5962c4258811ca07a2516fe25fbef8241e5804ae4151315894c0f8240
  ".agents/skills/verify-goodflows/features/change-requests-api.md": 7cca1e0fb57fbd91854e07f591fc8b067f84f96b4e20607fc51080d2ff6d8bdf
  "app/lib/good_flows/change_requests.ex": b0232450002b13c77e8b4c81cddefa71bfe16a7ca3aee07a384b51baf85f9779
  "app/lib/good_flows/change_requests/verdict.ex": 7cce77efac72d1806666a67a18bc65b03ed6dc6ac81afa4ba11952c7e789da04
  "app/lib/good_flows/release.ex": bc1fe1484b1a657fd074143a58021ef6d52ae1f6f76978c411368a7120e28bfe
  "app/lib/good_flows/review/items.ex": 183cc7b9c61d118bc7db8f5f1f46998f5daae23d0c82f07635b742119b5a334d
  "app/lib/good_flows_web/api_spec.ex": cff407b45775c6caa2bed103a13a613dd84a2e2e377df709c401afa55cd75710
  "app/lib/good_flows_web/controllers/api/v1/change_request_json.ex": a649195025130819d00d634358f54c823a26eaba9a5d51a024f6cc29b3799b52
  "app/lib/good_flows_web/live/change_request_live/show.ex": bff5dc870690c189444d43ddc9544f23e1753db2205aeb7a3550c572a5a55e12
  "app/lib/good_flows_web/schemas/verdict.ex": cdcda7ecc314e008163e77690de521da50417f8acda5027a3fb71b2c8b1aadc1
  "app/rel/overlays/bin/recompute_verdicts": 6e93fa54a4d250f763e6a0cfe2849b9e6ac944a1367d72b1914f28c7fdd2d9e3
  "app/test/good_flows/review/items_test.exs": ee99c40efbe9961e873859b0d6fb13da62497c695a0c72294549bf2ea6121512
  "app/test/good_flows_web/controllers/api/v1/change_request_grading_flow_test.exs": 2f55e57fa3e9b80d8edddca1a72103cdf554854232ca601ecd571048468f6a26
  "app/test/good_flows_web/controllers/api/v1/change_request_review_flow_test.exs": 8d24a9c76bc391aa2be1c7fa92b9f7f8905eae25e9d9d4334a7c6cd7e2159385
  "app/test/good_flows_web/controllers/api/v1/requested_changes_test.exs": 597759715bb8222ff7ce0e8c1c8abb16e9c4ac321484805f26343c079e1dab41
  "app/test/good_flows_web/controllers/api/v1/review_controller_test.exs": 266ebea8089773241aac04114ef07ebfc8f729bd3c6254c88324e30f58fdf184
  "app/test/good_flows_web/live/change_request_live_test.exs": aaa1e5ea7b5f2f9e41514c41fe01cb04e5fe34c8b49f87c4e7fff0d5f208fc66
  "goodflows/specs/change-request-review/spec.md": b78a530dcdc2c10add502d150b495571228d767b3864347a7377b2249bc10cc1
  "goodflows/specs/change-requests/spec.md": 41d22f6eb2df400a4d0ca755261f466d5fe60007a46f55fd523570c53f4753fa
open: []
---

# Verification of block-verdict-on-requested-changes

Close gate (close 1 and again at close 2, at b220725 with no code change in between): `goodflows change validate` ok (1 checked, 0 failed); `goodflows run ci --env orb` passed all eight jobs (compile, test, deps, format, credo, doctor, sobelow, dialyzer).

## What each verifier checked

- **Spec** (verify-spec-1, verify-spec-2): every delta requirement traced to code and tests in both rounds. Round 1 covered the full branch and found only spec-1 (D6 named `openspec/specs`, which no longer exists), fixed by D10. Round 2 rechecked the repair: per-change-request rescue in `recompute_active/0`, the `{count, failed}` return and the release raise. Targeted tests: 132 tests, 0 failures.
- **Drift** (verify-drift-1, verify-drift-2): spec edits made during the build (D9, D10) are `by: agent` with "Found while building:" and cited on the requirements they touch; every observable behavior of the code, including the repair, maps to a requirement or a `left_to_builder` entry. No secrets reach the new error log. 84 tests, 0 failures.
- **Bars** (verify-bars-1, verify-bars-2): decisions D1 to D10, goals, non-goals, anti-goals and `left_to_builder` held. Round 1 raised bars-1 (no test for excluding `scenario_set_approval`), bars-2 (panel count only tested for 1 item) and bars-3 (a raising recompute aborted the post-deploy run); round 2 confirmed all three fixed by tests that fail on the wrong implementation.
- **QA** (verify-qa-1, verify-qa-2): the qa-scenarios run through `verify-goodflows` against a running instance. Must scenarios 1, 3, 4, 5, 6, 7 and 8 passed in both rounds; scenario 7 was run through `Release.recompute_active_verdicts/0` and a real `bin/recompute_verdicts` release build against verdicts written by the pre-change server, with a second run recording no event. `goodflows cr validate` on each run folder: ok.

## Not verified

- Should scenario 2 (a reject on a `diff_set_weakened` item) was not driven live: it needs an accepted baseline digest and a weakening diff set version. Only `requested_changes_test.exs` covers it, and that test passes. Resolution: tbrewer accepted the automated test as enough for a Should.
- A built release with a broken change request was not run: whether `bin/recompute_verdicts` prints the per-change-request `Logger.error` lines before its non-zero exit is shown only under `elixir -e` and `capture_log`. The release raise itself names each failed change request. Resolution: tbrewer accepted it (approved review item on change request #13) and will run `bin/recompute_verdicts` on staging first after deploy.

## Settled open items

The first close left three open lines; tbrewer settled all three, and `held.md` is empty.

1. Scenario 2 not driven live (not_verified): settled. The automated test `requested_changes_test.exs` is enough for a Should; no live run.
2. The verify skill's change-requests-api recipe does not name the `[[jobs]]` fields (question): settled. It is fixed later with gs-maintain-verification-skill, outside this change.
3. The per-change-request error log of `bin/recompute_verdicts` not checked in a built release (not_verified): accepted, through an approved review item on change request #13; `bin/recompute_verdicts` runs on staging first after deploy.
