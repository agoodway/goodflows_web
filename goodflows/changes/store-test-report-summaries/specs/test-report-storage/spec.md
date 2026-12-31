## ADDED Requirements

### Requirement: A report is stored together with its summary
Refs: D1, D4, D9, D12, G1
An upload that stores a test report SHALL store with it a summary of its tests that is enough for CI health to be read without the report. This SHALL hold for every report the API accepts. The report and its summary SHALL be stored together or not at all, and an upload whose summary cannot be stored SHALL answer as one whose report cannot be stored. Storing the summary SHALL have a time limit of its own, as long as the one for storing the report. An exact retry of a stored report SHALL answer as before and SHALL NOT add a summary the report lacks. Deleting a report SHALL delete its summary. The server SHALL NOT log the test names and file paths of a summary.

### Requirement: A summary adds little to an upload
Refs: D3, G2
Storing the summary SHALL add at most 150 ms to the upload of a report of 4,000 tests in an orb.

### Requirement: Reports without a summary can be summarized later
Refs: D5, D7, D8, D11
The release command `backfill_report_summaries` SHALL store a summary for every stored report that has none, and leave the others as they are. Uploads SHALL be accepted while it runs. Stopping it SHALL keep the summaries it has stored, and running it again, or twice at once, SHALL be safe. It SHALL exit `0` when every report it found has a summary. When it cannot summarize a report, it SHALL name that report by its id, go on with the others, and exit non-zero. A report deleted while it runs SHALL NOT count as a failure.
