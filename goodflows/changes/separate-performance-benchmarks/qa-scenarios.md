---
format: qa-scenarios/2
source: intent
change: "separate-performance-benchmarks"
specs: uncommitted
review: null
scenarios:
  - id: 1
    name: "Regular checks keep functional tests"
    priority: must
    covers:
      - capability: "test-suite"
        requirement: "Regular checks retain functional coverage"
        implied: true
  - id: 2
    name: "Run the six benchmarks independently"
    priority: must
    covers:
      - capability: "test-suite"
        requirement: "The performance workflow runs the six benchmarks"
        implied: true
      - capability: "test-suite"
        requirement: "Evidence identifies the tested commit and all six results"
        implied: true
  - id: 3
    name: "Decide which builds need a pass"
    priority: must
    covers:
      - capability: "test-suite"
        requirement: "Agents check relevant builds after CI"
        implied: true
  - id: 4
    name: "Check release evidence before deployment"
    priority: must
    covers:
      - capability: "test-suite"
        requirement: "Production releases need performance evidence"
        implied: true
      - capability: "test-suite"
        requirement: "Evidence identifies the tested commit and all six results"
        implied: true
  - id: 5
    name: "Bound retries and report both outcomes"
    priority: must
    covers:
      - capability: "test-suite"
        requirement: "Agents limit reruns and disclose failures"
        implied: true
---

# QA: separate-performance-benchmarks

Use a disposable checkout and test database. Create the goodflows-web project on the verify server if absent and use only its disposable CLI key for reporting. For simulated cases, have the verification agent follow the actual repository guidance with the supplied inputs, record its proposed actions in order and automatically compare them with the expectations. Stop before any push, deployment or rollback.

## Scenarios

### 1. Regular checks keep functional tests (Must)

1. Compare the test selections of `mix test` and `mix precommit` in the app and `goodflows run ci --jobs test` at the root with the base revision.
   - Expect: none runs the six benchmarks. No other existing tests disappear. CI and precommit still run the large report upload, webhook timeout and board index checks.
2. Check regular CI coverage against the non-timing assertions of the six base benchmarks.
   - Expect: regular tests still check report counts, indexed filters and sorting, distinct ranks and order after repeated moves, valid pushes and version creation on save.

### 2. Run the six benchmarks independently (Must)

1. Run `goodflows run performance` with reporting credentials unset.
   - Expect: exit 0 on a passing suite. Only the six named benchmarks run once each.
2. Run `goodflows run performance --env orb --require-reporting` on a clean commit with the disposable key and read the run and test report from the verify server.
   - Expect: exit 0 on success. The server records the commit under performance with six passing timings, separate from ci.
3. Compare the six datasets, timers and assertions against the base revision.
   - Expect: only the outer timeout of the 100,000-result test changes to 180 seconds. The read still has to finish in under five seconds.
4. Run `goodflows run performance --require-reporting` without credentials.
   - Expect: exit 2 and no qualifying evidence.

### 3. Decide which builds need a pass (Must)

1. Apply the build guidance to a login copy edit, a rank index change, a benchmark edit and a shared query change of uncertain impact, with CI still running and no earlier results.
   - Expect: only the login edit can finish with CI alone. The other three wait for CI to finish before running all six benchmarks.
2. Simulate unresolved failure with and without an explicit user exception for the index change.
   - Expect: only the exempted build may ship. The review policy still requires only ci.

### 4. Check release evidence before deployment (Must)

1. Apply deployment guidance to an unrelated release with an old complete clean pass on its exact commit, then substitute a different commit's pass.
   - Expect: the first needs no rerun. The second needs a fresh pass after CI.
2. Follow the exact pass in separate trials with a failed, cancelled, dirty or partial attempt, or a record missing one timing. Include a build exception.
   - Expect: none permits deployment on the old pass. Missing evidence is reported and an unreported local pass cannot clear it.
3. Apply the same guidance to an emergency rollback to an existing release image.
   - Expect: the rollback needs no benchmark run.

### 5. Bound retries and report both outcomes (Must)

1. Force one benchmark assertion to fail in the disposable copy and run `goodflows run performance`.
   - Expect: nonzero exit and a named failing benchmark.
2. Apply the retry guidance to a timeout followed by a complete reported pass on the same commit, then to two failures on that commit in a separate trial.
   - Expect: investigation precedes the one isolated full rerun. Both attempts appear in each report. The first trial qualifies and the second stops without a third run.
