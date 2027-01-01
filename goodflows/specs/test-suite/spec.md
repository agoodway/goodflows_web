# test-suite Specification

## Requirements

### Requirement: The test database pool waits up to 5 seconds for a connection
In the test environment, the repo's sandbox pool SHALL set `queue_target` to 5000 ms and `queue_interval` to 10000 ms.

### Requirement: Regular checks retain functional coverage
`mix test`, `mix precommit` and `goodflows run ci` SHALL exclude the six benchmarks and otherwise preserve their previous selections, including slow functional tests where already included. CI SHALL retain equivalent checks for unique functional assertions in those benchmarks, including index use, filtering, ordering, distinct ranks, counts, successful validation and saved versions.

### Requirement: The performance workflow runs the six benchmarks
`goodflows run performance` with or without `--env orb` SHALL run only the following six benchmarks, once each, and fail on a failed benchmark. It SHALL preserve their existing datasets, timing methods and thresholds:

- Read a run of 100,000 results sorted slowest first in under 5 seconds. The whole test SHALL have a 180-second timeout including setup.
- Repeated placements in a project of 10,000 changes, under 100 ms median in both placement patterns.
- Filter and sort 10,000 changes in under 100 ms median.
- Preview and validate edits in under 1 second each and save in under 2 seconds, using medians.
- Push the typical change in under 200 ms median.
- Validate a maximum-size change against a maximum-size snapshot in under 2 seconds.

### Requirement: Agents check relevant builds after CI
Build guidance SHALL require a performance pass before shipping changes affecting a measured feature, its queries, indexes, shared dependencies or the benchmarks themselves. Uncertain impact SHALL count as relevant. Unrelated builds SHALL need only the existing checks. Agents SHALL run the full suite after CI finishes, without concurrent CI jobs, and stop shipment without a pass unless the user explicitly exempts that build. The server's required workflows SHALL remain unchanged.

### Requirement: Production releases need performance evidence
Deployment guidance SHALL require a performance pass for the production commit before deployment, even for an unrelated change or an exempted build. New runs SHALL follow CI without overlapping it. Emergency rollback to a previously deployed image SHALL be exempt from the benchmark check.

### Requirement: Evidence identifies the tested commit and all six results
The workflow SHALL report test timings under `performance` separately from `ci` when configured and allow local runs without credentials. For build and release decisions agents SHALL require reporting with `--require-reporting` and accept only the latest performance attempt for the exact commit in this project, with a clean checkout, a successful full run, server acknowledgement and all six passing test results. Age alone SHALL NOT expire it. A later failure, cancellation, partial or dirty attempt for that commit SHALL prevent reuse of an earlier pass. Agents SHALL stop and identify missing evidence when they cannot verify a required result. A local unreported pass SHALL NOT qualify.

### Requirement: Agents limit reruns and disclose failures
After a benchmark failure or timeout, agents SHALL investigate before making at most one isolated full rerun for that failure on the unchanged commit. Agents SHALL report the failed benchmark and both outcomes if retried, even on recovery. A qualifying rerun SHALL count as a pass. After another failure agents SHALL stop for a user decision without starting a fresh retry cycle on that commit. A build exception SHALL NOT authorize deployment.
