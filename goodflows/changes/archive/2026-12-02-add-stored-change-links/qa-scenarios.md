---
format: qa-scenarios/2
source: intent
change: "add-stored-change-links"
specs: uncommitted
review: null
scenarios:
  - id: 1
    name: "A pushed change's links are stored and returned"
    priority: must
    covers:
      - capability: "stored-changes"
        requirement: "Links are read when well formed"
        implied: true
      - capability: "stored-changes"
        requirement: "Change and version reads return links"
        implied: true
  - id: 2
    name: "One bad entry stores null links without refusing the push"
    priority: must
    covers:
      - capability: "stored-changes"
        requirement: "Links are read when well formed"
        scenario: "One bad ticket"
  - id: 3
    name: "Lists leave links out"
    priority: must
    covers:
      - capability: "stored-changes"
        requirement: "Change and version reads return links"
        implied: true
  - id: 4
    name: "A version from before the change has no links"
    priority: must
    covers:
      - capability: "stored-changes"
        requirement: "Versions stored before links were read have none"
        implied: true
  - id: 5
    name: "The change page links to the thread and shows the ticket"
    priority: must
    covers:
      - capability: "stored-changes-dashboard"
        requirement: "The detail page shows a version's links"
        implied: true
  - id: 6
    name: "Each version shows its own links"
    priority: should
    covers:
      - capability: "stored-changes-dashboard"
        requirement: "The detail page shows a version's links"
        implied: true
---

# QA: add-stored-change-links

Run against a local server with a seeded project, an owner `sk_` key and a signed-in member. Push changes with the API directly, since the goodflows CLI refuses `links` until agoodway/goodflows allows it.

## Scenarios

### 1. A pushed change's links are stored and returned (Must)

1. Push change `try-links` whose `change.md` front matter has `links: {tickets: [GOO-291], threads: ["https://ampcode.com/threads/T-1"]}`.
   - Expect: `201`, version 1, and no `links` key in the push response.
2. Read the change, then read version 1.
   - Expect: both responses have `links` equal to `{"tickets": ["GOO-291"], "threads": ["https://ampcode.com/threads/T-1"]}`.
3. Push version 2 of `try-links` with no `links` key, and read the change.
   - Expect: `links` is null on the change; version 1 still returns its links.

### 2. One bad entry stores null links without refusing the push (Must)

1. Push change `bad-links` whose `links` has tickets `GOO-1` and `GOO,2` and the thread from scenario 1.
   - Expect: `201`, and the push response has no `links` key and the same keys as scenario 1's, with nothing saying `links` was dropped.
2. Read the change.
   - Expect: `links` is null, not a subset.
3. Push change `bad-url` whose only thread is `http://ampcode.com/threads/T-1`, then one whose `links` is `{}`, then one whose `links` has a `pages` key.
   - Expect: each push is `201` and each change's `links` is null.

### 3. Lists leave links out (Must)

1. List the project's changes, then list the versions of `try-links`.
   - Expect: no row in either list has a `links` key.

### 4. A version from before the change has no links (Must)

1. Before deploying the change, push change `old-links` whose `change.md` has the `links` from scenario 1; then deploy and read it.
   - Expect: `links` is null, though the stored `change.md` text still holds the `links` key.

### 5. The change page links to the thread and shows the ticket (Must)

1. Open the page of `try-links` at version 1.
   - Expect: a Tickets row shows `GOO-291` as a tag, and a Threads row shows the thread URL as a link whose target is that URL.
2. Open the page of `bad-links`.
   - Expect: no Tickets row and no Threads row, and no element links to a URL from its `change.md` outside the rendered files.

### 6. Each version shows its own links (Should)

1. Open the latest page of `try-links`, then its History entry for version 1.
   - Expect: the latest page has no Tickets or Threads row; version 1's page shows both.
