---
paths:
  - "app/lib/good_flows/orchestrator_decisions.ex"
  - "app/lib/good_flows/orchestrator_decisions/**"
  - "app/lib/good_flows/review_policies/orchestrator.ex"
  - "app/lib/good_flows_web/controllers/api/v1/question_*.ex"
  - "app/lib/good_flows_web/controllers/api/v1/merge_approval_*.ex"
  - "app/lib/good_flows_web/controllers/api/v1/orchestrator_decision_operations.ex"
  - "app/lib/good_flows_web/schemas/question*.ex"
  - "app/lib/good_flows_web/schemas/merge_approval_*.ex"
  - "app/lib/good_flows_web/schemas/decision_*.ex"
  - "app/lib/good_flows_web/live/change_request_live/show.ex"
  - "app/lib/good_flows_web/mcp/tools.ex"
  - "app/priv/repo/migrations/*_create_orchestrator_decisions.exs"
  - "app/test/good_flows/orchestrator_decisions*.exs"
  - "app/test/good_flows/review_policies/orchestrator_test.exs"
  - "app/test/good_flows_web/controllers/api/v1/orchestrator_*.exs"
  - "app/test/good_flows_web/live/*_orchestrator_live_test.exs"
  - "app/test/good_flows/mcp/mcp_orchestrator_tools_test.exs"
  - ".agents/skills/verify-goodflows/features/orchestrator-decisions.md"
  - "goodflows/specs/orchestrator-decisions/**"
  - "goodflows/changes/archive/*-add-orchestrator-decisions.md"
---

# Orchestrator decisions

A project's review policy can name one plain member as its orchestrator and limit what that member decides. Builders post the questions they hold on a change request and read the answers there. The orchestrator answers questions, approves changes, answers review items and records one merge approval per change request, each within its limit; the server refuses the rest and names the setting that refused. A member reads the questions, answers and merge approval on the change request page.

## Sub-features

- `od-policy` names the orchestrator in the policy's `orchestrator` section: `user_id`, `approve_changes` (`none`, `small_two_way`, `two_way`, `any`), `merge` (`none`, `two_way`, `any`), `answer_questions` and `answer_reviews` (`none`, `ordinary`, `any`). Unset limits read `two_way`, `two_way`, `ordinary` and `ordinary`. An owner, an admin or a user who is no member of the account gets 422 on `policy.orchestrator.user_id`. A `pk_` key reads the limits without the `user_id`.
- `od-questions` posts a question with `POST …/change-requests/<n>/questions` and `{"question","recommendation","risk"}`: 201, or 200 with the same `id` for the same `question` text. A question without `risk` is `risky`. `GET` on the route lists every question with its `state` and `answer`.
- `od-answer` answers one with `POST …/questions/<id>/answer` and `{"answer","note"}` from any `sk_` key: 201, 200 when the same member repeats it, and 409 `already_answered` for any other answer. `by_orchestrator` says whether the orchestrator gave it. Under `answer_questions` `ordinary` the orchestrator gets 403 `orchestrator_forbidden` on a risky question.
- `od-merge` records the merge approval with `POST …/change-requests/<n>/merge-approval` and `{}` or `{"note"}`: 201, then 200 with the stored one. Any other member gets 403 `not_orchestrator`. Under `merge` `two_way` the orchestrator gets 403 `orchestrator_forbidden` unless the linked change's approved version is two-way. `GET` returns it, or `data` null. The verdict does not change.
- `od-approve-change` limits the orchestrator's move of a stored change to `ready_for_agent`, in the API and on the change's page.
- `od-reviews` limits the orchestrator's answers to review items: under `answer_reviews` `ordinary` it gets 403 on `sensitive_path`, `one_way_door`, `question` and `code_review` items. Under `none` it also cannot approve or reject a scenario set.
- `od-events` records `question_asked`, `question_answered` and `merge_approved` once each in the project feed and its webhooks, without the text of a question, answer or note.
- `od-mcp` offers the same decisions to an MCP client: `list_changes`, `get_change` and `list_questions` with `mcp:read`, and `move_change`, `answer_question` and `approve_merge` with `mcp:decide`. They act as the member who signed in, under the same limits, with `key_id` null and event `channel` `mcp`.
- `od-page` shows the Builder questions panel (`#questions-panel`), with each question (`#question-<id>`) marked `Open` or `Answered` and `Risky`, its answer (`#question-<id>-answer`), and the merge approval (`#merge-approval`), updated without a reload.
- `od-page-limits` leaves a review item the limit refuses without answer actions, with `The project's orchestrator limit refuses this: orchestrator.<setting> is <value>.` Once another member answered it, the orchestrator is offered only `Unapprove` or `Withdraw choice`.

## How to get to it (user POV)

- The API routes under `$GF_URL/api/v1/projects/<slug>/change-requests/<n>/`, also in Swagger UI at `$GF_URL/api/v1/docs` under `Orchestrator decisions`. They need an `sk_` key of the account.
- The account's MCP server, signed in as the orchestrator, with the `mcp:decide` box ticked on the consent screen, as in [Account MCP server](./mcp-server.md).
- The policy: `PUT /api/v1/projects/<slug>/review-policy` with an owner's or admin's `sk_` key, and the project's Review policy page (`#setting-orchestrator-<setting>`), as in [Review policy](./review-policy.md).
- The page: sign in and open `/dashboard/accounts/acme-corp/projects/<slug>/change-requests/<n>`. The questions and the merge approval have no controls there; review items do.
- A stored change's page, `/dashboard/accounts/acme-corp/projects/<slug>/changes/<id>`, for the approving move (`#approve`, then `#move-dialog-confirm`).

## Driving it with control-goodflows

Preconditions:

- Baseline state. The admin is the teammate and the orchestrator is the plain member, whose keys `cli.env` and `member.env` hold: `ADMIN=$(. "$GF_RUN_DIR/cli.env"; echo "$GOODFLOWS_API_KEY")` and `MEMBER=$(. "$GF_RUN_DIR/member.env"; echo "$GOODFLOWS_API_KEY")`. Put `GF_API_KEY=$ADMIN` or `GF_API_KEY=$MEMBER` before each `$C api` call.
- A third member as the builder: a private key `user@example.com` creates on the [API keys](./api-keys.md) page, as `BUILDER`. The admin's key also works when the scenario does not tell the two apart.
- The orchestrator's user id: `M=$($C db "select id from users where email = 'member@example.com'")`.
- A project and a draft change request: `GF_API_KEY=$ADMIN $C api od-project POST /api/v1/projects '{"slug":"od1"}'`, then `GF_API_KEY=$BUILDER $C api od-cr POST /api/v1/projects/od1/change-requests '{"title":"Add login","source_branch":"feat/login"}'`.

- **Name the orchestrator.** Run `GF_API_KEY=$ADMIN $C api od-policy PUT /api/v1/projects/od1/review-policy '{"previous_version":0,"policy":{"format":"review-policy/1","orchestrator":{"user_id":"'$M'"}}}'`. It returns 201, and `effective.orchestrator` holds the member and the four default limits.
- **Ask.** With `BUILDER`, post `{"question":"foo or bar?","recommendation":"foo","risk":"ordinary"}` to `/api/v1/projects/od1/change-requests/1/questions`: 201, then 200 with the same `id` when sent again. Post `{"question":"Drop the column?"}`: 201 with `risk` `risky`.
- **Answer.** With `MEMBER`, post `{"answer":"foo"}` to `…/questions/<id>/answer` of the first: 201 with `by_orchestrator` true. The same call for the second is 403 `orchestrator_forbidden`. With `ADMIN` the second is 201 with `by_orchestrator` false, and another answer to the first is 409 `already_answered`.
- **Approve the merge.** With `MEMBER`, post `{}` to `…/change-requests/1/merge-approval`: 403 `orchestrator_forbidden`, because the change request links no change. With `ADMIN` it is 403 `not_orchestrator`. Write the policy again with `previous_version` `1` and `"merge":"any"` in the section, and post it with `MEMBER`: 201, then 200 with the same `approved_at`.
- **Read the page.** Run `$C login`, open the change request, and `$C browser wait '#questions-panel'`. The first question's answer reads `Answered by the orchestrator, member@example.com`, the second is marked `Risky`, and `#merge-approval` reads `Merge approved by the orchestrator, member@example.com`. Post another question through the API: it appears without a reload.
- **Limits on the page.** On a change request with a `sensitive_path` and a `size` review item (a policy with `"paths":[{"glob":"priv/**","outcome":"needs_review"}]` and `"size":{"max_changed_files":1}`, then Git facts that change `lib/a.ex` and `priv/b.sql`), run `$C login --as member` and open the page with `$C browser --as member`. The size item offers `Approve`; the sensitive path item offers nothing and says that `orchestrator.answer_reviews is ordinary`.
- **Change approval.** On the page of a stored change whose `change.md` has `door: one_way`, as the member, click `#approve`, then `#move-dialog-confirm`. An error names `orchestrator.approve_changes`, and `GET …/changes/<id>` still has `approved_version` null. A two-way change becomes `ready_for_agent`.
- **Decide over MCP.** Get a token with `mcp:decide` as `member@example.com` and define `mcp`, as in [Account MCP server](./mcp-server.md) with `$C browser --as member`. On a change request with an open ordinary and an open risky question, `mcp od-lq tools/call '{"name":"list_questions","arguments":{"project":"od1","number":<n>,"state":"open"}}' list_questions` returns both. `answer_question` with `question_id` and `answer` returns the ordinary one answered, with `by_orchestrator` true and `answered_by.key_id` null; another answer is `isError` with `already_answered: …`, and the risky one is `isError` with `orchestrator_forbidden: …`. With `"merge":"any"` in the policy, `approve_merge` twice returns the same `approved_at`. The feed's `question_answered` and `merge_approved` events have `actor.channel` `mcp`.
- **Feed.** `GET /api/v1/projects/od1/events?change_request=1&wait=0` holds one `question_asked` per question, one `question_answered` per answer and one `merge_approved`, and none of the texts above.
- **Proof.** Keep the `api/` files, a screenshot and an ARIA snapshot of `#questions-panel` and `#merge-approval`, and `$C db "select question, risk, answer, by_orchestrator from change_request_questions order by inserted_at" orchestrator-decisions/db-questions.txt`.

## Gotchas

- `$C role admin` makes the plain member an admin in the run's database. The policy still names them, and every decision the limits cover is then refused with 403 `orchestrator_forbidden`, whatever the limits say. Run `$C role member` afterwards.
- The limits bind the member, not the key: a second key of `member@example.com`, or their dashboard session, gets the same refusals.
- A tighter limit refuses new decisions only. A stored answer or merge approval stays, and repeating it still returns 200.
- A `merged` or `closed` change request refuses every write with 409, before the body or the limits are read. Reads still work.
- A question's text is its identity on the change request: posting the same text with another `risk` or `recommendation` returns the stored question unchanged.
- `Unapprove` takes back a review item's answer only. A question's answer and a merge approval cannot be withdrawn.
- CSS uppercases the badges, so compare `Open`, `Answered` and `Risky` without case.
