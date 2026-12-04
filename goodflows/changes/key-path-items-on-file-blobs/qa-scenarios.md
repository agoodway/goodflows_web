---
format: qa-scenarios/2
source: intent
change: "key-path-items-on-file-blobs"
specs: uncommitted
review: null
scenarios:
  - id: 1
    name: "A renamed migration with the same blob keeps its item and answer"
    priority: must
    covers:
      - capability: "change-request-review"
        requirement: "Sensitive path items are keyed on file content"
        scenario: "Renamed migration keeps its item"
      - capability: "change-request-review"
        requirement: "Item IDs are rule plus subject digest"
        implied: true
  - id: 2
    name: "An edited file gets a new item with no earlier answer"
    priority: must
    covers:
      - capability: "change-request-review"
        requirement: "Sensitive path items are keyed on file content"
        scenario: "Edited file gets a new item"
  - id: 3
    name: "Heads without blobs keep path ids"
    priority: must
    covers:
      - capability: "change-request-review"
        requirement: "Item IDs are rule plus subject digest"
        scenario: "Same subject at a new head"
  - id: 4
    name: "blob is accepted on file entries and refused on deleted ones"
    priority: must
    covers:
      - capability: "change-requests"
        requirement: "Git facts file entries are validated"
        implied: true
  - id: 5
    name: "A re-report that only adds blobs is equal"
    priority: must
    covers:
      - capability: "change-requests"
        requirement: "Git facts are reported once per head and target branch"
        implied: true
      - capability: "change-requests"
        requirement: "Git facts documents are validated"
        implied: true
  - id: 6
    name: "The OpenAPI document describes blob"
    priority: should
    covers:
      - capability: "change-requests"
        requirement: "Git facts file entries are validated"
        implied: true
---

# QA: key-path-items-on-file-blobs

Run against a seeded GoodFlows Web instance with a project whose policy sends `app/priv/repo/migrations/**` to `needs_review`, an `sk_` key, and a change request. Report git facts by hand through the API, choosing `blob` values.

## Scenarios

### 1. A renamed migration with the same blob keeps its item and answer (Must)

1. Report `H1` whose `diff.files` adds `app/priv/repo/migrations/20261201_a.exs` with `blob` `X`, upload claims, and approve the `sensitive_path` item.
   - Expect: the verdict counts the item cleared.
2. Report `H2` on the same merge base whose `diff.files` adds `app/priv/repo/migrations/20261202_a.exs` with `blob` `X`, and whose only commit after `H1` renames the first path to the second, and upload claims for `H2` with the same content as at `H1`, any decision on the migration naming its new path.
   - Expect: the `sensitive_path` item at `H2` has the same `id` as at `H1`, and its subject names the new path.
   - Expect: its `earlier_answer` is the approval at `H1`, with `reapplicable` true and `content_changed` false.

### 2. An edited file gets a new item with no earlier answer (Must)

1. With the item approved at `H1` as in scenario 1, report `H2` with the same path and `blob` `Y`, and upload claims.
   - Expect: the `sensitive_path` item at `H2` has another `id` than at `H1` and `earlier_answer` null.

### 3. Heads without blobs keep path ids (Must)

1. Report `H1` and `H2` with the same migration path and no `blob`, with different `diff.patch_id`.
   - Expect: the `sensitive_path` item has the same `id` at both heads.

### 4. blob is accepted on file entries and refused on deleted ones (Must)

1. Report a document whose `diff.files` and `commits[].changed_files` entries carry a valid 40-hex `blob`.
   - Expect: the API responds `201`.
2. Report a document with `blob` `ABC` on a `diff.files` entry.
   - Expect: the API responds `422` with an error on that entry's `blob` and stores nothing.
3. Report a document whose `changed_files` entry has `status` `deleted` and a `blob`.
   - Expect: the API responds `422` with an error on that entry's `blob` and stores nothing.
4. Report a document with an unknown key `mode` on a `diff.files` entry.
   - Expect: the API responds `422` with `has an unknown field` on that entry.

### 5. A re-report that only adds blobs is equal (Must)

1. Report `H1` without `blob`, then the same document with `blob` on every non-deleted entry.
   - Expect: the second report responds `200` and reading `H1`'s git facts shows no `blob`.
2. Report `H2` with `blob` `X` on an entry, then the same document with `blob` `Y` on that entry.
   - Expect: the second report responds `409`.

### 6. The OpenAPI document describes blob (Should)

1. Read `GET /api/v1/openapi`.
   - Expect: the git facts file entry schema has an optional `blob` property.
