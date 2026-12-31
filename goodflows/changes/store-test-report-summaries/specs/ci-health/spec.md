## ADDED Requirements

### Requirement: A missing summary does not change CI health
Refs: D6, D10, A1, N2
A CI health read SHALL return the same `data` for the same runs, reports, parameters and time whether all, some or none of the reports have a summary. A read that needs a report it cannot read SHALL fail and SHALL NOT answer without that report.

## MODIFIED Requirements

### Requirement: A CI health read is bounded in time
Refs: D2, G1
With 100 counted runs in each window, each with one test report of the same 4,000 tests, a read SHALL finish within 3 seconds in an orb when every report has a summary, and within 10 seconds however many have none. A read that is not done after 15 seconds, or that the database cannot answer, SHALL stop and answer `503` with `Retry-After`, and over MCP a tool error that says to try again. The 15 seconds SHALL cover reading CI health, not the key, token and project lookups before it. When the database cannot answer the MCP endpoint's token check, the request SHALL fail as it does for every tool. A run in a window, and its reports, SHALL count in the first read after they are stored.
