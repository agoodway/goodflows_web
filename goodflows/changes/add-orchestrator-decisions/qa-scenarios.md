---
format: qa-scenarios/2
source: intent
change: "add-orchestrator-decisions"
specs: uncommitted
review: null
scenarios:
  - id: 1
    name: "An admin names a plain member as orchestrator with default limits"
    priority: must
    covers:
      - capability: "review-policy"
        requirement: "The policy names an orchestrator and its limits"
        implied: true
      - capability: "review-policy"
        requirement: "The policy document has fixed sections"
        implied: true
      - capability: "review-policy"
        requirement: "Each section holds fixed keys"
        implied: true
      - capability: "review-policy"
        requirement: "A project without a policy uses version 0"
        implied: true
      - capability: "review-policy"
        requirement: "Any sk_ or pk_ key reads the policy"
        implied: true
  - id: 2
    name: "An owner or admin cannot act as orchestrator"
    priority: must
    covers:
      - capability: "review-policy"
        requirement: "An owner or admin cannot be the orchestrator"
        implied: true
  - id: 3
    name: "The orchestrator approves two-way changes of any size and no one-way change"
    priority: must
    covers:
      - capability: "stored-changes"
        requirement: "Only a member the approver policy allows approves a change"
        implied: true
  - id: 4
    name: "The orchestrator answers ordinary review items only"
    priority: must
    covers:
      - capability: "change-request-review"
        requirement: "Who may answer"
        implied: true
  - id: 5
    name: "Scenario set decisions follow the review limit"
    priority: must
    covers:
      - capability: "qa-scenario-sets"
        requirement: "The approver setting decides who may decide"
        implied: true
  - id: 6
    name: "A builder asks and reads the orchestrator's answer"
    priority: must
    covers:
      - capability: "orchestrator-decisions"
        requirement: "A builder posts the questions it holds"
        implied: true
      - capability: "orchestrator-decisions"
        requirement: "Questions and their answers can be read"
        implied: true
      - capability: "orchestrator-decisions"
        requirement: "A question takes one answer"
        implied: true
  - id: 7
    name: "The orchestrator cannot answer a risky or unlabeled question"
    priority: must
    covers:
      - capability: "orchestrator-decisions"
        requirement: "A question takes one answer"
        implied: true
      - capability: "orchestrator-decisions"
        requirement: "A builder posts the questions it holds"
        implied: true
  - id: 8
    name: "The orchestrator approves the merge of a two-way change"
    priority: must
    covers:
      - capability: "orchestrator-decisions"
        requirement: "The orchestrator approves a merge"
        implied: true
      - capability: "orchestrator-decisions"
        requirement: "A merge approval is read by builders and changes nothing else"
        implied: true
  - id: 9
    name: "The orchestrator cannot approve a one-way merge by default"
    priority: must
    covers:
      - capability: "orchestrator-decisions"
        requirement: "The orchestrator approves a merge"
        implied: true
  - id: 10
    name: "Access and closed change requests are refused as on the review routes"
    priority: must
    covers:
      - capability: "orchestrator-decisions"
        requirement: "Question and merge approval routes follow the review routes' access rules"
        implied: true
  - id: 11
    name: "The feed records each decision without its text"
    priority: must
    covers:
      - capability: "project-events"
        requirement: "Questions, answers and merge approvals are recorded in the project feed"
        implied: true
      - capability: "project-events"
        requirement: "Events have a fixed shape"
        implied: true
  - id: 12
    name: "The change request page shows questions and decisions"
    priority: must
    covers:
      - capability: "change-request-dashboard"
        requirement: "The detail page shows builders' questions and the orchestrator's decisions"
        implied: true
  - id: 13
    name: "The dashboard holds the orchestrator to the same limits"
    priority: must
    covers:
      - capability: "change-request-dashboard"
        requirement: "Dashboard answers follow the API's rules"
        implied: true
      - capability: "stored-changes-dashboard"
        requirement: "Dashboard writes are made as the signed-in member"
        implied: true
---

# QA: add-orchestrator-decisions

Run against the isolated server the verify-goodflows skill launches, in Acme Corp: an admin's key writes policies, a plain member's key acts as the orchestrator, and a third member's key acts as the builder.

## Scenarios

### 1. An admin names a plain member as orchestrator with default limits (Must)

1. Read the policy of a project that never wrote one.
   - Expect: `version` `0`. The effective `orchestrator` section holds the four default limits and no `user_id`.
2. With an admin's key, write a policy whose `orchestrator` section holds only the plain member's `user_id`.
   - Expect: `201`. The effective section has `approve_changes` and `merge` `two_way`, and `answer_questions` and `answer_reviews` `ordinary`, and `active_settings` lists the section's settings.
3. Write a policy with `orchestrator.merge` `ordinary`, then one with an unknown key in the section.
   - Expect: `422` each time, on `policy.orchestrator.merge` and on `policy.orchestrator`, and the version is unchanged.
4. Open the project's Review policy page.
   - Expect: it shows the orchestrator settings with the written member and the defaults.
5. Read the policy with a `pk_` key.
   - Expect: the four limits are there, and the member's `user_id` appears nowhere in the response.

### 2. An owner or admin cannot act as orchestrator (Must)

1. Write a policy naming an admin of the account, then one naming a user id that is no member of it.
   - Expect: `422` on `policy.orchestrator.user_id` each time, and no version is stored.
2. Name the plain member as orchestrator with every limit `any`, make that member an admin, and answer an open question with its key.
   - Expect: `403` with `orchestrator_forbidden`, and the question is still open.

### 3. The orchestrator approves two-way changes of any size and no one-way change (Must)

1. With the default limits, move a two-way change of size `project` to `ready_for_agent` with the orchestrator's key.
   - Expect: `200`, and the change's `approved_version` is that version.
2. Do the same with a one-way change.
   - Expect: `403` with `orchestrator_forbidden`, and the change's state and moves are unchanged.
3. Approve that one-way change with another member's key.
   - Expect: `200`.
4. Set `approve_changes` to `small_two_way` and approve another two-way change of size `project` with the orchestrator's key.
   - Expect: `403` with `orchestrator_forbidden`.

### 4. The orchestrator answers ordinary review items only (Must)

1. On a change request with a `size` item, a `sensitive_path` item and a claims `question` item, answer all three with the orchestrator's key under the default limits.
   - Expect: `201` for the `size` item. `403` with `orchestrator_forbidden` for the other two, which stay unanswered.
2. Set `answer_reviews` to `any` and approve the `sensitive_path` item again.
   - Expect: `201`.

### 5. Scenario set decisions follow the review limit (Must)

1. With the default limits, approve a change request's intent set with the orchestrator's key.
   - Expect: `201`.
2. Set `answer_reviews` to `none`, and approve another change request's intent set with the same key.
   - Expect: `403` with `orchestrator_forbidden`, and that set is not approved.
3. Approve a two-way change with the orchestrator's key, open its change request, and upload its intent set asking for the change's approval.
   - Expect: the upload reports the approval as recorded.

### 6. A builder asks and reads the orchestrator's answer (Must)

1. On a draft change request, post a question with `risk` `ordinary` and a recommendation, then post it again.
   - Expect: `201`, then `200` with the same `id`. The list holds one open question.
2. Answer it with the orchestrator's key.
   - Expect: `201`. The list shows it `answered`, with `by_orchestrator` true and the orchestrator's `user_id`.
3. Send the same answer again, then a different answer with another member's key.
   - Expect: `200`, then `409` with `already_answered`. The first answer is still stored.
4. Report a new head and read the list.
   - Expect: the question and its answer are unchanged.

### 7. The orchestrator cannot answer a risky or unlabeled question (Must)

1. Post one question with `risk` `risky` and one without `risk`.
   - Expect: `201` each time, both with `risk` `risky`.
2. Answer both with the orchestrator's key under the default limits.
   - Expect: `403` with `orchestrator_forbidden` each time, and both stay open.
3. Answer one with another member's key.
   - Expect: `201`, with `by_orchestrator` false.
4. Set `answer_questions` to `any` and answer the other with the orchestrator's key.
   - Expect: `201`, with `by_orchestrator` true.

### 8. The orchestrator approves the merge of a two-way change (Must)

1. On a change request linked to an approved two-way change, read the merge approval, post one with the orchestrator's key, and post it again.
   - Expect: `data` null, then `201`, then `200` with the same `approved_at`. The verdict is the same as before.
2. Report a new head and read the merge approval.
   - Expect: it is still there, with the orchestrator's `user_id`.
3. Post one with another member's key on a second such change request.
   - Expect: `403` with `not_orchestrator`, and its merge approval reads null.

### 9. The orchestrator cannot approve a one-way merge by default (Must)

1. Post a merge approval with the orchestrator's key on a change request linked to an approved one-way change, and on one that links no change.
   - Expect: `403` with `orchestrator_forbidden` each time, and both read null.
2. Set `merge` to `any` and post both again.
   - Expect: `201` each time.
3. Set `merge` to `none` and post the first one again.
   - Expect: `200` with the stored approval.

### 10. Access and closed change requests are refused as on the review routes (Must)

1. Read the questions and the merge approval with a `pk_` key, and with no key.
   - Expect: `403`, then `401`, with no question text in the response.
2. Close a change request that holds an open question. Post a question, an answer and a merge approval on it with keys that could otherwise do so.
   - Expect: `409` each time, and nothing new is stored. Reading its questions still returns `200`.
3. Read `/api/v1/openapi`.
   - Expect: it describes the question, answer and merge approval routes.

### 11. The feed records each decision without its text (Must)

1. Post a question, answer it and approve the merge, repeat all three requests, then read the feed with an `sk_` key.
   - Expect: exactly one `question_asked`, one `question_answered` and one `merge_approved` event for the change request, with the requesters as `actor`. None holds the question, answer or note text.
2. Register a webhook for `question_asked` and post another question.
   - Expect: the receiver gets one delivery of that event.

### 12. The change request page shows questions and decisions (Must)

1. Open the change request's page signed in as a member. Through the API, post a risky question whose text holds `<b>bold</b>`, answer an ordinary one as the orchestrator, and approve the merge as the orchestrator.
   - Expect: all three appear without a reload. The risky question is marked risky, its text shows the tags as typed, and the answer and the merge approval name the orchestrator.

### 13. The dashboard holds the orchestrator to the same limits (Must)

1. Signed in as the orchestrator, open a change request with a `sensitive_path` item and a `size` item under the default limits.
   - Expect: the `size` item offers its answers. The `sensitive_path` item offers none and says the orchestrator limit refuses it.
2. Move a one-way change to Ready for agent on its page, then a two-way one.
   - Expect: the one-way change stays where it was with an error naming the limit, and its stored `approved_version` is null. The two-way change is approved.
