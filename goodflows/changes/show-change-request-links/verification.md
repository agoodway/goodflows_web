---
format: goodflows-verification/1
change: show-change-request-links
base: 175ba5b91c0c90e806b6448c06c62c8ef02a85e0
deltas:
  "change-request-dashboard": 6702eccea196d9328b083251dcdcc46f37829a283c6a01a17547844f67a0b2f1
files:
  "app/assets/css/app.css": 90489cdf230c4777a1b053c4b92e07d921babb382eeb22fc04afe0a18529e89b
  "app/lib/good_flows_web/components/core_components.ex": 1fca483df43d2c1eb4c6a774b9685718c5f9165fa698178332d9498ed2aeeb66
  "app/lib/good_flows_web/live/change_request_live/show.ex": dae0c0a011cfbae6e77cf3e24d379d0e7dd1766678aba832740f8e5afc2b76eb
  "app/test/good_flows_web/components/core_components_test.exs": c355eac7f491b6e362107e2e47f53dcd2293c3d49b4edaa81680d97b987ae876
  "app/test/good_flows_web/live/change_request_live_test.exs": 7cf6ad534795e3867f86b394ae8fa0a43c1a1a3c32cf386ff8cde42440dbdf88
open:
  - "Visible copy result on every dashboard copy control (D8) | question | .goodflows/build/show-change-request-links/build-1.md | D8 is built in the shared copy control, so the workflow run, run list, API key and test report copy buttons now show \"Copy failed\" visibly, but no requirement in the delta states it for controls other than ticket tags; should the change carry one? | Recommend: add \"Requirement: Copy controls show whether the copy worked. Every dashboard copy control SHALL show the reader, visibly and to screen readers, whether a copy worked; a browser with no clipboard access MUST count as a failed copy.\""
  - "scenario 3.2 | not_verified | .goodflows/build/show-change-request-links/verify-qa-1.md | A secure-origin clipboard-write denial could not be produced in Chromium; step 2 was driven with no clipboard at all (insecure origin), which showed a visible \"Copy failed\". The writeText-rejected path was only read, not seen. Re-drive it in Firefox or with a Chromium site setting? | Recommend: none"
---
# Verification: show-change-request-links

- **Spec to code (verify-spec-1):** checked the three ADDED requirements of the change-request-dashboard delta against the diff (header links line placement, every state, order, empty parts left out, every link shown; ticket copy value; thread new tab with `noopener noreferrer`). All fully built; targeted `mix test` 87 passed. No rows.
- **Drift, code to spec (verify-drift-1):** mapped every user-visible behavior in the diff to a requirement, a left_to_builder entry, or held D8 (visible copy result on the other dashboard copy controls). No rows.
- **Decisions and bars (verify-bars-1):** D1-D8, goals G1-G2, non-goals N1-N3 and left_to_builder bars. Raised bars-1 (copy failure message named no cause or next step) and bars-2 (no test that the links line sits under the badges).
- **QA run (verify-qa-1):** drove Must scenarios 1-4 in a browser (run `.verify/goodflows/20261201T222613Z-175ba5b/`); all passed. Scenario 5 (Should) not run in this pass.
- **Repair 2 (verify-repair-2):** confirmed bars-1 and bars-2 fixed (failure text names cause and next step; `header_subtitle/1` test pins placement); 87 tests passed. Raised repair-1 (hand-copy step hard to follow inside a button).
- **Repair 3 (verify-repair-3):** confirmed repair-1 fixed (selectable value beside the tag); 88 tests passed; re-drove scenarios 1, 3 and 5 (phone width, 32 tickets and 32 threads, no sideways scroll) and all passed. Raised repair3-1 (6 s timeout cut off hand copy) and repair3-2 (`break-all` split short ids).
- **Repair 4 (verify-repair-4):** confirmed repair3-1 and repair3-2 fixed (failure message persists until dismissed or next click, keyboard and pointer dismiss, `Lin-42` on one line); 90 tests passed; re-drove scenarios 3 and 5, both passed. No rows.
- **Close gate:** `goodflows change validate` ok; `goodflows run ci` passed all 8 jobs (compile, test, deps, format, credo, doctor, sobelow, dialyzer).

## Not verified

- **Scenario 3 step 2, secure-origin clipboard-write denial** (verify-qa-1 qa-1, verify-repair-3 repair3-3): Chromium ignores CDP clipboard-write permission denials, so the path where `navigator.clipboard.writeText` rejects on a secure origin was never seen in a browser. Step 2 was driven only with no clipboard at all (insecure origin), which shows the visible failure message; the rejected-promise path was checked by reading the shared `.catch` only. Held in open.
