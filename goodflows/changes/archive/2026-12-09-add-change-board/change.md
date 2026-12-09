---
format: goodflows-change/1
id: add-change-board
status: archived
size: project
door: one_way
capabilities: [stored-changes-dashboard, qa-scenario-sets, project-events, project-overview]
depends_on: [add-change-states, add-change-work-fields, add-server-change-validation, drive-change-state-from-change-requests]
goals:
  - {id: G1, text: "A member runs the project's changes from a board in the dashboard: sees each column, moves and orders cards, and approves a change"}
  - {id: G2, text: "A member edits a change's title, assignee, priority and tags, manages the project's tags, and creates a change without the API"}
  - {id: G3, text: "Every dashboard write obeys the same server rules as the API and is credited to the member who made it"}
non_goals:
  - {id: N1, text: "Editing a change's files, saving versions, uploading artifacts and the History timeline; add-change-editing adds them"}
  - {id: N2, text: "Deleting a change from the dashboard"}
  - {id: N3, text: "The start move in the dashboard; builds claim changes"}
  - {id: N4, text: "The goodflows CLI and the gf-* skills, which live in agoodway/goodflows"}
anti_goals:
  - {id: A1, text: "A dashboard action that gets past a rule the API enforces"}
  - {id: A2, text: "An approval made on a version the member did not see in the approve dialog"}
  - {id: A3, text: "A dashboard write credited to anyone but the signed-in member"}
decisions:
  - id: D1
    question: Where do the board and the list live?
    answer: "/dashboard/accounts/:account_slug/projects/:slug/changes is the board. The list moves to the same path with ?view=list and keeps its filters. The detail page URL is unchanged"
    by: user
    why: "Accepted recommendation (Q1, answered by number)"
    rejected: ["a separate /board path"]
  - id: D2
    question: Who may write from the dashboard?
    answer: "Any member of the account, whatever their role, may create a change, move it, place it, edit its fields and manage tags. The approving move follows scenarios.approver applied to the signed-in member's membership"
    by: user
    why: "Accepted recommendation (Q2, answered by number): the same rights any sk_ key of the account has"
    rejected: []
  - id: D3
    question: How are dashboard actions recorded?
    answer: "Credited to the signed-in member's membership with no key. Their events have actor channel dashboard and key_id null, as dashboard review answers have today, and a move made in the dashboard reads key null on the moves list"
    by: user
    why: "Accepted recommendation (Q3, answered by number)"
    rejected: []
  - id: D4
    question: How is an intent set credited when its approving move was made in the dashboard?
    answer: "At upload, the move's membership must still exist and the project's current scenarios.approver must allow it; there is no key to check. The approval is attributed to that membership with key null, and the scenario_set_approved event has the mover's user_id, key_id null and channel change"
    by: user
    why: "Accepted recommendation (Q4, answered by number): add-change-states credits the mover's key, which a dashboard move does not have"
    rejected: ["refuse to credit intent sets from dashboard approvals"]
  - id: D5
    question: How does a member approve?
    answer: "Dropping a card into Ready for agent, or pressing Approve on the detail page, opens a dialog with the latest version number, its validity and an optional note. Confirming sends the approving move with the version the dialog shows. On version_conflict the dialog shows the new latest version and asks again; when the version is invalid or the policy refuses the member, the card stays where it was and the dialog says why"
    by: user
    why: "Accepted recommendation (Q5)"
    rejected: []
  - id: D6
    question: What do drops into or out of the change-request columns do?
    answer: "They are refused before anything is sent: the card returns to its place and a message says change requests drive In progress, In review and Done."
    by: user
    why: "Accepted recommendation (Q6)"
    rejected: []
  - id: D7
    question: How are the other moves made?
    answer: "Sending a change back from Ready for agent, abandoning and restoring each open a dialog with an optional note. Abandon and restore are on the card's menu and the detail page. Abandoned changes have no column and appear under the list's Abandoned filter"
    by: user
    why: "Accepted recommendation (Q7)"
    rejected: []
  - id: D8
    question: How are columns paged?
    answer: "Each column shows its first 50 cards in board order with Load more; Done shows its 50 most recently moved into Done, newest first, with Load more"
    by: user
    why: "Accepted recommendation (Q8)"
    rejected: []
  - id: D9
    question: Do the board's filters work like the list's?
    answer: "The board takes the list's tag, assignee and priority filters, kept in the URL. Ordering stays allowed while filtered and places the card next to the visible neighbour it was dropped beside"
    by: user
    why: "Accepted recommendation (Q9)"
    rejected: ["disable ordering while filtered"]
  - id: D10
    question: How is a change created?
    answer: "A New change button opens a form for id and title; each refusal shows on its field, including change_exists. Success opens the change's detail page in Backlog"
    by: user
    why: "Accepted recommendation (Q10): abandon is the way out"
    rejected: []
  - id: D11
    question: How are tags managed and set?
    answer: "A project tags page creates, renames, recolours and deletes tags; deleting shows how many changes carry the tag and asks to confirm. Tags are set inline on a card or the detail page by picking existing tags or creating one"
    by: user
    why: "Accepted recommendation (Q11)"
    rejected: []
  - id: D12
    question: How live and how fast is the board?
    answer: "Another member's move or edit shows on an open board within 2 seconds. A drag against a card that changed meanwhile gets the server's refusal and the current board. A board for a project with 10,000 changes renders fully in under 1 second"
    by: user
    why: "Accepted recommendation (Q12)"
    rejected: []
  - id: D13
    question: Can cards be moved without dragging?
    answer: "Yes. Each card's menu and the detail page offer Move to with only the moves allowed from the card's state, and Move up and Move down for board order; dragging sends the same actions"
    by: user
    why: "Accepted recommendation (Q13): drag fails keyboard and touch users, and the menu lets the verify agent drive every move"
    rejected: []
  - id: D14
    question: What does a drop into another column at a given spot do?
    answer: "The move, then the placement, each recorded on its own. A refused move changes nothing. When the move succeeds and the placement fails, the move stays, the card keeps its old board order, and the member sees a message"
    by: user
    why: "Accepted recommendation (Q14): the server has no single call that does both"
    rejected: []
  - id: D15
    question: What happens to a member removed while a page is open?
    answer: "Every dashboard write checks the membership when it runs. A removed member's write does nothing and sends them to their accounts page"
    by: user
    why: "Accepted recommendation (Q15)"
    rejected: []
  - id: D16
    question: What does the overview card show?
    answer: "The number of changes in each of the six columns, the 5 most recently updated open changes, and a link to the board"
    by: user
    why: "Accepted recommendation (Q16)"
    rejected: []
  - id: D17
    question: How is the board's speed bar measured?
    answer: "The median time to the board's first full render over 5 loads, for a project with 10,000 changes spread over the states, on the verify skill's isolated server"
    by: user
    why: "Accepted recommendation (Q17), as add-change-states measures its list"
    rejected: []
  - id: D18
    question: What if a picked tag was deleted meanwhile?
    answer: "The change's tags are saved without it, and the picker shows the current tags with a message saying which tag is gone"
    by: user
    why: "Accepted recommendation (Q18): add-change-work-fields refuses an unknown tag with 422 unknown_tag, so the dashboard sends the list again without it"
    rejected: ["refuse the whole edit"]
  - id: D19
    question: Where does the tags page live?
    answer: "/dashboard/accounts/:account_slug/projects/:slug/tags, linked from the board"
    by: agent
    why: "A path under /changes would collide with a change whose id is tags"
    rejected: ["/projects/:slug/changes/tags"]
  - id: D20
    question: What does an empty board show?
    answer: "A project with no changes shows the list's empty state with the New change button. A board whose filters match nothing shows the columns empty and names the filters"
    by: agent
    why: "The list's empty states already explain creating a change; the board must not suggest the project has no changes when only the filter is empty"
    rejected: []
  - id: D21
    question: Does a card show its validity and linked change requests the same way as a list row?
    answer: "Yes: valid, invalid or not validated, and each linked change request as number and state linking to its page"
    by: agent
    why: "add-server-change-validation and add-change-states already fix what a list row shows; a card is the same facts in less space"
    rejected: []
  - id: D22
    question: Which moves do Move to and a drop offer or send?
    answer: "Only those the server would allow given what the card shows: no Ready for human or Ready for agent for a change with no version, and no Abandon while a linked change request is draft or open. A drag into Ready for human or Ready for agent of a change with no version is refused before anything is sent, saying it has no content yet"
    by: agent
    why: "The server's move rules depend on the version and the change requests as well as the state, and offering a move the server always refuses only produces errors"
    rejected: ["offer every move the state allows and let the server refuse"]
  - id: D23
    question: How does Done order a change with no recorded move into Done, and can Done be reordered?
    answer: "A Done change with no recorded move into done sorts by its latest version's push time, or its creation time when it has none, then id, among the others by their move time. Done offers no Move up or Move down, and a drop within Done is refused before anything is sent"
    by: agent
    why: "Changes migrated to Done by add-change-states have no moves, and Done does not show board order, so a placement there would change nothing visible"
    rejected: []
  - id: D24
    question: What does /changes show for another view value, and where do the Changes redirects land?
    answer: "Any view other than list shows the board. An unknown change or version, and a change deleted while open, redirect to the board"
    by: agent
    why: "The board is the Changes page now (D1)"
    rejected: []
  - id: D25
    question: What does Approve do on a detail page showing an older version?
    answer: "A detail page showing a version other than the latest offers no Approve and links to the latest version instead"
    by: agent
    why: "A2: the dialog names the latest version, so approving from a page showing older files would approve bytes the member did not read"
    rejected: ["let the dialog warn that the page shows another version"]
  - id: D26
    question: What happens to a picked tag another member renamed meanwhile?
    answer: "It stays picked under its new name. When a save is refused with unknown_tag, the dashboard reads the project's tags again, sends the list again without the names the project no longer has, and names only those as deleted"
    by: agent
    why: "Tags are sent by name, so a stale name after a rename would otherwise look deleted and drop a tag the change carries"
    rejected: ["treat every unknown_tag as a deleted tag"]
  - id: D27
    question: Which validity does a card and the approve dialog show?
    answer: "The latest version's stored validation result. The server's gate decides the move, and Move to does not filter on validity"
    by: agent
    why: "add-server-change-validation does not refresh stored results after a specs upload and validates again at each gate, so filtering on the stored mark could hide a move that would pass"
    rejected: ["validate again when the dialog opens"]
  - id: D28
    question: What does the dashboard do while a gated move is slow or the validator is unavailable?
    answer: "A move or approval waiting on the server does not block the rest of the board or its live updates, is not sent again while waiting, and a 503 is shown as a temporary failure to try again, not as a refusal. Nothing retries on its own"
    by: agent
    why: "add-server-change-validation lets a gate take up to 5 seconds and answer 503 when it cannot finish"
    rejected: []
  - id: D29
    question: What does creating a tag from the picker do when the name exists?
    answer: "A name equal to an existing tag ignoring case picks that tag. A tag created from the picker stays when the save that follows fails"
    by: agent
    why: "Tag names are unique ignoring case, and a member typing an existing name means that tag"
    rejected: ["refuse with tag_exists"]
  - id: D30
    question: Which field of the moves list shows that a dashboard move has no key?
    answer: "`key_id`, the field the moves list returns. A move made in the dashboard reads `key_id` null, which is D3's answer of no key under the field's wire name"
    by: agent
    why: "Found while building: the requirement said `key` null, but the moves list has no `key` field; it returns `key_id` (stored_change_json.ex), and the code sends it null"
    rejected: []
  - id: D31
    question: Where is a member sent when they were removed from the account while a page was open?
    answer: "To `/dashboard`, the accounts page D15 names. It opens an account the user still belongs to, or the home page when they belong to none"
    by: agent
    why: "Found while building: the app has no page named the accounts page, and the code redirects to `/dashboard`, which picks an account the user still belongs to"
    rejected: []
  - id: D32
    question: Where do Move up and Move down on the detail page place a change?
    answer: "Before the change directly above it, or after the one directly below it, in its column's board order with no filter. The detail page offers neither for a change in Done or abandoned"
    by: agent
    why: "Found while building: the requirement placed a change only among the cards shown on the board, but the detail page shows no cards, so the code reads the change's neighbours in its column's board order when the member presses the button"
    rejected: ["the board's filters, which the detail page does not have"]
  - id: D33
    question: What happens to a picked tag that the project deletes while the picker is open?
    answer: "The picker unpicks it and names it as deleted, whether a refresh or the server's `unknown_tag` refusal finds it. The next save repeats the message"
    by: agent
    why: "Found while building: the requirement named a deleted tag only on the `unknown_tag` refusal, but a refresh also finds it gone before any save, and D18 asks for a message saying which tag is gone"
    rejected: ["keep the deleted tag picked until a save is refused"]
  - id: D34
    question: What does closing the dialog of a move already sent do?
    answer: "It closes the dialog and says the move was already sent and is not cancelled. The move is neither cancelled nor sent again, and its result, or the rule that refused it, is shown as a message"
    by: agent
    why: "Found while building: the server has no way to take back a move it is already deciding, so the code keeps the move pending and reports its result by message, and no requirement stated what Close does while a move waits"
    rejected: ["keep Close disabled while the move waits, which traps the member in the dialog for up to 5 seconds"]
  - id: D35
    question: Does this change's copy of the feed requirement keep the valid field add-server-change-validation added to the Push stores a version scenario?
    answer: "Yes: the scenario's change_pushed data stays {\"change_id\": \"add-login\", \"version\": 1, \"archived\": false, \"valid\": true}, as main has it; the requirement paragraph is unchanged"
    by: user
    why: "tbrewer approved the recommendation (held question 1): \"Approve 1-4 as recommended\". This delta was written before add-server-change-validation archived, and archiving it as written would drop valid from the durable scenario"
    rejected: []
  - id: D36
    question: Whom does other_member compare the approving mover with?
    answer: "The membership that pushed the version the approving move named, as main's durable text says; this change adds only D4's dashboard parts"
    by: user
    why: "tbrewer approved the recommendation (held question 2): \"Approve 1-4 as recommended\". This delta was written before add-change-states' review answers archived that rule, and for an archived change the approved version and the version the move named differ"
    rejected: ["the membership that pushed the approved version"]
links:
  threads: ["https://ampcode.com/threads/T-01a247d3-57a7-72de-aed3-6517c67221e3"]
left_to_builder:
  - "The drag hook, card layout, menus, dialogs and the tags page layout, as long as every action is reachable without dragging and with the keyboard"
  - "How the board loads its columns, and whether it stores the time a change entered done, as long as *The board stays fast* and *Pages update on project events* hold"
  - "How a refused or failed action is shown, as long as the card returns to the place the server has for it and the message names the rule that refused it"
  - "Updating the verify-goodflows stored-changes-dashboard feature file for the board, the list's new URL and the tags page"
  - "Wording of every message a person reads, with the bar that each names the input or state at fault and what to do next"
  - "How each requirement is tested, with the bar that breaking the behavior of any Must scenario fails an automated test; the board's speed bar is checked automatically by a proxy such as each column's query using an index, not by timing"
---

## Why

tbrewer wants goodflows changes to work as project-management items with the server as the source of truth. The server changes before this one let the API do everything; the dashboard only shows it.

## Context

The Changes pages are LiveViews under `/dashboard/accounts/:account_slug/projects/:slug/changes`, and the durable spec says they write nothing. Pages refresh on project events through PubSub. The dashboard's JavaScript is LiveView colocated hooks plus LiveFilter, with no npm package file.

add-change-states adds states, moves, approval and its credit rule, which checks the mover's key. add-change-work-fields adds title, assignee, priority, tags with their own routes, and one board order per project placed with `before` or `after`. add-server-change-validation adds each version's validity and the gates. drive-change-state-from-change-requests makes In progress, In review and Done follow change requests and refuses manual moves into them. Those four are approved and not built; this branch carries their change files so the dependencies resolve. add-change-work-fields, add-server-change-validation and drive-change-state-from-change-requests each replace the stored change feed requirement in project-events; this change merges their three versions, since D3 changes its actor clause. Their other shared requirements (the event types, the OpenAPI event list, list rows and the detail page) are merged by whichever of them archives later, and this change does not touch them.

## Approaches

- **A, picked:** LiveView all the way. Each dashboard action calls the server function the API route calls, as the signed-in member, so each rule is checked once, with no new JavaScript dependency.
- **B:** the same server side with npm libraries for drag and drop. A package pipeline and dependencies to maintain for little gain on the board.
- **C:** the browser calls the JSON API with a session-backed token. A second way to authenticate, and a client-side app unlike every other page.
