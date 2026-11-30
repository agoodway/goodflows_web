## ADDED Requirements

### Requirement: The policy accepts coverage.ignore_paths
Refs: D1, D4, G1
A `review-policy/1` document SHALL accept the optional key `coverage.ignore_paths`: a list of at most 100 globs under the same glob rules as `evidence.ignore_paths`. When it is omitted the effective value SHALL be `[]`, and version 0 SHALL have `[]`. A value that is not such a list MUST be refused with `422` on that key. `active_settings` SHALL list `coverage.ignore_paths`.

### Requirement: coverage.ignore_paths leaves files out of the feature mapping
Refs: D3, D5, G1
When the server maps a head's changed files to features, a file SHALL be left out of the mapping when its `path` and, for a rename or copy, its `old_path` each match a glob in `evidence.ignore_paths` or `coverage.ignore_paths`. A file left out of the mapping MUST NOT add an `unmapped_area` reason, MUST NOT map to a feature, MUST NOT appear in the verdict's coverage `unmapped_areas`, and MUST NOT be listed among the changed paths of an `undriven_feature` review item.

### Requirement: coverage.ignore_paths does not change evidence
Refs: D2, A1
`coverage.ignore_paths` MUST NOT change which runs count at a head, whether a diff set revision names the head, which `paths` entries match, or the changed file and line counts that `size` reads.
