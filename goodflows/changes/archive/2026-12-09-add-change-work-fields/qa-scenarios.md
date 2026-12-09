---
format: qa-scenarios/2
source: intent
change: "add-change-work-fields"
specs: "5abc4e43e9856a5bb499b02434659a8038ef8035"
review: null
scenarios:
  - id: 1
    name: "Field edits create no version and keep state and approval"
    priority: must
    covers:
      - capability: "stored-changes"
        requirement: "A change's work fields are edited without a content version"
        implied: true
  - id: 2
    name: "Assign a change by member email"
    priority: must
    covers:
      - capability: "stored-changes"
        requirement: "A change is assigned to a member by email"
        implied: true
      - capability: "stored-changes"
        requirement: "Key access to stored changes"
        implied: true
  - id: 3
    name: "Priority values and the priority sort"
    priority: must
    covers:
      - capability: "stored-changes"
        requirement: "A change has a priority"
        implied: true
  - id: 4
    name: "Place changes on the board"
    priority: must
    covers:
      - capability: "stored-changes"
        requirement: "A project's changes have one board order"
        implied: true
  - id: 5
    name: "Create, list, rename, recolor and delete tags"
    priority: must
    covers:
      - capability: "change-tags"
        requirement: "Tags are created per project with a name and a color"
        implied: true
      - capability: "change-tags"
        requirement: "Tags are listed, renamed, recolored and deleted"
        implied: true
  - id: 6
    name: "Set a change's tags by name"
    priority: must
    covers:
      - capability: "stored-changes"
        requirement: "A change's tags are set by name"
        implied: true
      - capability: "stored-changes"
        requirement: "Reading a change returns its latest version and linked change requests"
        implied: true
  - id: 7
    name: "A project holds at most 500 tags"
    priority: must
    covers:
      - capability: "change-tags"
        requirement: "A project has at most 500 tags"
        implied: true
  - id: 8
    name: "The list filters and sorts by the work fields"
    priority: must
    covers:
      - capability: "stored-changes"
        requirement: "Changes are listed page by page"
        implied: true
  - id: 9
    name: "Concurrent edits, placements and tag deletes lose nothing"
    priority: must
    covers:
      - capability: "stored-changes"
        requirement: "Concurrent field edits keep every field sent"
        implied: true
      - capability: "stored-changes"
        requirement: "A project's changes have one board order"
        implied: true
      - capability: "stored-changes"
        requirement: "A change's tags are set by name"
        implied: true
  - id: 10
    name: "Field and tag edits are recorded in the feed"
    priority: must
    covers:
      - capability: "project-events"
        requirement: "Stored change pushes and deletes are recorded in the project feed"
        implied: true
      - capability: "project-events"
        requirement: "Events have a fixed shape"
        implied: true
  - id: 11
    name: "Public keys read but never write fields or tags"
    priority: must
    covers:
      - capability: "stored-changes"
        requirement: "Key access to stored changes"
        implied: true
      - capability: "change-tags"
        requirement: "Tags are listed, renamed, recolored and deleted"
        implied: true
  - id: 12
    name: "The OpenAPI document describes the new routes and events"
    priority: must
    covers:
      - capability: "change-tags"
        requirement: "The tag routes are in the OpenAPI document"
        implied: true
      - capability: "project-events"
        requirement: "Stored change events are in the OpenAPI document"
        implied: true
  - id: 13
    name: "Every filter and sort stays fast at 10,000 changes"
    priority: must
    covers:
      - capability: "stored-changes"
        requirement: "A project's changes have one board order"
        implied: true
      - capability: "stored-changes"
        requirement: "The filtered change list stays fast"
        implied: true
  - id: 14
    name: "The Changes list shows and filters by the work fields"
    priority: must
    covers:
      - capability: "stored-changes-dashboard"
        requirement: "The Changes list filters and pages changes"
        implied: true
      - capability: "stored-changes-dashboard"
        requirement: "List rows show each change and its linked change requests"
        implied: true
  - id: 15
    name: "The detail page shows assignee, priority and tags"
    priority: must
    covers:
      - capability: "stored-changes-dashboard"
        requirement: "The detail page shows the version it opens"
        implied: true
  - id: 16
    name: "Changes stored before this change get default fields"
    priority: should
    covers:
      - capability: "stored-changes"
        requirement: "A change's work fields are edited without a content version"
        implied: true
---

# QA: add-change-work-fields

Run these against the isolated server the verify-goodflows skill launches, with the `verify-cli` key from `cli.env` (the teammate, `teammate@example.com`, an admin of Acme Corp) unless a step names another key, in a project created for the run. "PATCH" means `PATCH /api/v1/projects/<slug>/changes/<id>`; "push" means a `goodflows-change/2` push to `/changes/<id>/versions` with the latest `base_version`.

## Scenarios

### 1. Field edits create no version and keep state and approval (Must)

1. Create `edit-me` with title `First`, push version 1 with a `qa-scenarios.md`, and move it to `ready_for_agent` with `version` 1.
   - Expect: `state` `ready_for_agent`, `approved_version` 1, `priority` `none`, `assignee` null, `tags` `[]`.
2. PATCH `{"title": "  Second  ", "priority": "high"}`.
   - Expect: `200`; the response and `GET /changes/edit-me` have `title` `Second`, `priority` `high`, `state` `ready_for_agent` and `approved_version` 1; the versions list still has only version 1, and the moves list gained no entry.
3. PATCH the same body again.
   - Expect: `200`; the feed gains no event.
4. PATCH `{"color": "red"}`, then `{}`, then `{"title": ""}`, then `{"rank": {"before": "x", "after": "y"}}`.
   - Expect: `422` each time, naming the field at fault; the change is unchanged.
5. Move `edit-me` to `abandoned`, then PATCH `{"priority": "low"}`.
   - Expect: `200`; `priority` is `low` and the state stays `abandoned`.
6. PATCH `/changes/no-such` with `{"priority": "low"}`.
   - Expect: `404`.

### 2. Assign a change by member email (Must)

1. Create `add-login` with title `Add login`, then PATCH it with `{"assignee": "USER@example.com"}`.
   - Expect: `200`; `assignee` is `user@example.com`'s `user_id` and email `user@example.com`.
2. PATCH with `{"assignee": "nobody@example.com"}`.
   - Expect: `422` with `errors.error` `unknown_assignee`; the assignee is unchanged.
3. Create a `pk_` key on the API keys page and list changes with it.
   - Expect: `add-login`'s row has `assignee` with that `user_id` and `email` null.
4. PATCH with `{"assignee": null}`.
   - Expect: `200`; `assignee` is null.

### 3. Priority values and the priority sort (Must)

1. Create `p-none`, `p-low`, `p-urgent` and `p-high`; PATCH their priorities to match their names, leaving `p-none` at `none`.
   - Expect: `200` each time.
2. PATCH `p-low` with `{"priority": "critical"}`.
   - Expect: `422`; `p-low` stays `low`.
3. `GET /changes?sort=priority&limit=200`.
   - Expect: among these four, the order is `p-urgent`, `p-high`, `p-low`, `p-none`.

### 4. Place changes on the board (Must)

1. Create `card-a`, `card-b` and `card-c` in that order, then `GET /changes?sort=rank&limit=200`.
   - Expect: the three appear in creation order at the end of the list, and no row carries a position.
2. PATCH `card-c` with `{"rank": {"before": "card-a"}}`.
   - Expect: `200`; the rank order of the three is `card-c`, `card-a`, `card-b`.
3. PATCH `card-a` with `{"rank": {"after": "card-b"}}`.
   - Expect: the order is `card-c`, `card-b`, `card-a`.
4. Push version 1 to `card-b` and move it to `ready_for_human`.
   - Expect: the order stays `card-c`, `card-b`, `card-a`.
5. PATCH `card-a` with `{"rank": {"before": "card-a"}}`, then with `{"rank": {"after": "no-such"}}`.
   - Expect: `422` with `errors.error` `unknown_neighbor` both times; the order is unchanged.
6. Create `card-d`.
   - Expect: `card-d` is last in the rank order.

### 5. Create, list, rename, recolor and delete tags (Must)

1. `POST /tags` with `{"name": "Backend"}`, then `{"name": "ui", "color": "blue"}`.
   - Expect: `201` with `Backend`/`gray`, then `ui`/`blue`.
2. Create `backend`, then a tag named `a,b`, then one with `color` `#ff0000`.
   - Expect: `409` `tag_exists` with `Backend` and `gray`; then `422` on `name`; then `422` on `color`.
3. Create a tag named `..`.
   - Expect: `422` on `name`; no tag is created.
4. `GET /tags`.
   - Expect: `Backend` and `ui`, ordered by name ignoring case, each with its color.
5. PATCH `/tags/BACKEND` with `{"name": "api", "color": "green"}`, then PATCH `/tags/api` with `{"name": "UI"}`.
   - Expect: `200` with `api`/`green`; then `409` `tag_exists`, and `api` is unchanged.
6. Create a tag named `needs review`, then PATCH `/tags/needs%20review` with `{"color": "pink"}`.
   - Expect: `200`; the tag is pink.
7. DELETE `/tags/no-such`.
   - Expect: `404`.
8. Create a second project, create tag `temp` in it, then delete that project.
   - Expect: the project delete succeeds, and its tags are gone with it.

### 6. Set a change's tags by name (Must)

1. PATCH `add-login` with `{"tags": ["API", "ui"]}`.
   - Expect: `200`; `GET /changes/add-login` has tags `api` (green) and `ui` (blue), ordered by name.
2. PATCH with `{"tags": ["api", "bakend"]}`.
   - Expect: `422` with `errors.error` `unknown_tag` naming `bakend`; the tags stay `api` and `ui`, and `GET /tags` has no `bakend`.
3. Rename `ui` to `frontend` and recolor it `purple` through the tag route, then read `add-login`.
   - Expect: its tags are `api` and `frontend` (purple).
4. PATCH with `{"tags": ["api"]}`.
   - Expect: its tags are only `api`.
5. Create 21 tags `t01` to `t21` and PATCH `add-login` with all 21.
   - Expect: `422`; the tags stay `api`.
6. DELETE `/tags/api`.
   - Expect: `204`; `add-login` has no tags and `GET /tags` has no `api`.

### 7. A project holds at most 500 tags (Must)

1. In a new project, create 500 tags with a script, then create one more.
   - Expect: the first 500 answer `201`; the 501st answers `422` with `errors.error` `tag_limit`.
2. Create a tag with the name of one of the 500 again.
   - Expect: `409` `tag_exists`, not `tag_limit`.
3. In another new project with 499 tags, send 5 creates of different names at once.
   - Expect: exactly one answers `201`; `GET /tags` lists 500.

### 8. The list filters and sorts by the work fields (Must)

1. Set up `f-1` (assignee `user@example.com`, priority `high`, tags `frontend` and `t01`), `f-2` (assignee `teammate@example.com`, priority `high`, tag `frontend`) and `f-3` (no assignee, priority `low`, no tags).
2. `GET /changes?assignee=user@example.com`, then `?assignee=none`.
   - Expect: the first lists `f-1` and no change assigned to anyone else; the second lists `f-3` and only unassigned changes.
3. `GET /changes?tag=frontend,T01`, then `?tag=frontend`.
   - Expect: the first lists only `f-1`; the second lists `f-1` and `f-2`.
4. `GET /changes?priority=high,low` and `?priority=high&assignee=teammate@example.com`.
   - Expect: the first lists `f-1`, `f-2` and `f-3` among only high and low changes; the second lists only `f-2`.
5. PATCH `f-3`'s title, then `GET /changes`.
   - Expect: `f-3` is first, by `updated_at`.
6. `GET /changes?sort=rank&limit=2`, then pass its `next_cursor` with `sort=priority`, then with `sort=rank`.
   - Expect: `422` with the priority sort; `200` with the next page of the rank order with the rank sort.
7. `GET /changes?assignee=nobody@example.com`, `?tag=no-such`, `?priority=critical`, `?sort=title`.
   - Expect: `422` each time.

### 9. Concurrent edits, placements and tag deletes lose nothing (Must)

1. Send at once a PATCH of `f-3` with `{"priority": "urgent"}` and one with `{"title": "Both stick"}`.
   - Expect: both answer `200`; `f-3` has `priority` `urgent` and `title` `Both stick`.
2. Create `r-1` to `r-10`, then send 10 placements at once, each placing `r-n` `{"before": "r-1"}` for n from 2 to 10.
   - Expect: all answer `200`; `GET /changes?sort=rank&limit=200` lists each of `r-1` to `r-10` exactly once, with `r-1` after every other `r-n`.
3. Create tag `race`, then send at once a PATCH of `f-3` with `{"tags": ["race"]}` and `DELETE /tags/race`.
   - Expect: the delete answers `204`; the PATCH answers `200` or `422` `unknown_tag`; afterwards `f-3` has no tag named `race` and `GET /tags` has none.

### 10. Field and tag edits are recorded in the feed (Must)

1. PATCH `f-2` with `{"priority": "medium", "tags": ["frontend"]}` while `f-2` already has tag `frontend`.
   - Expect: one `change_updated` event with `number` null and `data` `{"change_id": "f-2", "priority": "medium"}`, and the teammate's key as `actor`.
2. PATCH `f-2` with `{"rank": {"before": "f-1"}}`.
   - Expect: one `change_updated` with `data` `change_id` `f-2` and `rank` `{"before": "f-1"}`.
3. Create tag `ops`, rename it to `infra` with color `teal`, PATCH `f-1` with `{"tags": ["frontend", "t01", "infra"]}` and `f-2` with `{"tags": ["frontend", "infra"]}`, then delete `infra`.
   - Expect: `tag_created` with `name` `ops` and `color` `gray`; `tag_updated` with `from_name` `ops`, `name` `infra`, `color` `teal`; two `change_updated` events for the tagging; then one `tag_deleted` with `name` `infra` and no further `change_updated` for `f-1` or `f-2`.
4. PATCH `/tags/frontend` with `{"color": "purple"}`, its current color.
   - Expect: `200`; no `tag_updated` event is recorded.
5. PATCH `f-2` with `{"rank": {"before": "f-1"}}` again.
   - Expect: `200`; no event is recorded and `f-2`'s `updated_at` is unchanged.
6. Register a webhook through `POST /webhooks` with `types` `["change_updated", "tag_created", "tag_updated", "tag_deleted"]`.
   - Expect: `201` with those types.

### 11. Public keys read but never write fields or tags (Must)

1. With the `pk_` key, PATCH `f-1`, create a tag, PATCH `/tags/frontend` and DELETE `/tags/frontend`.
   - Expect: `403` each time; nothing changes.
2. With the `pk_` key, `GET /tags` and `GET /changes?tag=frontend`.
   - Expect: `200`; the tag list and the filtered rows match the `sk_` key's, with every assignee's `email` null.
3. With the `pk_` key, `GET /changes?assignee=user@example.com`, then `?assignee=none`.
   - Expect: `403`, then `200` listing only unassigned changes.

### 12. The OpenAPI document describes the new routes and events (Must)

1. Read the OpenAPI document.
   - Expect: it describes `PATCH /changes/{change_id}` and the four tag routes with each status they return, including `409` `tag_exists` and `422` `unknown_tag`, `unknown_assignee`, `unknown_neighbor` and `tag_limit`, and the list's `assignee`, `tag`, `priority` and `sort` parameters.
   - Expect: the project event types include `change_updated`, `tag_created`, `tag_updated` and `tag_deleted`, with the payload fields of each.

### 13. Every filter and sort stays fast at 10,000 changes (Must)

1. In one project, create 10,000 changes with a script; give 100 of them tag `hot`, assign 100 to `user@example.com`, set 100 to `urgent`, and place 100 with `rank`.
2. Call each of `?state=backlog`, `?tag=hot`, `?assignee=user@example.com`, `?priority=urgent`, `?sort=rank` and `?sort=priority`, with `limit=50`, five times each, timing each with curl's `time_starttransfer`.
   - Expect: the median of each set is under 100 ms, and each response holds 50 rows matching its filter.
3. In the same project, place a change `{"before": "<the first change in rank order>"}` 1,000 times, alternating two changes so each placement moves one, then time 5 more such placements.
   - Expect: the median of the last 5 is under 100 ms, and `?sort=rank&limit=200` lists every change at most once with the two placed changes on top.

### 14. The Changes list shows and filters by the work fields (Must)

1. Create tag `<i>x</i>` colored `red` and PATCH `f-1` with `{"tags": ["frontend", "t01", "<i>x</i>"]}`. Sign in as `user@example.com` and open the project's Changes page.
   - Expect: `f-1`'s row shows assignee `user@example.com`, priority high, its updated time, and tags `frontend` in purple and `<i>x</i>` in red as literal text; `f-3`'s row says it is unassigned.
2. Choose the tag filter `frontend` and the priority filter high, then reload the page.
   - Expect: the URL carries both filters; after the reload only `f-1` is listed (`f-2` is medium since scenario 10) and the filters stay selected.
3. Choose the assignee filter for unassigned changes.
   - Expect: only unassigned changes are listed, and the URL carries the filter.

### 15. The detail page shows assignee, priority and tags (Must)

1. Open `f-1`'s detail page.
   - Expect: it shows assignee `user@example.com`, priority high, and its tags in their colors with literal names.
2. Open the detail page of `card-a`, which has no version.
   - Expect: it shows unassigned, priority none and no tags, and says it has no content yet.

### 16. Changes stored before this change get default fields (Should)

This is a Should because it needs the verify skill's upgrade launch that `add-change-states` adds; scenario 1 covers the defaults for new changes.

1. Launch the server at this change's merge base, create `old-1` and `old-2` in that order and push a version to each, then migrate and launch this change's head on the same database.
   - Expect: both read with no assignee, priority `none` and no tags, `updated_at` equal to their latest push time (neither was moved), and `old-1` before `old-2` at the end of `?sort=rank`.
