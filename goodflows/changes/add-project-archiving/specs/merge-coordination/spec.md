## ADDED Requirements

### Requirement: An archived project's merge queue stands still
Refs: D23, D9, G2, A1
While a project is archived, nothing SHALL promote or remove an entry of its merge queues: not the sweep, not the advance that follows a lease's expiry, and not a verdict recompute. Every entry SHALL keep its position and state. A lease held when the project was archived SHALL still expire on its timer and record its `lease_expired` event. When the project is unarchived, an entry that was `ready` SHALL get a new claim window starting at the unarchive, and the queues SHALL advance again as they do for any project.
