## MODIFIED Requirements

### Requirement: A pending push is checked again when it commits
Refs: D16
When a pending push commits, the `base_version` check (`version_conflict`), the lock (`change_locked`), the archive rules (`archive_not_allowed`, `change_archived`), the duplicate check, the move a push makes in `ready_for_agent`, and the version number SHALL be decided at that moment, so concurrent pushes, moves and commits of one change get consecutive version numbers with none lost. A commit refused with one of those `409`s SHALL end the pending push, storing nothing.
