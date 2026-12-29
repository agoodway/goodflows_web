---
paths:
  - "app/lib/good_flows/change_tags.ex"
  - "app/lib/good_flows/change_tags/**"
  - "app/lib/good_flows_web/controllers/api/v1/change_tag_*.ex"
  - "app/lib/good_flows_web/schemas/change_tag*.ex"
  - "app/lib/good_flows_web/schemas/stored_change_work_fields.ex"
  - "app/lib/good_flows_web/schemas/stored_change_assignee.ex"
  - "app/lib/good_flows_web/schemas/stored_change_priority.ex"
  - "app/lib/good_flows_web/schemas/stored_change_update_request.ex"
  - "app/lib/good_flows_web/schemas/stored_change_update_error_response.ex"
  - "app/lib/good_flows_web/live/stored_change_live/**"
  - "app/lib/good_flows_web/components/stored_change_components.ex"
  - "app/priv/repo/migrations/*_create_change_tags.exs"
  - "app/priv/repo/migrations/*_add_work_fields_to_stored_changes.exs"
  - "app/priv/repo/migrations/*_add_description_to_stored_changes.exs"
  - "app/priv/repo/migrations/*_create_rank_through_renumbers.exs"
  - "app/test/good_flows/change_tags_concurrency_test.exs"
  - "app/test/good_flows/stored_change_work_fields_concurrency_test.exs"
  - "app/test/good_flows/stored_change_list_speed_test.exs"
  - "app/test/good_flows/migrations/add_work_fields_to_stored_changes_migration_test.exs"
  - "app/test/good_flows_web/controllers/api/v1/change_tag_controller_test.exs"
  - "app/test/good_flows_web/controllers/api/v1/stored_change_work_fields_test.exs"
  - "app/test/good_flows_web/controllers/api/v1/stored_change_work_events_test.exs"
  - "app/test/good_flows_web/live/stored_change_work_fields_live_test.exs"
  - ".agents/skills/verify-goodflows/features/change-work-fields.md"
  - "goodflows/specs/change-tags/**"
  - "goodflows/changes/add-change-work-fields/**"
  - "goodflows/changes/archive/*-add-change-work-fields/**"
---

# Change work fields

An API client renames a stored change and sets its assignee (a member, by email), its priority, its tags and its place in the project's board order with `PATCH …/changes/<id>`, in any state, without storing a version, recording a move or touching the approval. Tags belong to the project, each with a name and one of nine colors, and are created, renamed, recolored and deleted at `/tags`. The change list filters by assignee, tag and priority and sorts by updated time, board order or priority, and the dashboard's Changes list and detail page show the fields and filter by them without editing.

## Sub-features

- `work-patch` sets one or more of `title`, `description` (null or blank clears it), `assignee`, `priority` (`none`, `low`, `medium`, `high`, `urgent`), `tags` (the full list, by name ignoring case) and `rank` (`{"before": <id>}` or `{"after": <id>}`) with `200` and the change as a read returns it; it stores no version and no move, works in `abandoned` too, and a PATCH that changes nothing records no event and keeps `updated_at`. Refusals: `404` for an unknown id, `422` on `errors.body` for `{}` or an unknown key, on `errors.priority` or `errors.rank` for a bad value, and `422` with `errors.error` `unknown_assignee`, `unknown_tag` (with `names`) or `unknown_neighbor` (the change itself or no change of the project).
- `work-tags` creates a tag (`201`, color `gray` by default), refuses a name matching another ignoring case with `409` `tag_exists` naming it, a comma or a dots-only name on `errors.name` and a color outside the nine on `errors.color` (`422`), renames and recolors it by its percent-encoded name (`200`, `409` `tag_exists` for a taken name), lists tags by name ignoring case, and deletes one (`204`), unlinking it from every change; an unknown name is `404`.
- `work-list` filters `GET …/changes` by `assignee` (a member email or `none`), `tag` (comma-separated, every one required) and `priority`, and sorts by `updated` (the default, `updated_at` newest first), `rank` or `priority` (urgent first); a cursor works only with the sort it came from. An email that is not a member, an unknown tag, priority or sort, a `status` parameter or a state outside the seven API states (`all` included) is `422` keyed by the parameter.
- `work-events` records `change_updated` with `change_id` and only the changed fields (assignee as `user_id`, rank as sent, `description` null for a `pk_` key), `tag_created`, `tag_updated` (`from_name`, `name`, `color`) and `tag_deleted`, and nothing for a no-op.
- `work-public-key` lets a `pk_` key list tags and changes, with the assignee's `email` null, and filter by `assignee=none` or `tag`; `?assignee=<email>` is `403`, and every change PATCH and tag write is `403`.
- `work-dashboard` shows each row's assignee (`#change-assignee-<id>`, `Unassigned` as `sr-only` text when none), priority (`#change-priority-<id>`), tag chips in their colors with names as escaped text (`#change-tags-<id>`) and updated time (`#change-updated-<id>`), filters by `?tag=`, `?priority=` and `?assignee=` through the filter bar (`#changes-filter`, `#add-filter-trigger`), and shows `#change-assignee`, `#change-priority` and `#change-tags` in a change's `#change-panel`.

## How to get to it (user POV)

- `PATCH $GF_URL/api/v1/projects/<slug>/changes/<id>` with any of `title`, `description`, `assignee`, `priority`, `tags`, `rank`.
- `GET`, `POST …/tags`, and `PATCH` or `DELETE …/tags/<name>`.
- `GET …/changes?assignee=&tag=&priority=&sort=`.
- In the dashboard, `/dashboard/accounts/acme-corp/projects/<slug>/changes` and a change's detail page.

## Driving it with control-goodflows

Preconditions:

- Baseline state with a private key `verify-private` and a public key `verify-public` the user created on the API keys page, as in [API keys](./api-keys.md), so assignees and answers read as the user. `PP=/api/v1/projects/verify-work`.
- `$C api work-project POST /api/v1/projects '{"slug":"verify-work"}'` (201), then `card-a`, `card-b`, `card-c` and `card-d` created in that order with `POST $PP/changes`, a second apart: each has `priority` `none`, `assignee` null and `tags` `[]`.

- **Tags.** `POST $PP/tags` with `{"name":"Backend"}` (201, `gray`), `{"name":"ui","color":"blue"}` and `{"name":"<i>x</i>","color":"red"}`. `{"name":"backend"}` is 409 `tag_exists` naming `Backend`; `{"name":"a,b"}`, `{"name":".."}` and `{"name":"z","color":"#ff0000"}` are 422. `PATCH $PP/tags/BACKEND '{"name":"api","color":"green"}'` is 200; `PATCH $PP/tags/api '{"name":"UI"}'` is 409 `tag_exists`. Create `needs review` and `PATCH "$PP/tags/needs%20review" '{"color":"pink"}'`: 200. `DELETE $PP/tags/no-such`: 404. `GET $PP/tags` lists `<i>x</i>`, `api`, `needs review`, `ui`.
- **Field edits.** `PATCH $PP/changes/card-a '{"title":"  Login  ","assignee":"USER@example.com","priority":"high","tags":["API","ui","<i>x</i>"]}'`: 200 with title `Login`, assignee `user@example.com`, priority `high`, and the three tags with their colors; `version` stays null and `GET …/card-a/transitions` holds only the creation. The same edit again is 200, and `$C db` counts no new project event. Give `card-b` `teammate@example.com`, `high` and `["api"]`, and `card-c` priority `low`. On `card-a`, `nobody@example.com` is 422 `unknown_assignee`, `["api","bakend"]` 422 `unknown_tag` with `names` `["bakend"]`, `critical` 422 on `priority`, `{}` and `{"color":"red"}` 422 on `body`, and a `rank` with both `before` and `after` 422 on `rank`. `PATCH $PP/changes/no-such` is 404.
- **Board order.** `GET "$PP/changes?sort=rank&limit=200"` lists a, b, c, d. Place `card-c` `{"rank":{"before":"card-a"}}` (c, a, b, d), then `card-a` `{"rank":{"after":"card-b"}}` (c, b, a, d); the same placement again is 200 with the same `updated_at`. `{"before":"card-a"}` on `card-a` and `{"after":"no-such"}` are 422 `unknown_neighbor`. Move `card-d` to `abandoned` and set its priority `urgent`: 200, and it stays `abandoned`.
- **List.** `?assignee=user@example.com` lists `card-a`, `?assignee=none` `card-c` and `card-d`, `?tag=api` `card-a` and `card-b`, `?priority=high&assignee=teammate@example.com` `card-b`, and `?sort=priority` `card-d`, `card-a`, `card-b`, `card-c`. After `PATCH card-c '{"title":"Card C renamed"}'`, the default order starts with `card-c`. The `next_cursor` of `?sort=rank&limit=1` answers 200 with `sort=rank` and 422 on `cursor` with `sort=priority`. `?assignee=nobody@example.com`, `?tag=no-such`, `?priority=critical`, `?sort=title`, `?status=x` and `?state=all` are 422 keyed by the parameter.
- **Events.** `DELETE $PP/tags/ui` (204): `card-a` keeps `<i>x</i>` and `api`. `GET "$PP/events?limit=200"` holds the `tag_created`s, `tag_updated` from `Backend` to `api`/`green`, `change_updated`s with only the changed fields, and `tag_deleted` `{"name":"ui"}`.
- **Public key.** With `verify-public`, the change PATCH, tag create, edit and delete are 403; `GET $PP/tags` is 200; `?tag=api` lists rows whose `assignee.email` is null; `?assignee=user@example.com` is 403 `Public (pk_) keys cannot filter by an assignee's email; …`, and `?assignee=none` is 200.
- **Dashboard.** `$C login`, open `/dashboard/accounts/acme-corp/projects/verify-work/changes?state=all` and wait for `#changes-row-card-a`. `#change-assignee-card-a` reads `user@example.com`, `#change-priority-card-a` `High`, `#change-assignee-card-c` `Unassigned`, and `#change-tags-card-a` holds `.change-tag` chips `red` `<i>x</i>` and `green` `api`, with no `i` element inside. `?tag=api&priority=high` shows only `card-a` and `card-b`, with `#filter-chip-tag` and `#filter-chip-priority`. From the bare list, click `#add-filter-trigger`, then `#add-filter-assignee`, then `$C browser find role button click --name "Unassigned"`: the URL gains `assignee=none` and only `card-c` remains (`card-d` is abandoned, outside the default `open` filter). The detail page of `card-a` shows `#change-assignee`, `#change-priority`, `#change-tags` and `#no-content`.
- **Proof.** Keep the `api/work-*` files, screenshots of the list and detail page, and ARIA snapshots of `#changes-filter` and `#change-panel`.

## Gotchas

- `state=all` is a dashboard filter; the API takes only the seven state names and answers `?state=all` with 422. Leave `state` out to list every state.
- The assignee is a member's email, matched ignoring case; for Acme Corp that is `user@example.com` or `teammate@example.com`.
- A PATCH refusal carries `errors.error` codes; a list refusal is keyed by parameter with no code.
- Tag names in a path are percent-encoded; avoid names like `<i>x</i>` in PATCH or DELETE paths.
- Rank positions are never shown. Prove an order only with `?sort=rank&limit=200`.
- `updated_at` order can tie within a second; leave a gap between edits whose order is the proof.
- The dashboard never edits fields and has no board or sort control. Filter option ids are positional, so pick options by their accessible name.
- The 500-tag limit, concurrent placements, the speed bars and unassigning a removed member are covered only by `mix test`.
