## ADDED Requirements

### Requirement: A requested change blocks a needs_review verdict
Refs: D1, D6, D7, D10, G1
When the verdict rules give `needs_review` and at least one packet item other than `scenario_set_approval` has a current `request_change` or `reject` answer at the head, the stored verdict state SHALL be `blocked`. The verdict's `reasons` SHALL stay exactly as the rules give them. A verdict the rules give as `pending` or `blocked` SHALL keep that state, and the `mergeable` resolution for fully cleared items SHALL keep today's behavior.

### Requirement: The verdict's review object counts requested changes
Refs: D2, D5, D9, G2, A1
Every verdict the API returns SHALL carry `review.requested_changes`, the number of packet items other than `scenario_set_approval` whose current answer at the head is `request_change` or `reject`. It SHALL be `0` when there are none, when the stored `review` predates this change, and when the stored `review` is missing. A change request with no stored verdict SHALL keep returning a null verdict, and `GET` verdict SHALL keep its `404`. `items` and `cleared` SHALL keep their meaning and values.

### Requirement: The block follows the current answers at the head
Refs: D3, A2
A block from requested changes SHALL last while a packet item other than `scenario_set_approval` has a current `request_change` or `reject` answer at the head, and SHALL lift when none does: after a new head, an `approve` or `choose` answer replacing it, a new diff set version superseding it, or the item leaving the packet. Reporting an earlier head again SHALL bring back that head's block. Marking a task done MUST NOT change the verdict.

### Requirement: Active verdicts are recomputed once after deploy
Refs: D4, A2
After this change is deployed, every `draft` or `open` change request SHALL be recomputed once, so one that already holds a `request_change` or `reject` answer at its head reads `blocked` without waiting for another event. A second run with no input change in between MUST change no field that `verdict_changed` compares and MUST record no `verdict_changed` event.
