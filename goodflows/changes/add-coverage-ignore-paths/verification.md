---
format: goodflows-verification/1
change: add-coverage-ignore-paths
base: b0453498317d6fbb23d8399464eeb4eb0902690a
deltas:
  "review-policy": 655a027c0b9dfa60d5287dac89af32e96729a850f2041a473cf406964ac2fc00
files:
  "app/lib/good_flows/change_requests/rules.ex": bf010d5b1b5989e42cd2e051690a90aed87f2f1cbf161857f0fd4bf785a4954e
  "app/lib/good_flows/review/packet.ex": 0e6e2359a3a8a9325bd8f245a3d381581bfd6979f4c4ac9a3a0042a8df82f10f
  "app/lib/good_flows/review_policies.ex": e44a5fdb940cea2d5ad5c75324a4998765479c164ec652c17172fdd8c3f8bdd5
  "app/lib/good_flows/review_policies/document.ex": b1dfbc5e2781be17b87e928604fc35221e29dc8c04b70db900fcabc5e64f696a
  "app/lib/good_flows/review_policies/glob.ex": 01747b30e0b6a028bc7275062799aa0fc88e3db4f21f8dc099ae7bcd992f5170
  "app/lib/good_flows_web/live/review_policy_live/show.ex": bdc67d343ad19d20107881e248a79fc4cd0a51fe2488fc2091260774f50cbb9f
  "app/lib/good_flows_web/schemas/review_policy_document.ex": 267b0018caabd528756b1dafeb71b4f803b77fd387ab4876a8dbaf45d6e884ed
  "app/test/good_flows/change_requests/grading_rules_test.exs": 1084d66b620765bfeea05c36475676514dfdf4fc7013421bbca536ac08a8e8af
  "app/test/good_flows_web/controllers/api/v1/change_request_grading_flow_test.exs": bb816f5e2f1bd7c2a4bd2f523ac2710ef0a5f99750b04cb030ddab7d6c9a042d
  "app/test/good_flows_web/controllers/api/v1/review_controller_test.exs": de8e1ef9aea77174d0d921f91251e4243ada4bffc2d5ceff69df2d2127d0b2ff
  "app/test/good_flows_web/controllers/api/v1/review_policy_controller_test.exs": 1761765bc462b1431579ffb3c785ece78caf45f316b868c341defa7f0e775024
  "openspec/specs/feature-index/spec.md": bb2d3b9ccd3debeaf5c8d3fdad22d5972c7b2410197ebfc884e34812ab4b7055
  "openspec/specs/review-policy/spec.md": 4ca2da674294a7db844d20c68179e8428d6446051dba29d627269008a1904f63
open:
  - "scenario 5.2 | question | .goodflows/build/add-coverage-ignore-paths/build-1.md | Step 2 expects the earlier ci run to still count after a docs-only commit, but required workflow runs only count on the exact head; evidence.ignore_paths only carries verify runs and diff-set revisions over. Reword step 2? | Recommend: reword to \"the earlier verify run still counts; ci still needs a run on the new head\""
  - "review-policy feature files | question | .goodflows/build/add-coverage-ignore-paths/verify-qa-1.md | No verify-goodflows feature file maps the review-policy code (review_policies.ex, review_policies/document.ex, review_policy_live/show.ex, schemas/review_policy_document.ex), so the change request will get unmapped_area items. Add a review-policy feature file via gs-maintain-verification-skill and sync the index? | Recommend: yes, add a review-policy feature file"
---

# Verification: add-coverage-ignore-paths

## What each verifier checked

- **verify-spec-1:** traced each of the three ADDED review-policy requirements to code (`document.ex` default, validation and `active_settings`; `rules.ex` mapping with `ignore ++ coverage_ignore`; `packet.ex` undriven item paths; `grading.ex` reading only `:ignore`) and to tests. Ran the four changed test files: 77 tests, 0 failures. Raised spec-1 (no test that `paths`/`size` still see a coverage-ignored file).
- **verify-drift-1:** mapped every behavior in the diff to a requirement and found none without one, and no requirement without code. Confirmed `map_files` has a single caller and the openspec edits match. No rows.
- **verify-bars-1:** checked decisions D1–D5, goals, non-goals, anti-goal A1, and the left_to_builder bars; confirmed change.md matches change-approved.md. Raised bars-1 (glob errors only said "is invalid"), bars-2 (no rename/copy or mixed-list tests), bars-3 (no tests that diff set revision naming, `paths` and `size` ignore coverage globs).
- **verify-qa-1:** drove all seven QA scenarios through verify-goodflows on a fresh instance (run folder `.verify/goodflows/20261129T214932Z-b045349/`). Scenarios 1, 2, 3, 4, 6, 7 passed; scenario 5 step 1 passed and step 2 failed as written, which is held as the scenario 5.2 question. Raised qa-1 (glob error text) and qa-2 (no feature file covers the review-policy code, held for a person).
- **verify-repair-2:** confirmed fix-1 resolves spec-1, bars-1, bars-2 and bars-3, with four mutations that each made a new test fail; ran the related tests (100 tests, 0 failures); judged the new `Glob.error/1` text acceptable since no spec or test contracts the message prose. No rows.
- **close-1:** `goodflows change validate` ok; `goodflows run ci` passed all 8 jobs (compile, test, deps, format, credo, doctor, sobelow, dialyzer).

## Not verified

No verifier reported a check as not_verified. These were left unchecked, with the reason given:

- The verify-qa-1 run was made from a dirty tree, so it predicts the verdict and was not uploaded.
- Verify-run carry-over under A1 was not driven end to end (verify-qa-1): the scenario does not ask for it; the automated flow tests cover it.
- Mutation M2 (drop coverage files before `paths` and `size`) was not rerun by verify-repair-2; it relied on reading the test and on fix-1's report.
- Whether the goodflows CLI matches on the old "is invalid" text (verify-repair-2): the CLI lives outside this repository.
- Scenario 5 step 2 was not judged by verify-bars-1 because it is held as a question.
