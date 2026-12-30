---
format: goodflows-change/2
id: add-change-types
size: project
door: one_way
capabilities: [stored-changes, stored-changes-dashboard, change-requests, review-policy, change-request-review]
depends_on: []
goals:
  - {id: G1, text: "Bug fixes and simpler changes go through goodflows with less ceremony than a feature"}
  - {id: G2, text: "A change says what kind of work it is, and that decides what it must contain and prove"}
non_goals:
  - {id: N1, text: "Review policy settings that differ by type; a later change adds them"}
  - {id: N2, text: "The other Conventional Commits types, a breaking marker, and filtering the board by type"}
  - {id: N3, text: "The goodflows CLI and the gf-* skills, which a change in agoodway/goodflows covers"}
anti_goals:
  - {id: A1, text: "A change approved as one type and archived as another to skip its proof"}
links:
  threads: ["https://ampcode.com/threads/T-8e29ac23-1dcd-4cd5-9c70-171d73179f78"]
decisions:
  - id: D1
    question: Which types can a change have?
    answer: feature, fix and chore.
    by: user
    why: "tbrewer looked at the Conventional Commits types and chose \"lets just do original three\"."
    rejected: [the Conventional Commits list]
  - id: D2
    question: Where does the type live, and what does a missing or unknown one mean?
    answer: In an optional type key of change.md, still goodflows-change/2. A missing key means feature. Any other value is a validation error, and the server stores and checks the change as a feature.
    by: agent
    why: Existing changes stay valid with no rewrite, the approved files show the type, and a typo gets the strictest rules.
    rejected: [a new format version, a server field outside the files, refusing the push]
  - id: D3
    question: What must a fix contain?
    answer: qa-scenarios.md with at least one Must scenario. A spec delta is optional, and without one its goals and decisions need no citation.
    by: agent
    why: The Must scenario proves the bug is gone. Most bugs break behavior a spec already describes, so there is nothing to add to it.
    rejected: [require a delta, make scenarios optional]
  - id: D4
    question: What must a chore contain?
    answer: Only change.md. It has no spec delta, no qa-scenarios.md and door two_way, and it can be approved and archived without scenarios.
    by: agent
    why: A chore changes no behavior, so a delta, a scenario or a one-way door means the work has another type.
    rejected: [allow optional scenarios, leave chores out of goodflows]
  - id: D5
    question: Can the type change after approval?
    answer: Not without a new approval. An archive push must have the approved version's type.
    by: agent
    why: Otherwise a build could archive an approved feature as a chore (A1). Ordinary pushes already clear an approval or are refused, so they need no rule.
    rejected: [also check for open change requests on every push]
  - id: D6
    question: What does the verdict do for a chore?
    answer: It skips only the approved intent set rule, and it reads the type from the change's approved version. Whether a chore needs CI stays with the project's policy.
    by: agent
    why: A chore has no scenarios to approve. Reading the approved version keeps a change request from choosing its own rules.
    rejected: [read the type from the change request's claims, skip more rules]
  - id: D7
    question: How does a change without content have a type?
    answer: Creating a change takes an optional type. After the first push, change.md decides.
    by: agent
    why: The board can show the type in Backlog, and the files stay the one source once they exist.
    rejected: [show no type until the first push]
  - id: D8
    question: What does the dashboard do with types?
    answer: It shows the type wherever a member picks or approves a change, asks for it in New change, starts the draft with what that type needs, and lets a member add qa-scenarios.md to a draft without one.
    by: agent
    why: The person approving is the check on whether chore is the right type. The editor can remove qa-scenarios.md but not add it today, so changing a chore to a fix would be stuck.
    rejected: [show the type only on the detail page]
  - id: D9
    question: What does a move confirmed in a dialog do when the change was deleted and created again under its id since the dialog opened?
    answer: The server refuses it and changes nothing, even when the version number is the same. On the board and the list the dialog says the change was replaced. The detail page treats the change as deleted, as it already does.
    by: agent
    why: "Found while building: version numbers start again at 1, so a member could approve a replacement they never read, of another type than the dialog showed."
    rejected: [compare only the version number]
  - id: D10
    question: Should this change also correct the review packet's spec and API description, which say a missing or unapproved intent set always shows in the packet?
    answer: Yes. The text says a chore's packet shows neither. The packet's code stays as it is.
    by: user
    why: "tbrewer answered \"1 yes, send me version 5 to approve\" to the question the build held. A chore gives no scenario_set_approval reason (D6), so the old text was false for it."
    rejected: [correct the text in a later change]
left_to_builder:
  - How the type looks on a card, a row, the detail page and the dialog, as long as it is readable as text and not told apart by color alone.
  - The prose headings in the draft for a fix or a chore, as long as a fix prompts for the symptom, the cause and the expected behavior.
  - The shared validity cases for D2 to D4, as long as each holds a change's files and whether it is valid, and the CLI's repository can keep a byte-identical copy.
  - The wording of new errors, with the bar that each names the file, the type and the rule at fault and what to do next.
  - How each requirement is tested, with the bar that breaking the behavior of any Must scenario fails an automated test.
---

## Why

Changes were first designed as feature specs. A bug fix or a small chore has to carry the same spec deltas, citations and scenarios, so people skip the change process for that work.

## Context

Nothing in `goodflows-change/2` says what kind of work a change is, and the validator refuses `type` as an unknown field. The approving move and the archive push both require `qa-scenarios.md`. With `scenarios.require_approved_intent` on, a change request that links a change stays pending until its intent set is approved.

goodflows 0.18.0 and older refuse a `change.md` that has `type` in their offline checks. This server ships before the CLI release that writes the key.

## Approaches

- Typed changes, picked. One format and one board, with rules that shrink for smaller work.
- Leave small work as plain change requests. This needs no code, but the work has no place on the board and nobody approves it before it is built.
- Make deltas and scenarios optional for every change. This is simpler, but a feature could then skip its spec and nothing would say so.
