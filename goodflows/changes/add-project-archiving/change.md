---
format: goodflows-change/2
id: add-project-archiving
size: project
door: one_way
capabilities: [projects, public-pages, merge-coordination, project-overview]
depends_on: []
goals:
  - {id: G1, text: "An owner or admin archives a project that can't be deleted, which hides it from every project list and makes it read-only"}
  - {id: G2, text: "Unarchiving a project brings it back exactly as it was"}
  - {id: G3, text: "People can find an archived project in order to read it or unarchive it"}
non_goals:
  - {id: N1, text: "Feed events or webhook deliveries for archiving and unarchiving"}
  - {id: N2, text: "Changes to the goodflows CLI"}
  - {id: N3, text: "Refusing a write that loaded the project before the archive committed"}
  - {id: N4, text: "Changing which projects can be deleted"}
anti_goals:
  - {id: A1, text: "Archiving or unarchiving deletes or changes any data the project holds"}
  - {id: A2, text: "An archived public project's pages stay reachable anonymously"}
decisions:
  - id: D1
    question: Who may archive and unarchive a project?
    answer: Owners and admins of the account, on the API and the dashboard. Public keys and plain members get 403 and change nothing, the same rule as create, update and delete
    by: user
    why: "Accepted recommendation: archiving retires a project, which is the same authority as deleting it"
    rejected: [any member, owners only]
  - id: D2
    question: How do API clients archive and unarchive?
    answer: "POST /api/v1/projects/:project/archive and POST /api/v1/projects/:project/unarchive. Archiving an archived project, or unarchiving an active one, answers 200 and changes nothing"
    by: user
    why: "Accepted recommendation: action routes keep PATCH as the plain metadata edit, match the change request /close and /reopen routes, and are safe to retry"
    rejected: ["PATCH with {\"archived\": true}"]
  - id: D3
    question: Which field do project responses gain?
    answer: "archived_at only: the time the project was archived, or null while it is active"
    by: user
    why: "Accepted recommendation: one field says both whether and when, so the two can never disagree"
    rejected: [an archived boolean as well as archived_at]
  - id: D4
    question: What does a refused write to an archived project answer?
    answer: "409 with error code project_archived and a message saying an owner or admin must unarchive the project first"
    by: user
    why: "Accepted recommendation: the key is allowed to write; the project's state is what conflicts, and 403 would tell the client its key is wrong"
    rejected: ["403"]
  - id: D5
    question: Where do archived projects appear?
    answer: "Nowhere by default: GET /api/v1/projects, MCP list_projects, the dashboard Projects page and the breadcrumb project switcher leave them out. The dashboard Projects page has an Archived view listing them, and GET /api/v1/projects?archived=true lists only archived projects. MCP lists only active projects"
    by: user
    why: "Accepted recommendation: hiding is the point, and the Archived view and the filter are how people find a project to unarchive"
    rejected: [an MCP filter for archived projects]
  - id: D6
    question: Can an archived project still be opened by its URL?
    answer: "Yes. Every read keeps working on the dashboard, the API, MCP and the CLI. Dashboard pages of an archived project show an Archived banner and hide their write controls"
    by: user
    why: "Accepted recommendation: history stays reachable without unarchiving"
    rejected: [answer 404 for an archived project]
  - id: D7
    question: What do public pages do for an archived public project?
    answer: "It drops off /p/:account, and its project, release, feed and download URLs answer the uniform 404 a private project gets. It keeps visibility public, so unarchiving brings its pages back"
    by: user
    why: "Accepted recommendation: an archived project is retired, and keeping visibility means unarchiving needs no second step"
    rejected: [keep public pages live, set visibility to private on archive]
  - id: D8
    question: Which writes does an archived project refuse?
    answer: "Every write to the project or anything under it, deletes inside it included, except archive, unarchive and deleting the project itself"
    by: user
    why: "Accepted recommendation: archived means read-only, one rule with no list to keep in step, and allowing deletes inside would let someone empty an archived project to make it deletable"
    rejected: [allow deletes inside an archived project]
  - id: D9
    question: Does background work stop on an archived project?
    answer: "No. Sweeps that expire data, merge lease expiry and deliveries of webhooks already queued keep running as they do for any project. The merge queue is the one exception: it does not advance while the project is archived (D23)"
    by: user
    why: "Accepted recommendation: they only expire or finish work, and an archived project gets no new events from writes because nothing writes to it"
    rejected: [pause background work while archived]
  - id: D10
    question: Can an archived project be deleted?
    answer: "Yes, under the delete rule as it is: 204 when it holds no blocking content, 409 with the blocker otherwise. Archived or not makes no difference"
    by: user
    why: "Accepted recommendation: the delete rule stays one rule"
    rejected: [refuse deleting an archived project]
  - id: D11
    question: Do archive and unarchive add project feed events?
    answer: "No. Neither adds an event to the project feed, so no webhook is called"
    by: user
    why: "Accepted recommendation: the feed has no project lifecycle events today, and adding the first is its own change"
    rejected: [project.archived and project.unarchived events]
  - id: D12
    question: Where are the dashboard's Archive and Unarchive buttons?
    answer: "Archive is on the project's Settings page, behind a confirmation dialog that says what archiving does. Unarchive is on each row of the Projects page's Archived view. A Projects page row keeps only Edit and Delete"
    by: user
    why: "Accepted recommendation: archiving is rare and deliberate, so it belongs with the project's other settings"
    rejected: [an Archive button on each Projects page row]
  - id: D13
    question: Does a refused dashboard delete point to archiving?
    answer: "Yes. When deleting from the Projects page fails because the project still has content, the error offers Archive instead"
    by: user
    why: "Accepted recommendation: that is the moment people need the option"
    rejected: []
  - id: D14
    question: Does a dashboard page that is already open update when someone else archives the project?
    answer: "No. Its next write is refused with a flash saying the project is archived, and the banner shows on the next load"
    by: user
    why: "Accepted recommendation: a live update needs a new broadcast on every project page for a rare event"
    rejected: [live update of open pages]
  - id: D15
    question: Is a write that loaded the project just before the archive committed allowed to land?
    answer: "Yes, as non-goal N3: the check runs where the project is loaded, so such a write can land after the archive"
    by: user
    why: "Accepted recommendation: archiving retires a project and is not a security boundary, and closing the race means a lock in every write path"
    rejected: [re-check the project inside each write's transaction]
  - id: D16
    question: Is the cost of the archive check pinned as a requirement?
    answer: "No. It is left to the builder, with the constraint that an API write route or MCP write tool makes no extra database round trip for the check"
    by: user
    why: "Accepted recommendation: the project row is already loaded on every API write route and MCP tool, so the constraint is easy to meet and needs no measured target."
    rejected: [a requirement with a latency target]
  - id: D17
    question: Does a cache lookup by a cache (ck_) key work on an archived project?
    answer: "Yes. A lookup is a read, so CI can still restore caches from an archived project, while reserving, committing and deleting cache entries are refused"
    by: agent
    why: "It follows D6 and D8: a lookup only refreshes the entry's access time, which is not a write the project refuses"
    rejected: [refuse every cache route]
  - id: D18
    question: Can a new project take an archived project's slug?
    answer: "No. The slug stays taken, so creating it answers 422 with an error on slug as for any duplicate"
    by: agent
    why: "Unarchiving must bring the project back under its own slug, and slugs are the public name with no rename"
    rejected: [free the slug while archived]
  - id: D20
    question: How do existing projects get the archived state?
    answer: "archived_at is a new nullable column, and every existing project starts active with null. No backfill. A rollback keeps the column, since deploys do not roll migrations back, so the old code treats archived projects as active, and public ones are reachable, until the next roll-forward archives them again with nothing lost"
    by: agent
    why: "Old code ignores the column during a rolling deploy. Undoing archives during a rollback window is a short, visible lapse that loses no data, and preventing it would need the old code to know about the column"
    rejected: [a rollback-safe guard in the old code]
  - id: D21
    question: What does the archived list filter accept?
    answer: "archived=true lists only archived projects, archived=false or no parameter lists only active ones, and any other value answers 422 naming archived"
    by: agent
    why: "A value the server cannot read must not silently fall back to one of the two lists"
    rejected: [ignore unknown values]
  - id: D22
    question: Do plain members see the Archived view?
    answer: "Yes, read-only, with no Unarchive button, as they see the Projects list"
    by: agent
    why: "Every member can already list projects, and D6 keeps reads open"
    rejected: []
  - id: D23
    question: What does the merge queue do while its project is archived?
    answer: "It stands still. Nothing promotes or removes an archived project's queue entries: not the sweep, not the advance after a lease expires, and not a verdict recompute. A held lease still expires on its timer and its lease_expired event is still recorded. On unarchive, an entry that was ready gets a fresh claim window starting then, so the change request next in line keeps its turn"
    by: agent
    why: "Without this, the first lease expiry after archiving promotes a change request that can't take the lease, removes it after the promotion window, and repeats until the queue is empty, sending events and webhooks and breaking G2 and A1"
    rejected: [let the queue drain, empty the queue on archive]
  - id: D29
    question: Where does the project_archived refusal sit among a request's other checks?
    answer: "After authentication and the key, role and cache scope checks, before any lookup of a resource under the project and any check of the request body. A check made inside a write, such as the scenarios approver policy, comes after it"
    by: agent
    why: "A key that may not write at all still learns that first, and one fixed place makes the every-route test possible"
    rejected: [after resource lookup and body validation]
  - id: D30
    question: Do verdict recomputes run on an archived project?
    answer: "No. A verdict recompute, from lease expiry, a queued job or the release recompute command, skips an archived project's change requests, so it records no event and moves no stored change. Unarchiving recomputes the verdicts of the project's open change requests"
    by: agent
    why: "A recompute records events and can move stored changes, which A1 and D9 rule out while archived, and the recompute on unarchive catches up what was skipped"
    rejected: [let recomputes run]
  - id: D31
    question: What is public_url for an archived public project?
    answer: "null while it is archived, since its /p URL answers 404, and the /p URL again once it is unarchived"
    by: agent
    why: "The API, MCP and Settings must not advertise a dead link, and the field already means where the public page is"
    rejected: [keep the /p URL]
  - id: D32
    question: Do archiving and unarchiving change updated_at?
    answer: "Yes, each sets updated_at; a repeat that changes nothing leaves it alone"
    by: agent
    why: "A Project settings form left open across an archive then gets a stale conflict instead of saving over a state it never saw"
    rejected: [leave updated_at alone]
  - id: D33
    question: Can credentials be revoked while a project is archived?
    answer: "Yes. Deleting a cache key, deleting a webhook and rotating a webhook secret are accepted on an archived project, as exceptions to D8"
    by: user
    why: "Accepted recommendation: ck_ keys still read caches and webhooks still receive deliveries while archived, so revoking a leaked credential must not need an unarchive that reopens every write. None of them blocks deleting the project, so they do not open the path D8 closes"
    rejected: [refuse them under D8]
  - id: D34
    question: Can work started before the archive be finished while archived?
    answer: "No. Reporting a deployment's status and reporting a merge are refused like every other write. A deployment stays in_progress, and a merge is reported after unarchiving, where it is recorded as merged without a lease"
    by: user
    why: "Accepted recommendation: archiving is for projects nobody works on, and unarchiving finishes such work"
    rejected: [accept deployment status and merge reports while archived]
  - id: D24
    question: Does POST /changes/validate, which stores nothing, answer on an archived project?
    answer: "No. It answers 409 project_archived like every other POST under the project"
    by: agent
    why: "It keeps D8 to one rule with no exception, and validating a change for a project nobody may push to has no use"
    rejected: [treat it as a read]
  - id: D26
    question: How does the dashboard delete an archived project?
    answer: "Each row of the Archived view shows owners and admins a Delete button next to Unarchive, with the same confirmation dialog and delete rule as the Projects page"
    by: agent
    why: "D10 keeps deleting an archived project possible, and archived projects appear nowhere else in the dashboard"
    rejected: [API-only delete for archived projects]
  - id: D27
    question: Which server version bump does this change take?
    answer: "A minor bump, with minimum_cli_version unchanged"
    by: agent
    why: "No existing project is archived, so released CLIs get the same answers until someone archives one, and a 409 on an archived project is a state conflict like the ones clients already handle"
    rejected: [a major bump]
  - id: D35
    question: Does a refused delete of an archived project offer to archive it?
    answer: "No. Only a refused delete of an active project offers Archive. Deleting an archived project from the Archived view shows the same error without the offer"
    by: agent
    why: "Found while building: the Archived view's Delete button reaches the same delete as the Projects page, and an archived project can't be archived again, so the offer would do nothing"
    rejected: [offer Archive on an archived project]
  - id: D36
    question: How does an archived project's merge queue handle a turn's claim window and an archive or unarchive that races the sweep?
    answer: "A ready entry whose claim window was open at the archive stays listed as ready with its old claim_by while archived, and unarchiving gives it a new five-minute window in the same transaction that clears archived_at, recording no new merge_queue_ready event. A ready entry whose window had already passed at the archive is removed as claim_expired once the project is unarchived. Archive and unarchive take a per-project lock that every queue advance holds while it runs, so an advance in progress at the archive finishes first and one after it changes nothing. Unarchiving advances the project's queues at once instead of waiting for the sweep"
    by: agent
    why: "Found while building: the queue hides a ready entry once claim_by passes and the sweep removes it, so without these rules an unarchive followed by a sweep before the new window was written would remove the entry the unarchive meant to keep, an advance that started just before the archive could still promote or remove, and a turn already missed before the archive would get a second turn"
    rejected: [keep the rest of the old window on unarchive, record merge_queue_ready again on unarchive, renew every ready entry on unarchive]
  - id: D37
    question: Does Project settings show the copyable /p URL of an archived public project?
    answer: "No. Settings shows the /p/:account/:project URL only while the project is public and not archived, and shows it again once the project is unarchived"
    by: agent
    why: "Found while building: an archived public project's /p URL answers 404 (D7), and D31 already makes public_url null while archived, so Settings would offer a link that leads nowhere"
    rejected: [show the /p URL while archived]
  - id: D38
    question: What does unarchive answer when its catch-up recompute job can't be queued?
    answer: "It changes nothing, so the project stays archived, and it responds 503 with a retry-after header and a message naming the project, saying it is still archived and to retry. The OpenAPI document describes that answer"
    by: user
    why: "Accepted recommendation: a committed unarchive whose catch-up was lost would leave stale verdicts with no way to retry, while a refused unarchive is safe to repeat"
    rejected: [commit the unarchive and leave the recompute to a retried job]
  - id: D39
    question: Does D11's no-event rule cover the catch-up work that runs on unarchive?
    answer: "No. D11 rules out a dedicated archive or unarchive event only. The verdict recompute and the merge queue advance that run on unarchive record their usual events, such as verdict_changed and merge_queue_ready, and webhooks receive them"
    by: user
    why: "Accepted recommendation: those events describe real changes to verdicts and queues, which subscribers need to see"
    rejected: [suppress the catch-up events]
  - id: D40
    question: On an archived project, does a request whose body does not parse get 409 or the parse error?
    answer: "It depends on where the route reads its body. On routes the server parses before routing, a body that does not parse answers 400 and an unparsed content type answers 415 before the archived check. A route that reads its own body after loading the project answers the archived 409 first. Every other check of the body comes after the archived check"
    by: user
    why: "The person chose to narrow the requirement after learning that about 40 routes (tags, change requests, webhooks, deployments, test reports, workflow runs, the review policy and others) read their body late on purpose, so that large uploads are read only after the caller is let in. Either answer refuses the request and writes nothing"
    rejected: [answer 409 before parsing the body, make every route read its body before the archived check]
  - id: D41
    question: Does the project overview link to an archived public project's public page?
    answer: "No. The overview shows the public page link only while the project is public and not archived"
    by: user
    why: "Accepted recommendation: the public page answers 404 while the project is archived (D7), so the link would lead nowhere"
    rejected: [keep the link while archived]
left_to_builder:
  - "Names, file layout and how the check is wired into each write path, as long as an API write route or MCP write tool makes no extra database round trip for it (D16)"
  - "How the dashboard hides write controls on an archived project's pages, and the banner's look and wording"
  - "How the Archived view is reached from the Projects page, such as a tab or a filter link, and its order and columns, as long as each row links to the project's overview"
  - "Wording of the confirmation dialog, flashes and error messages, as long as each names the project and says what to do next, such as asking an owner or admin to unarchive it"
  - "How each requirement is tested, as long as breaking the behavior of any Must scenario fails an automated test, including a test that sends a request to every project write route of an archived project and expects 409 project_archived, and a test that calls every MCP write tool on an archived project and expects its refusal, so a new route or tool that skips the check fails"
links:
  threads: ["https://ampcode.com/threads/T-49e99c39-52d3-4adf-9e20-4aec73785b24"]
---

## Why

A project that has ever been used can't be deleted: any recipe, test report, workflow run, change request, verify run, stored change, release or deployment blocks it. Such a project stays in every project list and keeps taking writes from CI, agents and keys long after the team has stopped using it, and if it is public its pages stay online. Owners need a way to retire it without losing its history, and to bring it back if they were wrong.

## Context

Projects live in the `projects` capability. `GoodFlows.Projects.delete_project/2` refuses a project with blocking content, and the dashboard Projects page shows that refusal as an error. Projects are listed in four places: the Projects page, the breadcrumb project switcher, `GET /api/v1/projects` and the MCP `list_projects` tool. The public pages under `/p/:account` find public projects in `GoodFlows.PublicProjects`.

Every API route under `/api/v1/projects/:project` loads the project through `GoodFlowsWeb.Plugs.LoadProject`, and some role checks run after it: the project controller's owner-or-admin check, the review policy's, and `RequireCacheAccess`, which refuses `pk_` keys and other projects' `ck_` keys. The project write routes run in five groups: the `sk_` write scopes, cache reserve and commit (which also take `ck_` keys), cache entry deletes, deployment start (its own `DeploymentStart` pipeline) and the five MCP write tools (`answer_review_item`, `complete_review_task`, `ready_change_request`, `close_change_request`, `reopen_change_request`). The `sk_` scopes also hold `GET` routes that are reads, such as the review packet, its tasks, the cache list, cache keys and the merge queue. Dashboard pages load the project with `Projects.get_project/2` at mount and write through their own events.

The merge lease expiry job also runs the merge queue sweep, which promotes the next queued change request when a lease ends and removes a promoted one that does not take the lease in time.

No open change lists `projects` or `public-pages`, but two add project writes this change's refusal must also cover: `add-review-policy-mcp-tools` adds the MCP write tool `set_review_policy`, and `add-orchestrator-decisions` adds change request question, answer and merge approval routes.

This change lands on its own and waits for neither. Whichever of them lands second adds the archive refusal to the new writes, and the every-route and every-tool tests fail until it does.

Released CLIs show their generic message for an unknown 409, so a CI run with `--require-reporting` fails on an archived project; N2 leaves a friendlier message to a later CLI change.

## Approaches

- **Check where the project is loaded (picked).** Few places to change, and the race in N3 stays open.
- **Check inside each write function.** Each context re-reads or locks the project row in its write transaction. It closes the race but touches about 15 modules, and every future write must remember the check.
- **Have the database refuse.** A trigger on each child table rejects writes under an archived project. Nothing gets past it, but it means triggers on about 20 tables, translating their errors back into `409`, and it would also stop background work that should keep running.
