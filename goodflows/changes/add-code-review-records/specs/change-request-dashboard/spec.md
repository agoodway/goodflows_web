## ADDED Requirements

### Requirement: The detail page lists code reviews
Refs: D6, D12, D17, D19, G1, A1
The change request detail page SHALL list every code review of the change request, newest stored first, each with its outcome, its reviewer and model marked as self-reported, its commit, when it was stored, the number of findings per severity, and whether it covers the current head, covers another commit only, or read uncommitted code. A new review SHALL appear without a reload within 2 seconds of being stored. A merged or closed change request SHALL show its reviews the same way.

### Requirement: A listed code review opens to its findings and report
Refs: D5, D17, D20, D31, G1
A member SHALL be able to open a listed review and read each finding with every field it has, and the whole report. Report and finding text SHALL follow the rules of *Rendered scenario text is sanitized*, except that raw HTML SHALL show as the text that was sent, so that nothing in a review is left out. A link whose address those rules do not allow, and every image, SHALL show as its text followed by its address. A page refresh caused by a project event SHALL keep an opened review open.

### Requirement: Code reviews do not slow the detail page
Refs: D22, D28, D32
Opening the detail page of a change request with 100 reviews, each with a report of 1,048,576 bytes and 200 findings, SHALL take at most 200 ms longer than with none, each the median of 5 loads on the isolated server the verify skill launches. Whatever a review holds, its findings and whole report SHALL be readable within 2 seconds of a member opening it. The descriptions and suggested fixes of all findings together, and the report, SHALL each show as plain text, with a note that says so, when they have more than 100,000 lines, when formatting them fails, or when it takes longer than the limit. The limit SHALL be 1,500 ms for a review whose descriptions, suggested fixes and report hold at most 20,000 bytes together, and 500 ms for a larger one. The page SHALL keep answering clicks and showing new reviews within 2 seconds meanwhile.
