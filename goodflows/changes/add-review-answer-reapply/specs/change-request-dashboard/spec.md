## ADDED Requirements

### Requirement: The detail page shows earlier answers
Refs: D1, D3, G1
When an item has an `earlier_answer`, the page SHALL show it apart from the current answer, with who gave it, the short head, the answer, the option and the note; whether the item's paths are unchanged or changed since, with the commit count, or the commit count alone when `item_paths_changed` is null, or that it cannot tell what changed when `changed_since` is null; and that the item itself changed when `content_changed` is true. A re-applied current answer SHALL show whose answer it re-applied and from which short head.

### Requirement: Members re-apply earlier answers in the dashboard
Refs: D2, D4, G2, A2
On the detail page of a change request in state `draft` or `open`, each item whose `earlier_answer.reapplicable` is true SHALL offer a re-apply action. The review panel SHALL offer a bulk re-apply when at least one item is re-applicable with `item_paths_changed` false and `content_changed` false, and it MUST NOT include any other item.

### Requirement: Dashboard re-apply has the API's effects
Refs: D5, A1
Each re-apply action SHALL open a confirm dialog listing the items it covers with their earlier answers; the list MUST NOT change while the dialog is open. Confirming SHALL store the answers as the reapply route does, for the head the page showed. It MUST store nothing and say why when the change request is no longer `draft` or `open`, the head moved, or a listed item is no longer re-applicable at the head.

## MODIFIED Requirements

### Requirement: Unmapped and undriven items can be approved in bulk
Refs: D4
A member who may answer the items SHALL be able to approve, in one action, every unanswered `unmapped_area` item, or every unanswered `undriven_feature` item, at the head the page showed. Before storing anything the page MUST list the items the action will approve and take an optional note of at most 10,000 UTF-8 bytes; the list MUST NOT change while it is open. The action SHALL store one `approve` answer per listed item, through the dashboard channel, in one transaction, with the effects of answering each item through the API. It MUST store nothing and say why when the change request is no longer `draft` or `open`, its head is no longer the one the page showed, a listed item is no longer an item at the head, or a listed item has an answer at the head. Items that already had an answer at the head when the list opened MUST keep it. No other item kind SHALL offer a bulk approval, except the bulk re-apply that "Members re-apply earlier answers in the dashboard" requires.
