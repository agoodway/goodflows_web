---
format: goodflows-change/1
id: add-stored-change-links
status: archived
size: small
door: one_way
capabilities: [stored-changes, stored-changes-dashboard]
depends_on: []
goals:
  - {id: G1, text: "From a stored change's page, a member gets to the change's planning thread and ticket in one click"}
  - {id: G2, text: "An agent reads a change's links from the API without parsing change.md"}
non_goals:
  - {id: N1, text: "Showing a change's links on its change request page"}
  - {id: N2, text: "Filtering the Changes list by ticket or thread"}
  - {id: N3, text: "Accepting links in the goodflows-change/1 format in the goodflows CLI; that lives in agoodway/goodflows"}
anti_goals:
  - {id: A1, text: "The change page making a link clickable that did not pass the thread URL rules of run links"}
decisions:
  - id: D1
    question: When is a change.md links value well formed, and what is stored when it is not?
    answer: "When it passes exactly the rules a workflow run's links pass: an object with only tickets and threads, at least one of them, each 1 to 32 entries; tickets 1 to 64 bytes of printable ASCII other than ',' and unique ignoring ASCII case; threads normalized https URLs, unique. Any other value in a front matter that parses, including one bad entry among good ones, stores null for the whole links, and the push is not refused"
    by: user
    why: "Accepted recommendation: a filtered subset would hide the bad entry, null for a malformed field is how size and door already work, and only format, id and status may refuse a push, which keeps the server tolerant of CLI versions it does not know"
    rejected: ["drop only the bad entries", "refuse the push"]
  - id: D2
    question: What is the API field called and what shape does it have?
    answer: "links, shaped {tickets, threads} exactly as on workflow runs and change requests, or null; a key not given in change.md is absent, not null"
    by: user
    why: "Accepted recommendation: one links shape across runs, change requests and changes"
    rejected: []
  - id: D3
    question: Which responses carry links?
    answer: "The change read (latest version) and the version read only; the change list and the versions list do not"
    by: user
    why: "Accepted recommendation: the use is the detail page, and workflow run summaries leave links out the same way"
    rejected: ["also on change list rows", "also on versions list rows"]
  - id: D4
    question: What do versions stored before this change ship get?
    answer: "links null, with no migration that re-reads their stored change.md"
    by: user
    why: "Accepted recommendation: the goodflows CLI refuses a links key today, so no version should have one, and a one-way data migration for an empty set is not worth it"
    rejected: ["backfill from the stored change.md"]
  - id: D5
    question: How does the change page show a version with no links?
    answer: "It leaves the Tickets and Threads rows out, unlike the other version fields, which show as not given"
    by: user
    why: "Accepted recommendation: most changes will have no links, and two empty rows on every page are noise"
    rejected: ["show Tickets and Threads as not given"]
  - id: D6
    question: Does a push whose links is malformed say so?
    answer: "No. The push response is the same as for a well-formed or absent links"
    by: user
    why: "Accepted recommendation: size and door work the same way, and the CLI's change validate is where an author finds out; the cost is a silent null for a client that bypasses the CLI"
    rejected: ["a warning in the push response"]
  - id: D8
    question: Do push responses carry links?
    answer: "No. A push response, including a duplicate push and a committed pending push, has no links key"
    by: agent
    why: "Today the push responses share their version fields with the change and version reads; carrying links there would show a malformed links as null in the push response, contradicting D6, and D3 limits links to the two reads"
    rejected: ["push responses carry links like the reads"]
  - id: D7
    question: Whose links does the change page show?
    answer: "The links of the version the page opens, like its other version fields"
    by: agent
    why: "The Version panel already shows the opened version's own fields; mixing in the latest version's links would contradict it"
    rejected: ["always the latest version's links"]
left_to_builder:
  - How links is stored on a version (column type, migration), as long as a version's links reads back exactly as it was in change.md
  - Layout of the Tickets and Threads rows, within *The detail page shows a version's links*, matching the workflow run page
  - How the OpenAPI document describes the new field, under the existing requirement that every stored-change route is described
  - How each requirement is tested, with the bar that breaking the behavior of any Must scenario fails an automated test
---

## Why

A stored change is planned in an agent thread and usually tracks a ticket, but its page has no way back to either.

## Context

A push stores `change.md`'s `size`, `door`, `capabilities` and `depends_on` with each version when each is well formed, and null otherwise, without refusing the push (`GoodFlows.StoredChanges.Push`). A `links` key in the front matter is stored today only as part of `change.md`'s text, and the page shows it inside the front matter code block, not as links.

Workflow runs validate `links` with `GoodFlows.WorkflowRuns.Validator.links_spec/0` and `links_errors/1`, and change requests reuse both. The workflow run page shows a run's links as a Tickets row of tags and a Threads row of links.

A `pk_` key cannot read a change or one version (`403`), and sees only public fields in the versions list, so the run rule that hides `links.threads` from public keys has nothing to apply to here.

This change does not wait for agoodway/goodflows to allow `links`, because the server never refuses a push for front matter it does not read.

## Approaches

1. **Read `links` at push and store it with each version** (picked). Follows the existing rule for front-matter fields, keeps "well formed or null" in one place, and gives the API the field. Costs a migration and a new response field, so it is a one-way door.
2. **Parse `links` from `change.md` when the page renders.** No migration and no API change, but every view re-parses, the rule lives in the view, and an agent must parse `change.md` itself.
