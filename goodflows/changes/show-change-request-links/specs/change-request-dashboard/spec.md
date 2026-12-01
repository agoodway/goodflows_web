## ADDED Requirements

### Requirement: The header shows the change request's tickets and threads
Refs: D1, D2, D3, D5, D7, G1
In every change request state, the detail page's header SHALL show, on a line under the state, verdict and branches, every ticket in the change request's `links.tickets` and then every thread in its `links.threads`, each list in its stored order. The header MUST leave out the tickets when there are none, the threads when there are none, and the whole line when there are neither. The links MUST NOT make the page scroll sideways at phone width. The links SHALL NOT also be listed in the Details panel.

### Requirement: Clicking a ticket copies its id
Refs: D4, D8, G2
Clicking a ticket in the header SHALL copy that ticket id to the clipboard exactly as stored in `links.tickets`, and SHALL show the reader, visibly and to screen readers, whether the copy worked.

### Requirement: A thread opens in a new tab without a referrer
Refs: D6, G2
Each thread in the header SHALL be a link to its URL that opens in a new tab. Following it MUST NOT send any referrer, not even the dashboard's origin, and MUST NOT give the opened page access to the dashboard's window.
