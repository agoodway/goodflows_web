## MODIFIED Requirements

### Requirement: The detail page shows the review packet
Refs: D5, G2, A2
For a change request in state `draft` or `open`, the detail page SHALL show the review packet at the current head, grouped by kind as "Review items are grouped by kind and show their subject" requires: each item's kind as a readable name, its message (for `diff_only_set` and `unproven_claim`, the explanation their own requirements give instead), its subject, and its current answer at the head with who gave it, when, and the option and note. A carried answer SHALL also say that it was carried and from which short head. An item with no answer at the head MUST say so, as "An unanswered review item reads as needing an answer" requires. The page MUST NOT show answers given at other heads as the item's answer. A merged or closed change request SHALL show no review items.

#### Scenario: Answered and unanswered items
- **WHEN** change request 46 has a `one_way_door` item approved by member T at the current head and a `sensitive_path` item with no answer at the head
- **THEN** the page shows `1 of 2 cleared`, the one-way door item as approved by T with the time, and the sensitive path item as having no answer at this head

#### Scenario: Answer at an earlier head
- **WHEN** an item was approved at head `a1b2c3d…`, head `d4e5f6a…` is now current, and its diff differs
- **THEN** the item shows no answer at this head

#### Scenario: Carried answer
- **WHEN** T's approval at `a1b2c3d…` carried to `d4e5f6a…`
- **THEN** the item shows it as approved by T and carried from `a1b2c3d`
