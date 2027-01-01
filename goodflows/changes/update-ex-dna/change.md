---
format: goodflows-change/2
id: update-ex-dna
size: small
door: two_way
type: chore
capabilities: []
depends_on: []
goals:
  - {id: G1, text: "Credo finishes in a full CI run on a busy machine instead of crashing on a fixed 5-second limit"}
non_goals:
  - {id: N1, text: "Changing app code, CI settings, or any credo setting other than what the duplicate-code check does when it crashes"}
  - {id: N2, text: "Changing where ex_slop, the other credo add-on from GitHub, comes from"}
anti_goals: []
links:
  threads: ["https://ampcode.com/threads/T-9d3d0376-2522-44ba-a8e9-22a88257e164"]
decisions:
  - id: D1
    question: Where does ex_dna come from?
    answer: The bounded-clone-detection branch of agoodway/ex_dna, which is upstream 1.6.0 plus two commits
    by: user
    why: "tbrewer: \"we should be using https://github.com/agoodway/ex_dna\", then \"use bounded-clone-detection to get upstream 1.6.0\""
    rejected: [the 1.6.0 release on Hex, the fork's master branch, which is still based on 1.5.4]
  - id: D2
    question: Which commit does the lock file name?
    answer: 5cbd717cc46d01f7379bb46d416798606fa6b167
    by: agent
    why: It was the tip of the branch when the change was written, and it is the commit that was tested under load
    rejected: []
  - id: D3
    question: What happens when the duplicate-code check crashes on one file?
    answer: The whole credo run fails, as it does today. The new version would otherwise print a warning, skip the file and go on
    by: user
    why: "tbrewer: \"Use on_error: :raise so a crash fails CI\""
    rejected: ["keep the new version's default, which warns and skips the file"]
left_to_builder:
  - How the dependency line in app/mix.exs is laid out, as long as mix format accepts it
---

## Why

Credo crashed in full CI runs and blocked the merge of change request #78. Its duplicate-code check, `ex_dna` 1.5.4, allows each file 5 seconds. When credo shares the machine with the tests and dialyzer, a file can take longer, and credo then stops before it reports anything.

With the CPUs overloaded in the same way, credo crashed in 3 of 4 runs with the current version and, in a later series on the same `main` commit, in 0 of 4 with the new one. Every run that finished found no issues.

## Scope

- `app/mix.exs`: `ex_dna` comes from the `bounded-clone-detection` branch of `agoodway/ex_dna` instead of the `master` branch of `dannote/ex_dna`. It stays a dev and test dependency.
- `app/mix.lock`: the entry for `ex_dna`, and no other entry.
- `app/.credo.exs`: the duplicate-code check gets `on_error: :raise`, and no other setting changes.

If the duplicate-code check crashes on a file, credo still fails, and so does CI. Without the setting, the new version would only warn and skip that file.

Production does not change, because releases leave `ex_dna` out.

The branch is also the source of an open upstream pull request. If someone rewrites or deletes it, a fresh checkout may no longer be able to fetch the locked commit, and the lock file then needs a new one.
