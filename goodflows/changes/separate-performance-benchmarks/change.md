---
format: goodflows-change/2
id: separate-performance-benchmarks
size: small
door: two_way
capabilities: [test-suite]
depends_on: []
links:
  threads: ["https://ampcode.com/threads/T-49e99c39-52d3-4adf-9e20-4aec73785b24"]
goals:
  - {id: G1, text: "Keep the six benchmarks out of unrelated builds without losing functional coverage"}
  - {id: G2, text: "Give agents recorded performance evidence for relevant changes and production releases"}
non_goals:
  - {id: N1, text: "Optimizing other slow tests or scheduling benchmarks"}
  - {id: N2, text: "Changing the server's required workflows or adding automatic path selection"}
anti_goals:
  - {id: A1, text: "Passing a build by weakening a benchmark, hiding a failure or skipping slow functional tests"}
decisions:
  - id: D1
    question: Which tests move?
    answer: Only the six agreed benchmarks move out of regular CI, precommit and default local tests. Keep equivalent functional checks in CI, using smaller inputs where possible.
    by: user
    why: "Accepted recommendation: slow tests also protect upload limits, retries and other behavior."
    rejected: ["Exclude all slow tests"]
  - id: D2
    question: How does someone run benchmarks?
    answer: Run all six together with goodflows run performance, including support for --env orb.
    by: user
    why: "Accepted recommendation: one suite avoids maintaining a selection map."
    rejected: ["Select individual benchmarks by changed path"]
  - id: D3
    question: Which limits change?
    answer: Raise only the overall timeout for the 100,000-result test to 180 seconds. Keep every dataset, measurement method and performance threshold.
    by: user
    why: "Accepted recommendation: setup shares the outer deadline, while the read has its own five-second check."
    rejected: ["Relax the read limit"]
  - id: D4
    question: When do build agents check performance?
    answer: After CI on relevant changes, including indirect effects and cases where impact is uncertain. Stop shipment on unresolved failure unless the user explicitly excepts that build.
    by: user
    why: "Accepted recommendation: an agent can recognize a shared dependency that a path filter misses."
    rejected: ["Require performance on every head"]
  - id: D5
    question: Which releases need a pass?
    answer: Every production deployment except emergency rollback to a previously deployed image.
    by: user
    why: "Accepted recommendation: check the actual release without delaying emergency recovery."
    rejected: []
  - id: D6
    question: What counts as evidence?
    answer: Report timings separately. Require reporting for agent gates, allow offline local runs, and reuse only the latest clean, complete pass for the exact commit with no age limit.
    by: user
    why: "Accepted recommendation: a previous success cannot clear a later failure."
    rejected: ["Accept a partial rerun"]
  - id: D7
    question: How should agents handle timing failures?
    answer: Investigate first, allow one isolated full rerun on the same commit and report both attempts. Stop after a second failure.
    by: user
    why: "Accepted recommendation: distinguish a transient slowdown without retrying until green."
    rejected: ["Retry indefinitely"]
  - id: D8
    question: Is an acknowledged run record alone enough?
    answer: Require the six passing timing results too. Missing evidence does not count as a benchmark failure or a pass.
    by: agent
    why: The CLI can confirm a run record without proving that the test report contains all six results.
    rejected: ["Trust the workflow exit code alone"]
left_to_builder:
  - How to select tests and place repository guidance so build and deployment agents follow the same rules.
  - How to test each requirement so breaking any Must scenario fails an automated check. For guidance, check the verification agent's dry-run decisions against the expected actions. Matching words in the instructions alone is insufficient.
  - How to word errors so each names the input or state at fault and what to do next.
---

## Why

An unrelated member-removal build timed out while testing a run with 100,000 results. The whole test hit 60 seconds before it could evaluate the read time. A retry passed.

## Context

CI and precommit include slow tests. Some benchmarks also run in the default local suite. The review policy requires CI on every head.

## Approaches

We chose agent guidance over manual reminders or automatic file matching. That leaves the decision with the agent already checking the change.
