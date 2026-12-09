---
format: goodflows-change/1
id: add-change-work-fields
status: archived
size: project
door: one_way
capabilities: [stored-changes, change-tags, project-events, stored-changes-dashboard]
depends_on: [add-change-states]
goals:
  - {id: G1, text: "A change can be assigned, prioritized, tagged, placed on the board and renamed without touching its content, its state or its approval"}
  - {id: G2, text: "The change list filters and sorts by those fields"}
  - {id: G3, text: "Tags are kept per project and can be renamed and colored in one place"}
non_goals:
  - {id: N1, text: "Editing fields, placing cards or managing tags from the dashboard; add-change-board-and-editing adds them"}
  - {id: N2, text: "The goodflows CLI and the gf-* skills, which live in agoodway/goodflows"}
  - {id: N3, text: "Epics or any grouping above a change"}
anti_goals:
  - {id: A1, text: "A field edit creating a content version, recording a move or changing approved_version"}
  - {id: A2, text: "A typo in a tag name creating a stray tag"}
  - {id: A3, text: "A change linked to a tag that no longer exists"}
decisions:
  - id: D1
    question: How are a change's work fields edited?
    answer: "PATCH /api/v1/projects/:project/changes/:change_id takes any of title, assignee, priority, tags and rank. It works in every state, Done and Abandoned included, never creates a content version, never records a move and never changes approved_version. A PATCH that changes nothing answers 200 and records nothing"
    by: user
    why: "Accepted recommendation (Q1): assigning or tagging a change mid-build is normal project work, and the lock from add-change-states covers content only"
    rejected: ["refuse field edits in locked states"]
  - id: D2
    question: How is the assignee named and shown?
    answer: "assignee takes the email of a member of the account, or null to unassign; an email that is not a member is 422 unknown_assignee. Responses carry assignee as {user_id, email}, and pk_ keys see email null"
    by: user
    why: "Accepted recommendation (Q2): emails are what a person or agent knows, and no API lists member ids"
    rejected: ["assign by user_id"]
  - id: D3
    question: What priorities are there?
    answer: "none, low, medium, high and urgent. Every change starts at none, existing ones included. Sorting by priority puts urgent first and none last"
    by: user
    why: "Accepted recommendation (Q3)"
    rejected: []
  - id: D4
    question: How is the board order kept?
    answer: "One order across the whole project; each board column shows its changes in that order, and a move to another state keeps a change's place. A change is placed with rank {before: <id>} or {after: <id>}, naming a neighbouring change, and the server works out the position, which is never exposed. New and existing changes go to the bottom in creation order"
    by: user
    why: "Accepted recommendation (Q4): an order per column would make a card lose its place every time a change request moves it"
    rejected: ["one order per board column", "clients send a numeric position"]
  - id: D5
    question: What is a tag?
    answer: "A record of its own per project, with a name and a color, that can be renamed and recolored in one place; a change links to some of them"
    by: user
    why: "tbrewer: \"labels should be like tags\" and \"tags should be renamable and colored\" (approach B)"
    rejected: ["free-text tags stored on the change"]
  - id: D6
    question: What names and colors may a tag have?
    answer: "name is 1 to 50 characters after trimming, with no control characters and no commas, unique per project ignoring case. color is one of gray, red, orange, yellow, green, teal, blue, purple and pink; a new tag defaults to gray"
    by: user
    why: "Accepted recommendation (Q5): a fixed palette keeps every tag readable on the dashboard"
    rejected: ["any hex color"]
  - id: D7
    question: Which routes manage tags?
    answer: "POST /projects/:project/tags creates a tag, GET /projects/:project/tags lists them by name, PATCH /projects/:project/tags/:name renames or recolors one, and DELETE /projects/:project/tags/:name removes it from every change and deletes it. Renaming to a name another tag has, ignoring case, is 409 tag_exists"
    by: user
    why: "Accepted recommendation (Q6)"
    rejected: []
  - id: D8
    question: How are a change's tags set?
    answer: "tags in the change PATCH is the full list of tag names, matched ignoring case, and replaces the change's tags. An unknown name is 422 unknown_tag naming it, and nothing is created. A change has at most 20 tags"
    by: user
    why: "Accepted recommendation (Q7): refusing unknown names stops a typo from making a stray tag"
    rejected: ["create unknown tags on the fly", "add and remove tags one at a time"]
  - id: D9
    question: How does the list filter and sort by the fields?
    answer: "GET /changes gains assignee (an email or none), tag (one or more names; a change must have all of them), priority (one or more values) and sort (updated, the default, rank or priority). Each sort has its own cursor, and a cursor from another sort is 422"
    by: user
    why: "Accepted recommendation (Q8)"
    rejected: []
  - id: D10
    question: Which events are recorded?
    answer: "change_updated with change_id and only the fields that changed, each with its new value, tags by name and the assignee by user_id. tag_created, tag_updated (with from_name, name and color) and tag_deleted for tags. A tag delete records tag_deleted only, not one change_updated per change it touched. Webhooks can select all of them"
    by: user
    why: "Accepted recommendation (Q9)"
    rejected: []
  - id: D11
    question: Can a change be renamed?
    answer: "Yes, with title in the PATCH, under the same rules as at creation: 1 to 200 characters after trimming, with no control characters, stored trimmed"
    by: user
    why: "Accepted recommendation (Q10): settles add-change-states' D38, which left renaming to this change"
    rejected: []
  - id: D12
    question: What do reads return?
    answer: "The change read and list rows gain assignee, priority, tags (each with name and color) and updated_at, the time of the last field edit, push or move. pk_ list rows get them too"
    by: user
    why: "Accepted recommendation (Q11)"
    rejected: []
  - id: D13
    question: What does the dashboard show?
    answer: "List rows and the detail page show the assignee, priority and colored tags. The Changes list keeps its state filter and gains tag, assignee and priority filters kept in the URL. Nothing on the dashboard writes"
    by: user
    why: "Accepted recommendation (Q12): filters only read, so they fit this change"
    rejected: []
  - id: D14
    question: What happens when two edits arrive at once?
    answer: "A PATCH writes only the fields it sends, so edits of different fields both stick and the later edit of one field wins. Board-order moves of one project run one at a time, so two cards placed at once never share a place or lose theirs, and placing a change next to a neighbour a concurrent edit just moved still puts it next to that neighbour"
    by: user
    why: "Accepted recommendation (Q13): these are fields people set, not content, so a version check would only cause retries"
    rejected: ["a version check on field edits"]
  - id: D15
    question: What limits apply?
    answer: "At most 500 tags per project; the 501st is 422 tag_limit. Board order keeps working through any number of placements with no limit; after 1,000 placements at the same spot in a project of 10,000 changes, a placement still takes under 100 ms as the API's median response time on the isolated verify server, and an occasional renumbering is allowed while that holds"
    by: user
    why: "Accepted recommendation (Q14, Q19): \"no slowdown\" needed a number a test can measure"
    rejected: []
  - id: D16
    question: How fast must the list be with the new filters and sorts?
    answer: "Every filter and sort here meets add-change-states' bar: 50 rows out of 10,000 changes in under 100 ms as the API's median response time over 5 calls on the isolated verify server, with each filter and sort using an index"
    by: user
    why: "Accepted recommendation (Q15)"
    rejected: []
  - id: D17
    question: What do retries and errors look like?
    answer: "Creating a tag whose name exists is 409 tag_exists with the existing tag's name and color. Deleting a tag that does not exist is 404. A before or after that is not a change of the project, or is the change itself, is 422 unknown_neighbor"
    by: user
    why: "Accepted recommendation (Q16)"
    rejected: []
  - id: D18
    question: What happens around a change when its assignee leaves or a tag is deleted mid-edit?
    answer: "When the assignee leaves the account, the server unassigns them in the same transaction and records one change_updated per affected change with a null actor. A tag delete and a PATCH adding that tag run one after the other: the change ends without the tag, or the PATCH gets unknown_tag, never a link to a deleted tag"
    by: user
    why: "Accepted recommendation (Q17)"
    rejected: []
  - id: D19
    question: Who may edit fields and manage tags?
    answer: "Any sk_ key of the account edits fields, places cards and manages tags, without the approver policy. pk_ keys get 403 on every write and may list changes and tags"
    by: user
    why: "Accepted recommendation (Q18)"
    rejected: ["only admins manage tags"]
  - id: D20
    question: What does sort=updated order by?
    answer: "updated_at, newest first, then id"
    by: agent
    why: "D12 defines updated_at as the last edit, push or move, and Q8 named the default sort updated; for a change only pushed it equals today's order, and ordering by push time alone would leave a renamed or reassigned change where it was"
    rejected: ["keep ordering by latest push time under the name updated"]
  - id: D21
    question: How is a tag named in a route path?
    answer: "By its name, percent-encoded, matched ignoring case"
    by: agent
    why: "D6 allows spaces and other characters in names, and D7 keys the routes by name"
    rejected: ["forbid / in names", "key tag routes by an id"]
  - id: D22
    question: What does change_updated carry for a board-order move?
    answer: "rank with the neighbour as sent, {before: <id>} or {after: <id>}"
    by: agent
    why: "D4 never exposes the position, and the neighbour is what a reader of the feed can act on"
    rejected: ["the internal position"]
  - id: D23
    question: How is a PATCH body checked?
    answer: "It holds one or more of title, assignee, priority, tags and rank and no other key; rank holds exactly one of before and after; anything else is 422 on the field at fault. Priority sort ties break by updated_at, then id"
    by: agent
    why: "The strict body rules of the other stored-change routes"
    rejected: ["ignore unknown keys"]
  - id: D24
    question: How is unassigning a departed member checked, when no route removes a member today?
    answer: "By an automated test through the account code that removes a member. No Must scenario drives it, because the verify skill may not call contexts and no route or page removes a member"
    by: agent
    why: "Leaving the rule untested would let the change keep a dangling assignee; adding a member-removal route is outside this change"
    rejected: ["add a member-removal route"]
  - id: D25
    question: What do changes stored before this change get?
    answer: "No assignee, no tags, and updated_at equal to the latest of its creation time, latest push time and newest recorded move"
    by: agent
    why: "D3 and D4 already set the defaults; add-change-states records moves before this migration runs, so D12's definition of updated_at counts them"
    rejected: []
  - id: D26
    question: May a pk_ key filter the list by assignee email?
    answer: "No. A pk_ request with an assignee email is 403; assignee=none stays allowed"
    by: agent
    why: "D2 hides assignee emails from pk_ keys, and an email filter would let a pk_ holder test which emails are members and tie them to user_ids"
    rejected: ["allow it, as other list filters"]
  - id: D27
    question: Which events move updated_at?
    answer: "Field edits that change a field, pushes, moves, and the server unassigning a departed member. Tag renames, recolors and deletes do not"
    by: agent
    why: "updated_at follows the events recorded for the change itself"
    rejected: []
  - id: D28
    question: Does a placement that leaves the board order as it is count as an edit?
    answer: "No. It answers 200, records no event and leaves updated_at unchanged"
    by: agent
    why: "D1 and D17: a PATCH that changes nothing records nothing"
    rejected: []
  - id: D29
    question: In what order does the dashboard list changes?
    answer: "By updated_at newest first, then id, like the API's default sort"
    by: agent
    why: "D20 moves the API default to updated_at; two orders for one list would confuse a member comparing them"
    rejected: ["keep ordering by latest push time"]
  - id: D30
    question: What happens to tags when their project is deleted, and what does a tag PATCH answer?
    answer: "Deleting a project deletes its tags; tags do not block project deletion. A tag PATCH answers 200 with the tag's name and color, and one that changes nothing records no event"
    by: agent
    why: "A tag means nothing without its project, and D17's no-op rule applies to tags as to changes"
    rejected: ["tags block project deletion"]
  - id: D31
    question: What does a sort=rank or sort=priority cursor hold, and what if its change moves between pages?
    answer: "Every cursor is opaque: no client can read a position from it. The next page continues after the place the cursor's change held when the page was read, so a card placed elsewhere during paging may be skipped or repeated, and the request never fails for it"
    by: agent
    why: "D4 never exposes the position, and failing a page because someone moved a card would break every board that pages while people work"
    rejected: ["a cursor that names the change and looks up its current place", "refuse a cursor whose change moved"]
  - id: D32
    question: What if a member is removed while a PATCH assigns them?
    answer: "The two take effect one after the other: the PATCH assigns a member who still exists, and the removal then unassigns the change with its event, or the PATCH gets unknown_assignee. No change is ever assigned to a removed member, and no assignment is cleared without a change_updated event"
    by: agent
    why: "D18 settles the tag delete race the same way, and A3's reasoning applies to members"
    rejected: []
  - id: D33
    question: In what order are a field edit's and a tag create's errors decided?
    answer: "A PATCH: 403 for a pk_ key, 404 for an unknown id, 422 on the body shape, unknown_assignee, unknown_tag naming every unknown name, then unknown_neighbor. A tag create: 403, 422 on the body, tag_exists, then tag_limit, so a retried create at the limit still gets tag_exists. A pk_ list request with an assignee email is 403 before any 422"
    by: agent
    why: "Agents branch on errors.error, D17 makes a retried create harmless, and D26 forbids a pk_ key from learning which emails are members"
    rejected: []
  - id: D34
    question: Does the dashboard show the time it sorts by?
    answer: "Yes. Each row shows its updated time as well as its latest push time"
    by: agent
    why: "D29 sorts by updated_at, and a row lifted by a rename but showing an old push time looks out of order"
    rejected: []
  - id: D35
    question: May a tag be named only with dots?
    answer: "No. A name made only of . characters is 422"
    by: agent
    why: "Clients and proxies remove dot segments from paths, so a tag named . or .. could be created but never renamed or deleted through D21's routes"
    rejected: []
  - id: D36
    question: Is unassigning a removed member's changes bounded?
    answer: "Not in this change. No route removes a member yet; the change that adds one decides how a member with many assigned changes is removed"
    by: agent
    why: "The cost depends on how removal is offered, which is outside this change"
    rejected: []
  - id: D37
    question: Does the feed's event type list keep release_published and deployment_status_changed?
    answer: "Yes. The event type list and the list of events with number null keep release_published and deployment_status_changed beside change_updated, tag_created, tag_updated and tag_deleted"
    by: agent
    why: "Found while building: the delta was written on a base before add-releases-and-deployments merged, which added both types; restoring them changes nothing D10 answered and no wire contract, and dropping them would let archiving remove two types the code still emits"
    rejected: ["leave the delta's lists as written"]
  - id: D38
    question: Which body rules do tag create and rename follow?
    answer: "The strict-JSON rules of change request routes: a body over 64 KiB is 413, a non-JSON Content-Type or a Content-Encoding other than identity is 415, and malformed JSON is 400"
    by: user
    why: "tbrewer approved the recommendation (held question 2): \"Approve 1-5 as recommended\""
    rejected: []
  - id: D39
    question: In what order is a tag PATCH decided?
    answer: "403 for a pk_ key, then 404 for a name the project has no tag for, then 422 on the body, then 409 tag_exists"
    by: user
    why: "tbrewer approved the recommendation (held question 3): \"Approve 1-5 as recommended\""
    rejected: []
  - id: D40
    question: How long does a sort=rank cursor stay valid?
    answer: "For the life of the project; the log of board renumberings that maps old cursors is kept as long as the project"
    by: user
    why: "tbrewer approved the recommendation (held question 5): \"Approve 1-5 as recommended\""
    rejected: ["let rank cursors expire and prune the log"]
  - id: D41
    question: Does the feed requirement keep the change_request move fields that drive-change-state-from-change-requests added?
    answer: "Yes. change_state_changed keeps change_request_number and verdict_state (both null unless cause is change_request), and its actor stays null for a change_request move, beside the new change_updated and tag events"
    by: agent
    why: "Found while building: the delta was written before drive-change-state-from-change-requests merged to main as 5372744, which added these fields; restoring them changes nothing D10 answered and no wire contract, and dropping them would let archiving remove fields the code still emits"
    rejected: ["leave the delta's text as written"]
links:
  threads: ["https://ampcode.com/threads/T-01a247d3-57a7-72de-aed3-6517c67221e3"]
left_to_builder:
  - "Table and column layout, and how board positions are stored, as long as D15's placement bar holds and positions never appear in a response"
  - "The indexes and queries behind each filter and sort, as long as D16's bar holds"
  - "Dashboard layout of the assignee, priority and tags, and the exact shade of each named color, as long as tag text stays readable on its color in the light and dark themes"
  - "How the new routes and fields are described in the OpenAPI document, under the rule that every route is described with every status it returns"
  - "Wording of every error a person reads, with the bar that each names the input or state at fault and what to do next"
  - "How each requirement is tested, with the bar that breaking the behavior of any Must scenario fails an automated test, including D24's member-removal path"
---

## Why

tbrewer wants goodflows changes to work as project-management items.

## Context

`add-change-states` gives each stored change a title, a state from Backlog to Done, a move history and `approved_version`, and makes content pushes name their base version.

Nothing in the app has tags or an assignee yet. The list pages by `(last_pushed_at, change_id)`.

This change depends on `add-change-states` because it modifies requirements that change adds: the list, the change read, key access, the speed bar, the event types and the dashboard pages.

## Approaches

- **A:** fields on the change and tags as a list of strings on it. Simplest, and a tag exists while any change uses it, but a tag cannot be renamed everywhere or given a color.
- **B, picked:** the fields on the change, and tags as records of their own per project that a change links to. A tag can be renamed and recolored in one place, and an unknown name is refused instead of making a stray tag. It costs a tag table, tag routes, and lookups on edits and filters.
