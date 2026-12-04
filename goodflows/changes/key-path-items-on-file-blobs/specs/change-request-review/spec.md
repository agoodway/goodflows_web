## MODIFIED Requirements

### Requirement: Item IDs are rule plus subject digest
Refs: D2, D4, D6, G1
An item's `id` SHALL be `<rule>:<digest>`, where `<digest>` is the lowercase hex SHA-256 of the canonical JSON of the item's subject. A split `question` item's subject is `[<question id>]` and a split `open_item`'s is `[<index>, <risk>]`, with `<index>` its zero-based position in `left_open` as a decimal string; other items use their reason's subject, except `sensitive_path` items, whose digest input "Sensitive path items are keyed on file content" defines. The same rule and subject MUST give the same `id` at every head, except for `sensitive_path` items. An `id` identifies an item only together with the head it was read at.

#### Scenario: Stable ID across reads
- **WHEN** a client reads the packet twice at the same head
- **THEN** every item has the same `id` in both reads

#### Scenario: Same subject at a new head
- **WHEN** a `path_match` reason with the same glob and matched paths fires at head `a1b2c3d…` and at a later head `d4e5f6a…` whose `diff.patch_id` differs, and neither head reports `blob`
- **THEN** both packets have an item with the same `id`, and an answer given at `a1b2c3d…` does not appear on the item at `d4e5f6a…`

## ADDED Requirements

### Requirement: Sensitive path items are keyed on file content
Refs: D2, D3, D4, G1, A1, D7, D8
Each `diff.files` entry of the head whose `path` or `old_path` matches a `sensitive_path` item's glob SHALL give keys: its `blob` when it has one, whichever of its paths matched, and otherwise its matched paths. The item's `id` SHALL be the digest of `[<glob> | <distinct keys, sorted>]`, where a path key is the path string, so an item with no blob has the same `id` as before this change, and a blob key MUST be encoded so that no path can equal it. The item's content, as carried answers and `content_changed` compare it, SHALL be unchanged for an entry without a `blob`; an entry with a `blob` SHALL contribute its blob, `additions` and `deletions` instead of its paths, and the claims `decisions` on its matched paths SHALL name that blob instead of the path. A path that is one entry's `path` and another entry's `old_path` takes the key of the entry whose `path` it is. In an item with at least one `blob`, entries SHALL be ordered by key (blob keys before paths), then `additions` and `deletions`; an item with no `blob` keeps its entries in `diff.files` order, as before this change. `status` SHALL NOT be part of the content, so a rename that keeps a file's blob keeps the item's content. The verdict reason's `subject`, and the item's `subject` and `data` in the packet, SHALL still name the paths. Answers stored under an item id from before this change MUST NOT be rewritten.

#### Scenario: Renamed migration keeps its item
- **WHEN** an item for glob `app/priv/repo/migrations/**` matched `app/priv/repo/migrations/20261201_a.exs` with `blob` `X` at `H1`, and at `H2` the file is `app/priv/repo/migrations/20261202_a.exs` with `blob` `X`
- **THEN** the items at `H1` and `H2` have the same `id`, and the packet at `H2` shows the new path

#### Scenario: Edited file gets a new item
- **WHEN** the matched file's `blob` is `X` at `H1` and `Y` at `H2`
- **THEN** the item at `H2` has another `id` and no `earlier_answer`
