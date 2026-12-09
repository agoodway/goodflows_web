---
paths:
  - "app/lib/good_flows_web/live/stored_change_live/**"
  - "app/lib/good_flows_web/components/stored_change_components.ex"
  - "app/lib/good_flows_web/scenario_markdown.ex"
  - "app/lib/good_flows_web/live/change_request_live/show.ex"
  - "app/lib/good_flows_web/live/project_live/show.ex"
  - "app/assets/css/app.css"
  - "app/test/good_flows_web/live/stored_change_live_test.exs"
  - "app/test/good_flows_web/live/change_request_live_test.exs"
  - "app/test/good_flows_web/live/project_live/show_test.exs"
  - "app/test/good_flows_web/scenario_markdown_test.exs"
  - ".agents/skills/verify-goodflows/features/stored-changes-dashboard.md"
  - "goodflows/specs/stored-changes-dashboard/**"
  - "goodflows/changes/add-stored-changes-dashboard/**"
  - "goodflows/changes/archive/*-add-stored-changes-dashboard/**"
  - "goodflows/changes/add-change-states/**"
  - "goodflows/changes/archive/*-add-change-states/**"
---

# Stored changes dashboard

Any member of an account reads the goodflows changes stored under one of its projects in the dashboard: a Changes list per project filtered by state, a detail page for each change with its title, state and standing approval, and for each of its versions a History panel and line diffs against the version before, a Changes card on the project overview, and a link from a change request page to the change it builds. The pages only read; creates, pushes, moves and deletes happen through the [Stored changes API](./stored-changes-api.md), and open pages update within about 2 seconds of one.

## Sub-features

- `changes-page-list` lists the project's changes, most recently updated first (a push, a move or a field edit updates a change; see [Change work fields](./change-work-fields.md) for the other sorts), filtered by `?state=open` (the default, and what an unknown value falls back to: `backlog` through `in_review`), `done`, `abandoned` or `all`, 50 rows at a time with `#load-more`. Each row shows the id with its title (`#change-title-<id>`, shown as text), its state (`#change-state-<id>`), size, door, capabilities, version or `No content yet`, push time and its linked change requests with their states.
- `changes-page-empty` shows `#changes-empty` (`No changes stored yet`, explaining creating a change with `POST /changes` and pushing its files to `POST /changes/<id>/versions`) for a project with no stored change, and `#changes-filter-empty` naming the filter with a `#empty-show-all` button when only the filter is empty.
- `changes-page-detail` opens a change with the Change panel (`#change-panel`: `#change-title`, `#change-state`, and `#change-approval` with `#change-approval-version`, the member who moved it to Ready for agent in `#change-approval-mover` and `#change-approval-at`, or `#no-approval` reading `No approval stands`), then its latest version, or `?version=N`, with the version panel (version, `#change-version-archived`, `#change-version-approved`, size, door, capabilities, `depends_on` links for stored ids, commit, branch, dirty, pusher, push time), the linked change requests or `#no-change-requests`, and the files with `change.md` expanded and the others collapsed. A change with no version shows `#no-content` and no version, files or History panels. File text renders only as sanitized Markdown, front matter as a code block. An unknown project redirects to Projects, and an unknown change or a bad version to the Changes list, each with a not-found flash.
- `changes-page-history` lists the versions newest first in `#history`, 50 at a time with `#history-load-more`, marks the archived version (`[data-role=archived]`), the approved one (`[data-role=approved]`), the latest and the viewed one, and opens an earlier one at `?version=N` with `#not-latest-notice` linking to the latest.
- `changes-page-diff` lists in `#version-changes` each file added, removed or changed against the version before, with a keyboard-focusable line diff region for a changed file, or a `[data-role=no-diff]` reason when a file is too large or the diff too long.
- `changes-page-live` refreshes the open list and detail pages on a create, push or move, keeping the filter, loaded rows and expanded files, leaves a `?version=N` page on its version, and redirects a page whose change was deleted, or deleted and created again, to the list with a flash.
- `changes-overview-card` shows `#changes-card` on the project overview: counts of changes in Backlog, Ready for human and Ready for agent (`#changes-count-backlog`, `#changes-count-ready_for_human`, `#changes-count-ready_for_agent`), the 5 latest of them with title, state and version or `No content yet`, `#changes-link` to the list, the create-and-push empty state for a project with no change, and `#no-active-changes` when none is in those states.
- `changes-cr-link` links a change request page's change id to its stored change (`#change-id-link`), or shows it as plain text (`#change-id-tag`) when no change with that id is stored in the project.

## How to get to it (user POV)

- On a project's overview (`/dashboard/accounts/<account-slug>/projects/<slug>`), the `Changes` card and its `All changes` link.
- Open `/dashboard/accounts/<account-slug>/projects/<slug>/changes` directly, with `?state=done`, `?state=abandoned` or `?state=all`. The breadcrumb reads `Dashboard / Projects / <slug> / Changes`.
- Choose a change id in the list or the card, or open `…/changes/<change-id>` and `…/changes/<change-id>?version=<n>`.
- On a change request page, the change id under `Change`.

## Driving it with control-goodflows

Preconditions:

- Baseline state and `$C login` succeeded. An Acme Corp private key created on the API keys page, as in [API keys](./api-keys.md), exported as `GF_API_KEY`.
- A project `web` created with that key: `$C api changes-web POST /api/v1/projects '{"slug":"web"}'` returns 201. Every change below is created with `POST /api/v1/projects/web/changes` `{"id","title"}`, pushed with `POST …/changes/<id>/versions` and `base_version`, and moved with `POST …/changes/<id>/state`, as in [Stored changes API](./stored-changes-api.md).
- `ACCOUNT` holds Acme Corp's id, read from the URL `/dashboard` redirects to, and `P="$GF_URL/dashboard/accounts/$ACCOUNT/projects/web"`.

- **Empty list.** Run `$C browser open "$P/changes"` and `$C browser wait '#changes-empty'`. It reads `No changes stored yet`, names `POST /changes` and `POST /changes/<id>/versions`, and names no goodflows release. The overview `$P` shows `#changes-card-empty`.
- **List and filter.** Create `a` and push it, create `b` and push it, create `c` with the title `<b>bold</b>` and push nothing, a second apart, then move `a` to `abandoned`. Open `$P/changes`: the `#changes` rows are `c` then `b`, `#change-title-c` reads the literal `<b>bold</b>` with no `b` element, and `c`'s version reads `No content yet`. Open `?state=abandoned` (only `a`), `?state=done` (`#changes-filter-empty` with `#empty-show-all`), `?state=all` (`c`, `b`, `a`) and `?state=bogus` (`c`, `b`, with Open selected in `#changes-filter`).
- **Linked change requests.** A change request opens only for an approved change, so push `b` again with a `qa-scenarios.md` that passes `goodflows change validate` and move it to `ready_for_agent` with that version. Then open a change request with `change_id` `b` (`$C api changes-cr POST /api/v1/projects/web/change-requests '{"title":"B","source_branch":"feat/b","change_id":"b"}'`): `b` becomes `in_progress`. The list row shows `#change-b-cr-<n>` with its state; clicking it opens that change request's page.
- **Change id link.** On that change request page, `#change-id-link` goes to `$P/changes/b`. Opening a change request with a `change_id` the project never stored answers 404 `change_not_found`, so only a change request opened before that rule shows `#change-id-tag` and no link; `mix test` covers that page.
- **Detail.** Create `add-login` and push it with `size: small`, `door: two_way`, `capabilities: [auth]`, `depends_on: [b, add-ghost]`, a `qa-scenarios.md` and a `specs/auth/spec.md`. Open `$P/changes/add-login`: `#change-title` and `#change-state` (`Backlog`) are shown, `#no-approval` reads `No approval stands`, `#change-version` is 1, `#depends-on-b` is a link and `#depends-on-add-ghost` is not, `#no-change-requests` is shown, `change.md` is expanded with its front matter in a code block, and `$C browser click '#files li[data-path="qa-scenarios.md"] button'` expands that file. Open `$P/changes/c`: `#no-content` is shown and `#version-panel`, `#files-panel` and `#history-panel` are not.
- **Approval.** Move `add-login` to `ready_for_agent` with `"version": 1`. Within 2 seconds `#change-state` reads `Ready for agent`, `#change-approval-version` reads 1, `#change-approval-mover` names the key's member and `#change-approval-at` the time, `#change-version-approved` reads `Yes`, and `#history-1` has `[data-role=approved]`.
- **Sanitizing.** Push a version whose `change.md` body holds `<script>alert(1)</script>`, `<img src=x onerror=alert(1)>` and `[x](javascript:alert(1))`. `$C browser eval` finds no `script` or `img` element and no `onerror` inside `#files`, and no `a[href^="javascript:"]` on the page.
- **History and diff.** Push a version that edits one line of `change.md`, removes `specs/auth/spec.md` and adds `verification.md`. `#history` lists the versions newest first with `Latest` and `Viewed` on the newest. `#version-changes` has `li[data-change=changed]` for `change.md` with a `[data-role=line-diff]` region, `li[data-change=removed]` and `li[data-change=added]`. Click `Version 1` in `#history`: the URL has `?version=1`, `#not-latest-notice` links to the latest, and every file of version 1 is listed as added. `?version=99` and `?version=abc` redirect to `$P/changes` with a not-found flash in `#flash-error`.
- **Live update.** With `$P/changes?state=all` and `$P/changes/add-login` (a file expanded) open, push a new version of `add-login`. Within 2 seconds and without a reload the list shows the new push time with All still selected, and the detail page shows the new `#change-version` with the file still expanded. Create and delete an unlinked change while its page is open: the page lands on `$P/changes` and `#flash-error` reads `Change <id> was deleted from project web. …`. Do the same, but create the id again right after the delete: the page redirects the same way.
- **Overview card.** Open `$P`. `#changes-count-backlog`, `#changes-count-ready_for_human` and `#changes-count-ready_for_agent` match the API's counts of each state, `#active-changes` lists at most 5 changes in those states with titles, and `#changes-link` opens the list. With every change abandoned, `#no-active-changes` reads `No change waits to be built: …`.
- **Proof.** Keep a screenshot and an ARIA snapshot (`$C browser snapshot -s '#changes'`, `'#change-panel'`, `'#history-panel'`, `'#version-changes-panel'`, `'#changes-card'`) for each step, and the `api/changes-*` creates, pushes and moves.

## Gotchas

- The pages never write. To change what they show, create, push, move or delete through the API with a private key; a public key cannot.
- A push needs a created change and the latest `base_version` (0 for a change with no version); a stale base is 409 and stores nothing.
- List order is by latest push time, or creation time for a change with no version, so actions in the same second can tie. Leave a second between them when order is the proof.
- A change with no version cannot move to Ready for human, and an abandoned or archived change refuses ordinary pushes (409). Use a new id for each scenario that needs a fresh change.
- A push to a change in Ready for agent moves it back to Ready for human and clears the approval; approve after the last push a step needs.
- A change that a change request links cannot be deleted, so the deleted-while-open redirect needs a change no change request links.
- Change request numbers are assigned by the server per project, so read them from the response instead of assuming a number.
- `#files` row ids are the base64url of the path; select a file by `li[data-path="<path>"]` instead.
- The Globex member role in the seed is `member`, so use Globex Industries' `globex-api` project for a member's view; Acme Corp has the seeded user as owner.
- Line diffs are omitted with a `[data-role=no-diff]` reason when either version is over the render limit or the diff is too long, and the comparison loads after the page (`#version-changes-pending`), so wait for `#version-changes li` before reading it.
