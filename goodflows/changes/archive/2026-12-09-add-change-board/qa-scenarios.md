---
format: qa-scenarios/2
source: intent
change: "add-change-board"
specs: "ee54f3c3026c17ea1713acee12e66a9aeaf230b3"
review: null
scenarios:
  - id: 1
    name: "The board shows each column's cards"
    priority: must
    covers:
      - capability: "stored-changes-dashboard"
        requirement: "The list has empty states"
        implied: true
      - capability: "stored-changes-dashboard"
        requirement: "The board shows open changes in six columns"
        implied: true
      - capability: "stored-changes-dashboard"
        requirement: "Changes pages are scoped to the account's projects"
        implied: true
  - id: 2
    name: "Moving changes from the menu and by dragging"
    priority: must
    covers:
      - capability: "stored-changes-dashboard"
        requirement: "Members move changes from the board and the detail page"
        implied: true
      - capability: "stored-changes-dashboard"
        requirement: "Dashboard writes are made as the signed-in member"
        implied: true
  - id: 3
    name: "Approving names the version shown and credits the intent set"
    priority: must
    covers:
      - capability: "stored-changes-dashboard"
        requirement: "Approving from the dashboard names the version the member saw"
        implied: true
      - capability: "qa-scenario-sets"
        requirement: "A change approval follows the approved change's bytes"
        implied: true
  - id: 4
    name: "Ordering the board"
    priority: must
    covers:
      - capability: "stored-changes-dashboard"
        requirement: "Members order the board"
        implied: true
  - id: 5
    name: "Editing fields inline"
    priority: must
    covers:
      - capability: "stored-changes-dashboard"
        requirement: "Members edit a change's fields inline"
        implied: true
  - id: 6
    name: "Managing tags"
    priority: must
    covers:
      - capability: "stored-changes-dashboard"
        requirement: "Members manage the project's tags"
        implied: true
  - id: 7
    name: "Creating a change from the dashboard"
    priority: must
    covers:
      - capability: "stored-changes-dashboard"
        requirement: "A change deleted while open redirects"
        implied: true
      - capability: "stored-changes-dashboard"
        requirement: "Members create changes from the dashboard"
        implied: true
  - id: 8
    name: "A plain member writes and is credited without a key"
    priority: must
    covers:
      - capability: "project-events"
        requirement: "Stored change pushes and deletes are recorded in the project feed"
        implied: true
      - capability: "stored-changes-dashboard"
        requirement: "Dashboard writes are made as the signed-in member"
        implied: true
  - id: 9
    name: "The board and overview update live"
    priority: must
    covers:
      - capability: "project-overview"
        requirement: "The Changes card summarizes active stored changes"
        implied: true
      - capability: "stored-changes-dashboard"
        requirement: "Unknown projects, changes and versions redirect"
        implied: true
      - capability: "stored-changes-dashboard"
        requirement: "Pages update on project events"
        implied: true
      - capability: "stored-changes-dashboard"
        requirement: "The overview shows a Changes card"
        implied: true
  - id: 10
    name: "The board renders fast at 10,000 changes"
    priority: must
    covers:
      - capability: "stored-changes-dashboard"
        requirement: "The board stays fast"
        implied: true
  - id: 11
    name: "A placement refused after a cross-column move"
    priority: should
    covers:
      - capability: "stored-changes-dashboard"
        requirement: "Members order the board"
        implied: true
  - id: 12
    name: "A removed member writes nothing"
    priority: should
    covers:
      - capability: "stored-changes-dashboard"
        requirement: "Dashboard writes are made as the signed-in member"
        implied: true
---

# QA: add-change-board

Run these against the isolated server the verify-goodflows skill launches, in a project of Acme Corp created for the run with the default review policy, signed in as `user@example.com` (an owner) unless a step names `teammate@example.com`. API steps use the teammate's `verify-cli` key. "A valid version" means version files that pass `goodflows change validate` with no spec deltas and no `covers` entries, pushed through the API. Every dashboard action is done by clicking, through each card's menu unless a step says to drag.

## Scenarios

### 1. The board shows each column's cards (Must)

1. Open the project's Changes page while the project has no changes.
   - Expect: the list's empty state with a New change button, and no columns.
2. Through the API, create `b-one` with title `<b>bold</b>`, create `b-two` and push a valid version 1 to it, create `b-gone` and abandon it, tag `b-one` with a tag `ui`, and assign `b-two` to the teammate with priority `high`. Reload the page.
   - Expect: six columns from Backlog to Done; `b-one` and `b-two` are in Backlog; `b-one`'s title shows the literal text `<b>bold</b>` with its `ui` tag in its color; `b-two` shows `teammate@example.com`, priority `high` and valid; `b-gone` is on no column.
3. Open `?view=list`, then the board with the `ui` tag filter.
   - Expect: the list shows the rows with their filters; the board URL carries the tag filter and shows only `b-one`.
4. Pick a tag filter no change matches.
   - Expect: the columns are empty and the page names the filter.

### 2. Moving changes from the menu and by dragging (Must)

1. On `b-two`'s card, open Move to.
   - Expect: it offers Ready for human, Ready for agent and Abandoned, and not In progress, In review or Done.
2. Move `b-two` to Ready for human.
   - Expect: the card is in Ready for human, and `GET /changes/b-two` reads `ready_for_human`.
3. Drag `b-two`'s card onto the In review column.
   - Expect: the card returns to Ready for human, a message says change requests drive that column, and the moves list gains no entry.
4. Approve `b-two` at version 1 through the approve dialog, then choose Move to Ready for human and enter note `needs another look`.
   - Expect: the move happens only after the dialog is confirmed; the newest move is `ready_for_agent`→`ready_for_human` with that note and `approved_version` is null.
5. Abandon `b-two` from its detail page with a note, then restore it from the list's Abandoned filter row's detail page.
   - Expect: `b-two` leaves the board, then is back in Backlog; both moves are on the moves list with cause `person`.
6. Open `b-one`'s Move to, which has no version, then drag its card to Ready for human.
   - Expect: Move to offers neither Ready for human nor Ready for agent; the drag sends nothing, the card stays in Backlog, and the message says the change has no content yet.

### 3. Approving names the version shown and credits the intent set (Must)

1. Set the project's policy to `scenarios.approver = "other_member"` with `goodflows policy set`. Create `ap` through the API and push a valid version 1 with the teammate's key. Drag `ap`'s card into Ready for agent.
   - Expect: a dialog shows version 1 and valid, and nothing is sent until you confirm.
2. With the dialog open, push a valid version 2 to `ap` through the API, then confirm.
   - Expect: the dialog shows version 2 and asks again; `ap` is still in Backlog with `approved_version` null.
3. Confirm again.
   - Expect: `ap` is in Ready for agent with `approved_version` 2; its newest move is credited to `user@example.com`'s membership with `key` null.
4. As the teammate in their own browser session, create `ap-own`, push its version 1 through the API with the teammate's key, and approve it from its detail page.
   - Expect: the dialog says the approver policy refuses the teammate; `ap-own` stays in Backlog.
5. With the teammate's key, open a change request with `change_id` `ap` and upload version 2's `qa-scenarios.md` as its intent set with `"approval": "change"`.
   - Expect: `change_approval` has `recorded` true; the `scenario_set_approved` event has `via` `change`, an `actor` with `user@example.com`'s `user_id`, `key_id` null and `channel` `change`.
6. Create `ap-bad` through the API and push a version 1 that passes the push checks and carries a `qa-scenarios.md`, but whose `change.md` fails `goodflows change validate`, then approve it from the dashboard.
   - Expect: the dialog shows it invalid, the server refuses the move, and `ap-bad` stays in Backlog with the dialog saying why.

### 4. Ordering the board (Must)

1. Create `o-1`, `o-2` and `o-3` in that order through the API.
   - Expect: Backlog shows them in that order, after the earlier changes.
2. Choose Move up on `o-3` twice.
   - Expect: Backlog shows `o-3`, `o-1`, `o-2` in that order among them, and `GET /changes?sort=rank` agrees.
3. Drag `o-2` above `o-3`.
   - Expect: the order is `o-2`, `o-3`, `o-1`.
4. Tag `o-1` and `o-2` with `ord` through the API, filter the board by `ord`, and drag `o-1` above `o-2`.
   - Expect: `GET /changes?sort=rank` places `o-1` directly before `o-2`.
5. Move `b-two` to Ready for human from its card's menu, push a valid version to `o-1`, and drag `o-1`'s card into Ready for human, dropping it above `b-two`.
   - Expect: `o-1` is in Ready for human directly above `b-two`, and both the move and the placement are recorded.

### 5. Editing fields inline (Must)

1. On `o-2`'s card, set the title to `Ordering two`, the assignee to the teammate and the priority to `urgent`.
   - Expect: `GET /changes/o-2` reads that title, `teammate@example.com` and `urgent`; the card shows them.
2. Set the title to an empty string.
   - Expect: the refusal shows on the title field and the title stays `Ordering two`.
3. Open `o-2`'s tag picker, pick `ord` and `ui`, and while it is still open delete `ui` through the API. Save the picker.
   - Expect: `o-2`'s tags are `ord` only, and the picker shows a message naming `ui` as deleted.
4. In the picker, create a tag `fresh` and save.
   - Expect: the project has a tag `fresh` and `o-2` carries `ord` and `fresh`.

### 6. Managing tags (Must)

1. Follow the board's link to the tags page.
   - Expect: the URL is `/projects/<slug>/tags` and the project's tags are listed with their colors.
2. Create a tag named `<i>x</i>`, then a tag `ord` again.
   - Expect: the first is listed with its name as literal text; the second is refused on the name field.
3. Rename `fresh` to `renamed` and change its color.
   - Expect: `GET /projects/<slug>/tags` lists `renamed` with the new color, and `o-2`'s card shows `renamed`.
4. Delete `ord`.
   - Expect: a confirmation says 2 changes carry it; after confirming, `ord` is gone and `o-1` and `o-2` no longer carry it.

### 7. Creating a change from the dashboard (Must)

1. Press New change and submit id `Bad Id` with a title.
   - Expect: the refusal shows on the id field and no change is created.
2. Submit id `b-one`.
   - Expect: the form shows `change_exists` on the id field.
3. Submit id `from-ui` with title `Made in the browser`.
   - Expect: the detail page of `from-ui` opens in Backlog, and `GET /changes/from-ui` reads that title.
4. Look on the board, the list and the detail page for a delete action.
   - Expect: there is none.

### 8. A plain member writes and is credited without a key (Must)

1. Switch the dashboard to Globex Industries, where `user@example.com` is a plain member, open its seeded project's Changes page and create `g-one` from New change.
   - Expect: `g-one` is created in Backlog.
2. Move `g-one` to Abandoned with a note, then read `GET /changes/g-one/transitions` and the project event feed with a key of Globex created on the API keys page.
   - Expect: the move is credited to `user@example.com`'s membership with `key` null; the `change_created` and `change_state_changed` events have `actor` with that `user_id`, `key_id` null and `channel` `dashboard`.

### 9. The board and overview update live (Must)

1. Open the board in one session and, as the teammate, move `o-3` to Abandoned through the API.
   - Expect: within 2 seconds, `o-3` leaves the open board without a reload, and the filters and loaded cards stay.
2. Open `o-2`'s tag picker, pick a tag, and while it is open push a version to `o-1` through the API.
   - Expect: the board refreshes and the picker still shows the picked tag.
3. Open the project overview.
   - Expect: the Changes card shows a count for each of the six columns matching `GET /changes?state=...`, at most 5 open changes, and a link that opens the board.
4. Open `/changes?view=other`, then `/changes/no-such-change`.
   - Expect: the first shows the board; the second redirects to the board with a not-found flash.

### 10. The board renders fast at 10,000 changes (Must)

1. In a fresh project, create 10,000 changes through the API with a script, push a valid version to 3,000 of them, move 1,000 to Ready for human, approve 700 and start 500 of those, open a change request for 200 of the started changes, take 50 of them to a `needs_review` verdict with only person reasons so they are In review, report a merge on 100 so they are Done, and abandon 500.
2. Open the board 5 times and time each load until every column has rendered its first cards.
   - Expect: the median is under 1 second, and each column shows at most 50 cards.

### 11. A placement refused after a cross-column move (Should)

A person has to time the deletion between the drop's two requests, so this is driven by hand.

1. Drag `o-2`'s card into Ready for human above a card that is deleted through the API as the drop is made.
   - Expect: `o-2` is in Ready for human, keeps its old board order, and a message says it could not be placed.

### 12. A removed member writes nothing (Should)

The dashboard has no way to remove a member, so a person removes one in the database.

1. With the teammate's board open, delete the teammate's membership of Acme Corp, then move a card in that session.
   - Expect: nothing is written, and the teammate is sent to their accounts page.
