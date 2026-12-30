---
format: goodflows-change/2
id: add-orchestrator-decisions
size: project
door: one_way
capabilities: [orchestrator-decisions, review-policy, stored-changes, change-request-review, qa-scenario-sets, project-events, change-request-dashboard, stored-changes-dashboard]
depends_on: [add-merge-queue]
links:
  threads: ["https://ampcode.com/threads/T-59291b58-480b-4cc5-84ea-bf0e70135bb9"]
goals:
  - {id: G1, text: "An orchestrator such as Grok Bot makes decisions for a builder, and the builder reads them from the server whichever kind of cloud agent it is"}
  - {id: G2, text: "Each project sets what the server refuses from its orchestrator"}
non_goals:
  - {id: N1, text: "Checking that a change's two-way label is right, or guarding who changes it"}
  - {id: N2, text: "Requiring the orchestrator and the builder to use different members"}
  - {id: N3, text: "Ending a merge approval on a new push or a tighter limit, or withdrawing one"}
  - {id: N4, text: "Replacing an answer, or a separate server rule for a person overruling the orchestrator"}
  - {id: N5, text: "Stopping a client from merging on the Git host without a merge approval"}
  - {id: N6, text: "MCP tools for questions and merge approvals, and dashboard controls for them"}
  - {id: N7, text: "The CLI commands and skill rules that use these routes, which are a later change in agoodway/goodflows"}
anti_goals:
  - {id: A1, text: "An orchestrator loosening its own limits"}
decisions:
  - id: D1
    question: Where do an orchestrator's decisions live?
    answer: On the goodflows server, recorded by the orchestrator's own member, where builders read them.
    by: user
    why: "Accepted recommendation: it works the same for Amp and Grok Build builders."
    rejected: [builders check which Amp account sent a message]
  - id: D2
    question: Where are the orchestrator and its limits set?
    answer: In a new section of the project's review policy. A project that names no orchestrator behaves as it does today.
    by: user
    why: "tbrewer asked that the server's refusals be configurable, then accepted the recommendation: the policy is versioned and only owners and admins write it."
    rejected: [fixed limits]
  - id: D3
    question: What are the limits and their defaults?
    answer: Approving changes is none, small two-way, any two-way or any, by default any two-way. Merging is none, two-way or any, by default two-way. Answering builders' questions, and answering review items and scenario sets, are each none, ordinary or any, by default ordinary.
    by: user
    why: "Accepted recommendation, except the approval default, which tbrewer set: \"approve change default should be any two-way\"."
    rejected: [approve only small two-way changes by default]
  - id: D4
    question: May a project let the orchestrator decide everything?
    answer: Yes, when an owner or admin sets a limit to any.
    by: user
    why: "Accepted recommendation: the project owns the risk, and the default stays narrower."
    rejected: [risky calls always stay with people]
  - id: D5
    question: What counts as risky?
    answer: Public APIs and commands, stored data, security, and files the policy marks as sensitive. A builder labels its own questions, and an unlabeled question is risky.
    by: user
    why: "Accepted recommendation: these are the calls a wrong guess makes hard to undo."
    rejected: []
  - id: D6
    question: May an owner or admin be the orchestrator?
    answer: No. The server refuses the policy, and refuses the orchestrator's decisions if the member becomes an owner or admin later.
    by: user
    why: "Accepted recommendation: an admin can write the policy, so it could loosen its own limits."
    rejected: []
  - id: D7
    question: How are the policy section and its keys named?
    answer: Section orchestrator with user_id, approve_changes, merge, answer_questions and answer_reviews. The values are none, small_two_way, two_way, ordinary and any.
    by: agent
    why: They follow the policy's existing names. A user id keeps naming the member after an email change, which would otherwise lift the limits without notice. An unset user_id is left out of the effective document because released CLIs cannot print a null there.
    rejected: [name the member by email, show an unset user_id as null]
  - id: D8
    question: Which review items are risky?
    answer: Items of kind sensitive_path, one_way_door and question, and a merge_conflict_resolved item raised because a resolved path matches a sensitive path of the policy. Every other item is ordinary, scenario set decisions included.
    by: agent
    why: These are the items about sensitive files and one-way changes, and a question in a builder's claims has no risk label, so D5 makes it risky. A builder can post it on the new route as ordinary instead.
    rejected: [treat every other item as risky too, treat claims questions as ordinary]
  - id: D9
    question: Who may answer a builder's question on the server?
    answer: Any private key of the account. Only the orchestrator is limited, and each answer says whether the orchestrator gave it.
    by: agent
    why: It matches who may answer review items, and lets a builder close a question a person answered in its thread.
    rejected: [only the orchestrator]
  - id: D10
    question: Who may record a merge approval?
    answer: Only the orchestrator. The route records one per change request, and it stands until the change request merges or closes for good.
    by: agent
    why: People name a merge in the builder's thread, which already works. One standing record is the simplest rule, and builders still need a mergeable verdict.
    rejected: [bind it to the head]
  - id: D11
    question: What are the routes, error codes and events called?
    answer: Routes questions, questions/:id/answer and merge-approval under a change request. Error codes orchestrator_forbidden, not_orchestrator, already_answered and too_many_questions. Events question_asked, question_answered and merge_approved.
    by: agent
    why: They follow the names of the review routes and events.
    rejected: []
  - id: D12
    question: What happens to repeated and simultaneous requests?
    answer: Asking a question the change request already has, with the same text, returns that question, and its answer if it has one. Repeating the same answer or a merge approval returns the stored one. Of two different answers, the first stands.
    by: agent
    why: Builders and bots retry, and a retry must not ask twice or fail.
    rejected: [store the same question again once it is answered]
  - id: D13
    question: How large may questions and answers be?
    answer: 10,000 bytes for each text and 200 questions per change request.
    by: agent
    why: The text limit is the one review notes have, and the count bounds a list that is returned whole.
    rejected: []
  - id: D14
    question: What do the new events carry?
    answer: Ids and labels, never the text of a question, answer or note.
    by: agent
    why: Public keys read the feed, so text would need redacting. A client with a private key reads the text from the route.
    rejected: [carry the text and redact it for public keys]
  - id: D15
    question: Does a public key see who the orchestrator is?
    answer: No. Its policy reads leave the user id out and keep the limits.
    by: agent
    why: Public keys already see no user id in policy or event reads.
    rejected: [show it]
  - id: D16
    question: Do review answers the orchestrator already gave still carry to new heads after its limit is tightened?
    answer: Yes. A tighter limit refuses new decisions only.
    by: agent
    why: It matches merge approvals (N3) and keeps cleared items from reopening on the next push.
    rejected: [stop carrying them]
  - id: D17
    question: May the orchestrator withdraw an answer on an item its limit refuses?
    answer: Yes, in the dashboard, as any member can. The limits cover only actions that store an answer.
    by: agent
    why: "Found while building: the page hid Unapprove and Withdraw choice from the orchestrator on those items, but the requirement \"Members withdraw an approval or a choice in the dashboard\" lets any member withdraw. A withdrawal stores no answer and only sends the item back to a person."
    rejected: [treat a withdrawal as an answer the limit refuses]
left_to_builder:
  - Storage, and the wording and layout of what the dashboard shows, as long as a member can tell a risky question, an open question and a question the orchestrator answered apart.
  - The wording of errors, with the bar that each names the input, limit or state at fault and what to do next, and that a refusal of the orchestrator names the policy setting that refused it.
  - How each requirement is tested, with the bar that breaking the behavior of any Must scenario fails an automated test.
  - How the seeds and the verify skill give Acme Corp a plain member with a private key, and a way to change that member's role in the run's own database, which the Must scenarios need, as long as the existing seeded people keep their roles.
---

## Why

tbrewer wants Grok Bot to orchestrate changes while Amp orbs and Grok Build cloud agents build them: "I want grok bot to be able to make descisions and have it relayed to the builder". He wants few rules at first: "we are tightening too much we can add more rules later".

## Context

The server already takes an orchestrator's approvals and review answers, because the default policy lets any member approve and any private key answer. It has nowhere to record a builder's question or a yes to merge. Builders therefore keep their questions in a local file and take answers and merges only from what a person types in their thread.

The server never merges: a client pushes to the Git host and reports the merge.

The change depends on `add-merge-queue` because both add types to the event feed's list, and this one is written on top of that change's version. Build it once that change has merged. Until the change N7 names ships, on top of `allow-relayed-planning-answers`, nothing reads these records but the dashboard and direct API clients.

## Approaches

- Record decisions on the server, picked. It needs new stored records and routes.
- Let builders accept messages from the bot's Amp account. That is mostly skill text, but only Amp builders could check who sent a message, and nothing but the builder would hold the limits.
