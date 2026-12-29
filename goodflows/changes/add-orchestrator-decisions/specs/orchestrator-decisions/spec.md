## ADDED Requirements

### Requirement: A builder posts the questions it holds
Refs: D5, D11, D12, D13, G1
`POST /api/v1/projects/:project/change-requests/:number/questions` SHALL store a question from a JSON body with `question` (required) and optional `recommendation` and `risk`, and return `201` with it. `risk` MUST be `ordinary` or `risky`, and a question sent without it SHALL be `risky`. A null `recommendation` or `risk` SHALL count as absent. Each text MUST be 1 to 10,000 UTF-8 bytes and not blank. When the change request already has a question with the same `question` text, open or answered, the route SHALL return `200` with that question unchanged. A change request that holds 200 questions SHALL refuse another with `409` and `errors.error` `too_many_questions`. Questions SHALL stay when a new head is reported and when the change request closes and reopens.

### Requirement: Question and merge approval routes follow the review routes' access rules
Refs: D1, D11
The routes of this capability SHALL need an `sk_` key of the project's account, and answer missing or invalid keys, `pk_` and `ck_` keys, and unknown projects, change requests and questions as the review packet and answer routes do. Their bodies SHALL follow the answer route's strict JSON rules, with `422` on an unknown key or a malformed value. A write to a `merged` or `closed` change request MUST return `409` and store nothing, before its body or the orchestrator's limits are checked; reads SHALL work in every state. `/api/v1/openapi` SHALL describe the routes.

### Requirement: Questions and their answers can be read
Refs: D1, D9, G1
`GET` on the `questions` route SHALL return every question of the change request, oldest first, each with `id`, `question`, `recommendation`, `risk`, `state` (`open` or `answered`), `asked_by` (`user_id`, `key_id`), `inserted_at` and `answer`. `answer` SHALL be null while the question is open, and otherwise hold `answer`, `note`, `by_orchestrator`, `answered_by` (`user_id`, `key_id`) and `answered_at`. `by_orchestrator` SHALL say whether the answerer was the project's orchestrator when it answered.

### Requirement: A question takes one answer
Refs: D3, D4, D5, D9, D12, D13, G1, G2
`POST …/questions/:id/answer` SHALL store an answer from a JSON body with `answer` (required) and an optional `note`, where null counts as absent, each 1 to 10,000 UTF-8 bytes and not blank, and return `201` with the question. Any `sk_` key of the account may answer. On an answered question, the same member sending the same `answer` and `note` SHALL get `200` with the stored answer, and any other answer MUST get `409` with `errors.error` `already_answered`, whatever the limits say now. On an open question, when the answerer is the project's orchestrator, `orchestrator.answer_questions` of the current policy MUST allow it: `none` allows no question, `ordinary` only questions whose `risk` is `ordinary`, and `any` every question. A refused answer MUST return `403` with `errors.error` `orchestrator_forbidden` and store nothing. Of two answers sent at once, exactly one SHALL be stored.

### Requirement: The orchestrator approves a merge
Refs: D3, D4, D10, D12, G1, G2
`POST /api/v1/projects/:project/change-requests/:number/merge-approval` SHALL record the orchestrator's yes to merging the change request, from a JSON object that holds nothing or a `note` of 1 to 10,000 UTF-8 bytes that is not blank, where null counts as absent, and return `201` with `approved_by` (`user_id`, `key_id`), `approved_at` and `note`. A key of any other member, or of any member while the project has no orchestrator, MUST get `403` with `errors.error` `not_orchestrator`. When an approval is already stored, the route SHALL return `200` with it, whatever the limits say now. Otherwise `orchestrator.merge` of the current policy MUST allow it: `none` allows no change request, `two_way` only one whose linked change's approved version has `door` `two_way`, and `any` every change request; a refusal MUST return `403` with `errors.error` `orchestrator_forbidden` and store nothing.

### Requirement: A merge approval is read by builders and changes nothing else
Refs: D1, D10, G1
`GET` on the `merge-approval` route SHALL return the stored approval, or `data` null when there is none. An approval SHALL stay when a new head is reported, when the policy changes, and when the change request closes and reopens. It SHALL NOT change the verdict, and no lease or merge report SHALL need it.
