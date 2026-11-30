## ADDED Requirements

### Requirement: An unanswered review item reads as needing an answer
Refs: D3, G3, G4, A2
For every item kind, an item with no answer at the head SHALL show the state "Needs an answer", styled as a neutral state and not as a failure. Answered states of other kinds are unchanged; an answered `diff_only_set` or `unproven_claim` item SHALL read as being about the scenarios or the claim, not the change request.

### Requirement: The diff-only item says what the reviewer decides
Refs: D1, D2, D4, D13, G1, G4, A2
The `diff_only_set` group SHALL be titled "Confirm scenarios written with the change" and its item SHALL explain, with the count of scenarios in the diff set version the verdict holds, that no scenarios were approved before the change was built, that those scenarios were written with the change and, when the set is graded at the head, that they grade it, and that a person decides whether they are enough. Its answer dialog SHALL show the same explanation, not the reason message. Its answer buttons, dialog and accessible names SHALL say "Confirm these scenarios" for `approve` and "Ask for more scenarios" for `request_change`; the answers stored and sent MUST stay `approve` and `request_change`. Answering it MUST NOT change the diff set's Accepted or Not accepted status.

### Requirement: The diff-only item shows the set it is about
Refs: D5, D6, D12, G2
The `diff_only_set` item SHALL show the diff set version and short digest, its number of scenarios and of Must scenarios, and a link to that set's scenarios on the same page. When the set is graded at the head, it SHALL also show how many passed, failed and were not run (a scenario without a result counts as not run). When it is not graded, it SHALL say the set does not name the head, show no result counts, and MUST NOT say the scenarios grade the change.

### Requirement: The unproven-claim item says what the reviewer decides
Refs: D1, D2, D7, D13, G1, G4, A2
The `unproven_claim` group SHALL be titled "Check a claim yourself" and its item SHALL explain, with the number of claims and the right singular or plural, that those claims about why the change is safe have less proof than the policy asks for, what that proof is in plain words, and that a person decides whether the claims hold, one answer covering all of them. It MUST NOT say or imply that a claim is false. Its answer dialog SHALL show the same explanation, not the reason message. Its answer buttons, dialog and accessible names SHALL say "Confirm the claim", in a plural form when the item holds more than one claim, for `approve` and "Ask for stronger proof" for `request_change`; any action that re-applies an earlier answer to the item SHALL use the same verb; the answers stored and sent MUST stay `approve` and `request_change`.

### Requirement: Each unproven claim shows the proof it has and the proof wanted
Refs: D8, G2
For each claim, the `unproven_claim` item SHALL show the fact; the claim's proof level and the policy's minimum level, each with its plain meaning; the claim's location, marked as what the claim points at; and its evidence references when it has any. The item SHALL show once the meaning of all four levels in order: stated, pointed, walked, ran.

### Requirement: The unproven-claim item offers the files changed at the head
Refs: D9, G2
The `unproven_claim` item SHALL offer the list of every changed file in the head's Git facts, with the old path beside the path of a renamed or copied file, from the head the packet shows, closed until the reviewer opens it; until then the page MUST NOT carry the list's paths. Once opened it SHALL stay open when the page refreshes, until the reviewer closes it or leaves the page. The `unproven_claim` item data MUST NOT change.

## MODIFIED Requirements

### Requirement: The detail page shows the review packet
Refs: D3, D4, D7, D11
For a change request in state `draft` or `open`, the detail page SHALL show the review packet at the current head, grouped by kind as "Review items are grouped by kind and show their subject" requires: each item's kind as a readable name, its message (for `diff_only_set` and `unproven_claim`, the explanation their own requirements give instead), its subject, and its current answer at the head with who gave it, when, and the option and note. An item with no answer at the head MUST say so, as "An unanswered review item reads as needing an answer" requires. The page MUST NOT show answers given at other heads. A merged or closed change request SHALL show no review items.

#### Scenario: Answered and unanswered items
- **WHEN** change request 46 has a `one_way_door` item approved by member T at the current head and a `sensitive_path` item with no answer at the head
- **THEN** the page shows `1 of 2 cleared`, the one-way door item as approved by T with the time, and the sensitive path item as having no answer at this head

#### Scenario: Answer at an earlier head
- **WHEN** an item was approved at head `a1b2c3d…` and head `d4e5f6a…` is now current
- **THEN** the item shows no answer at this head

### Requirement: Members answer review items in the dashboard
Refs: D2, D11, N2
On the detail page of a change request in state `draft` or `open`, each review item SHALL offer the answers its kind allows: Approve, Reject, Request change, and Choose with one of the question's options. Each answer SHALL open a dialog whose confirm button carries the answer's name. `diff_only_set` and `unproven_claim` items name their `approve` and `request_change` answers as their own requirements say; every other kind uses the names above. The note field is required for `reject` and `request_change` answers and optional otherwise, at most 10,000 UTF-8 bytes.

#### Scenario: Request change needs a note
- **WHEN** member M confirms Request change with an empty note
- **THEN** the dialog shows an error under the note field and nothing is stored

#### Scenario: Choose an option
- **WHEN** a question item has options `keep` and `drop` and M chooses `drop`
- **THEN** the stored answer is `choose` with option `drop`

### Requirement: Approve is one click with a note in its menu
Refs: D2, D15
On a `draft` or `open` change request, an item whose answers include `approve` and that has no current `approve` at the head SHALL offer Approve as a split button to a member who may answer it. Its main part MUST store `approve` with no note at the head the page showed without asking for confirmation, with the effects and refusals of a dashboard answer. Its menu SHALL offer Approve with note, which asks for an optional note and stores `approve` with it at the head the page showed. On `diff_only_set` and `unproven_claim` items the main part SHALL be named as their approve answer ("Confirm these scenarios", "Confirm the claim" or its plural) and the menu entry as that answer with a note.

### Requirement: An approved item offers Unapprove
Refs: D2, D15
On a `draft` or `open` change request, an item with a current `approve` at the head, of a kind other than `scenario_set_approval` and `diff_set_weakened`, SHALL offer Unapprove in place of Approve to a member who may answer it. On `diff_only_set` and `unproven_claim` items it SHALL be named "Withdraw confirmation". Unapprove MUST withdraw the approval at the head the page showed without asking for confirmation. When the withdrawal is refused the page SHALL say why and show the item as it is at the current head. The item's other answers SHALL stay offered.
