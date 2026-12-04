## MODIFIED Requirements

### Requirement: The detail page lists decisions on each set
Refs: D9, A3, D21
For each set in the verdict, the page SHALL list the approve and reject decisions recorded on its current digest, oldest first, with who made each (member email), its channel, its time and, for a rejection, its note. A set with none SHALL say so. A decision with channel `change` SHALL read as an approval with the change, naming the change id and version and the member who pushed that version, and MUST NOT read as an approval that member made. When such a decision has no change id or version, it SHALL still read as an approval with the change, naming the member who pushed the version.

#### Scenario: Rejection with a note
- **WHEN** member `ada@example.com` rejected intent version 3 in the dashboard with note `Check Retry-After`
- **THEN** the intent set lists `Rejected by ada@example.com` with channel `dashboard`, the time and the note

#### Scenario: Approval with the change
- **WHEN** the intent set's digest was approved through version 3 of change `add-x`, pushed by `ada@example.com`
- **THEN** the intent set lists an approval with change `add-x` v3, pushed by `ada@example.com`, with channel `change`
