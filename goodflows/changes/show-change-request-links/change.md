---
format: goodflows-change/1
id: show-change-request-links
status: approved
size: small
door: two_way
capabilities: [change-request-dashboard]
depends_on: []
goals:
  - {id: G1, text: "A reviewer can tell from the change request page's header which tickets and threads the change request is for"}
  - {id: G2, text: "From the header, a reviewer copies a ticket id or opens a thread in one click"}
non_goals:
  - {id: N1, text: "Turning ticket ids into links to an issue tracker; the server knows no tracker URL for a ticket"}
  - {id: N2, text: "Changing how the workflow run page shows its tickets and threads; its copy buttons do gain the visible copy failure of D8"}
  - {id: N3, text: "Adding or editing a change request's links after it opens, or changing the links format, the API or the CLI"}
anti_goals: []
decisions:
  - id: D1
    question: Where on the change request page do the links show?
    answer: In the header, on a line under the state badge, verdict badge and branches; not also in the Details panel
    by: user
    why: "tbrewer asked for them in the header under the statuses. Accepted recommendation: not repeating them in Details, which would list them twice"
    rejected: [the Details panel, both the header and the Details panel]
  - id: D2
    question: In which change request states does the header show the links?
    answer: draft, open, merged and closed
    by: user
    why: "Accepted recommendation: the links never change after the change request opens, and finding the ticket of a merged change request is a common reason to look"
    rejected: [only draft and open]
  - id: D3
    question: What does the header show when a change request has no tickets, no threads, or neither?
    answer: It leaves out the part with nothing in it, and leaves out the whole links line when both are empty
    by: user
    why: "Accepted recommendation: the header is a summary, and an empty line or a None there is noise"
    rejected: [show None]
  - id: D4
    question: What does clicking a ticket do?
    answer: The whole ticket tag is a copy control; clicking it copies the ticket id exactly as the opener sent it, and the page says whether the copy worked
    by: user
    why: "tbrewer asked for click to copy the ticket ids. Accepted recommendation: the whole tag copies rather than a separate icon beside a plain tag"
    rejected: [a separate copy icon beside each ticket tag, a link to a tracker]
  - id: D5
    question: How many links does the header show?
    answer: Every ticket and every thread the change request has, wrapping onto more lines as needed
    by: user
    why: "Accepted recommendation: one to three links is usual, and hiding a ticket behind '+N more' defeats identifying the change request"
    rejected: [the first few with '+N more']
  - id: D6
    question: How does a thread link open?
    answer: In a new tab, without giving the opened page a handle back to the dashboard and without sending a referrer
    by: user
    why: "Accepted recommendation, asked on its own: noreferrer also drops the origin today's referrer policy still sends, and noopener drops the window handle a new tab would otherwise get. The thread's site needs neither"
    rejected: [same tab with the dashboard's origin-only referrer, as the workflow run page does today]
  - id: D7
    question: In what order do the links show?
    answer: Tickets before threads, each in the order the opener sent them
    by: agent
    why: Tickets name what the change request is for, which is the first thing a reviewer looks for; the opener's order is the only order the server has
    rejected: [sorted alphabetically]
  - id: D8
    question: Does a sighted reader see whether a ticket copy failed?
    answer: Yes, and on every dashboard copy control, not only ticket tags; the control shows the result of a copy, success or failure, visibly as well as to screen readers, and a browser with no clipboard access at all counts as a failure
    by: user
    why: "Accepted recommendation: the dashboard's copy control shows only success visibly, so a sighted reader whose browser blocks the clipboard believes the value was copied, on every page that uses it; fixing it once in the shared control avoids two copy controls that behave differently"
    rejected: [failure announced to screen readers only, as the copy control does today, a separate control used only for ticket tags]
left_to_builder:
  - "How a thread's text is shown, such as wrapping or shortening a long URL, as long as a reader can tell which site and thread it is"
  - Labels, icons and the visual style of the links line and its ticket tags
  - "The wording of the copy feedback, with the bar that it says whether the value was copied"
  - "How each requirement is tested, with the bar that mix test fails when the rendered page breaks a Must scenario's markup: the links' order, the parts left out, the exact ticket value wired to copy, and each thread's new-tab and no-referrer, no-opener attributes. What happens in a browser (the clipboard's contents, the visible copy feedback, the new tab's referrer and opener) is checked by the verification run against the Must scenarios; this change adds no browser test tool (tbrewer's call)"
---

## Why

A reviewer opening a change request wants to know which ticket or issue it is for, and to get to the discussion behind it. The change request already stores that, as `links.tickets` and `links.threads`, but the page shows neither, so today the only way to see them is the API JSON.

## Context

A change request's `links` are set once, when it opens (`goodflows cr open` or `POST` to the API), and never change. `tickets` are bare ids such as `LIN-123`, 1 to 64 printable ASCII characters other than `,`, unique ignoring case and stored in `links` as sent; `threads` are normalized `https://` URLs of at most 2,048 bytes with no query, fragment or user info. Each list holds 1 to 32 entries. The change request already loads with its `links`, so showing them needs no new query.

The detail page's header shows the number and title, then a line with the state badge, the verdict badge while active, and the source and target branches. The Details panel lists head, branches, opener, linked change, parent and open time.

The workflow run page shows the same `links` shape in its summary: tickets as plain tags and threads as links that open in the same tab. The dashboard's browser headers set a `strict-origin-when-cross-origin` referrer policy, so a cross-origin link sends only the dashboard's origin. The dashboard has a copy control that copies a value.

The API hides `threads` from public keys. The dashboard is only for account members, so the page shows threads in full.

`reword-scenario-and-claim-review-items` and `switch-dashboard-routing-to-account-slug` are in flight on the same capability. The first changes the review items and the second the page's URLs and scoping, neither the header, so this change depends on neither and lands independently (tbrewer's call).

## Approaches

- **Show what is stored, with copyable tickets (picked).** Tickets as tags that copy their id, threads as links. It changes only the page and covers identifying the ticket and opening the threads.
- **Also link tickets through a per-project tracker setting.** A project maps a ticket prefix to a URL pattern, so `LIN-123` links to Linear. Every ticket becomes clickable, but it adds stored data, a settings surface and a second capability, a one-way door about three times the size. Left as a possible follow-up change.
- **Store tickets as URLs.** Changes the `links` format the API, CLI and workflow runs share, and breaks the run page's ticket tags and filters. Rejected.
