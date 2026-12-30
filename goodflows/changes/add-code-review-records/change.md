---
format: goodflows-change/2
id: add-code-review-records
size: project
door: one_way
capabilities: [code-reviews, change-requests, project-events, change-request-dashboard]
depends_on: []
goals:
  - {id: G1, text: "Anyone opening a change request, even long after merge, sees which code reviews ran, on which commit, and what they found"}
  - {id: G2, text: "Agents read a review's findings as data over the API or MCP"}
non_goals:
  - {id: N1, text: "Requiring a review before merge, which the later change require-code-reviews adds as a review policy setting"}
  - {id: N2, text: "The goodflows CLI command that posts a review, and gf-change-build posting its reviews, which a change in agoodway/goodflows covers"}
  - {id: N3, text: "Files attached to a review, such as screenshots or logs"}
anti_goals:
  - {id: A1, text: "A review of older or uncommitted code that looks like a review of the current head"}
  - {id: A2, text: "A stored review that changes the verdict by itself"}
  - {id: A3, text: "Finding text, a report or a reviewer name reaching a public key, or review content reaching a log or an event"}
decisions:
  - id: D1
    question: What does a review belong to?
    answer: One change request. It names the full commit it reviewed, which need not be the current head.
    by: user
    why: "Accepted recommendation: gf-change-build reviews first and fixes afterward, so the reviewed commit is often older than the head."
    rejected: [store reviews under the project and match them by commit]
  - id: D2
    question: Does the server accept a review of uncommitted code?
    answer: Yes, when the review says so. Such a review never covers a head.
    by: user
    why: "Accepted recommendation: it is useful history, but nobody can check out exactly what was reviewed."
    rejected: [refuse reviews of uncommitted code]
  - id: D3
    question: How is the report kept?
    answer: Every review includes its full report as Markdown, up to 1 MiB, stored with the record and kept as long as the change request exists.
    by: user
    why: "Accepted recommendation: verify run files expire 30 days after merge or close, which would lose the documentation this change is for."
    rejected: [store the report as an artifact in object storage]
  - id: D4
    question: Which outcomes can a review have?
    answer: ship, fix_first and dont_ship.
    by: user
    why: "Accepted recommendation: they match gs-review's three verdicts and cannot be mistaken for a person's approval."
    rejected: [approved and changes requested]
  - id: D5
    question: What does a finding hold?
    answer: A title, a description, a severity (blocker, should_fix or note) and a confidence (confirmed or plausible), plus an optional file, line and suggested fix. Everything else a review says stays in its report.
    by: user
    why: "Accepted recommendation: these are the parts of a gs-review finding, and note is for tools that report smaller issues."
    rejected: []
  - id: D6
    question: How is the reviewer recorded?
    answer: The review names its reviewer, such as gs-review, and optionally the model. The server separately records the member and key that posted it, and the dashboard shows the reviewer as self-reported.
    by: user
    why: "Accepted recommendation: the server cannot verify who or what did the review, only which key sent it."
    rejected: []
  - id: D7
    question: Can a posted review change?
    answer: No. It is never edited or deleted, and each round is a new review. Sending the same review again is safe, and reusing its id with different content is refused.
    by: user
    why: "Accepted recommendation: evidence that can be rewritten later is worth little."
    rejected: [let the posting key edit or delete a review]
  - id: D8
    question: Who posts and reads reviews?
    answer: Any private key posts and reads everything. A public key sees only the outcome, the commit, the time and the number of findings per severity.
    by: user
    why: "Accepted recommendation: findings can describe security holes that are not fixed yet."
    rejected: []
  - id: D9
    question: Does a merged or closed change request take a new review?
    answer: No.
    by: user
    why: "Accepted recommendation: claims and review answers follow the same rule. A review done after merge has nowhere to go."
    rejected: [accept reviews after merge]
  - id: D10
    question: What are the format and routes called?
    answer: The format is code-review/1. Reviews are posted to and listed at /change-requests/:number/code-reviews, and one review is at /change-requests/:number/code-reviews/:review_id.
    by: user
    why: "Accepted recommendation: the review route already means a person's answers to flagged items."
    rejected: []
  - id: D11
    question: What does MCP offer?
    answer: Two read-only tools, list_code_reviews and get_code_review, under the existing mcp:read scope. None posts a review.
    by: user
    why: "Accepted recommendation: clients already connected with mcp:read read findings without asking their member again."
    rejected: [a tool that posts a review]
  - id: D12
    question: When does a review cover the current head?
    answer: When it reviewed committed code and its commit is the head, or every later commit changes only files the project's policy ignores.
    by: user
    why: "Accepted recommendation: verify runs count under the same rule."
    rejected: [only a review of the exact head]
  - id: D13
    question: Do findings have a status?
    answer: No. The next review shows what remains.
    by: user
    why: "Accepted recommendation: a status needs its own rules for who sets it."
    rejected: [fixed and dismissed statuses]
  - id: D14
    question: Is a new review announced?
    answer: Yes. Each records one code_review_posted event in the project feed, which webhooks deliver, with the review id, commit, outcome and counts and no finding text.
    by: user
    why: "Accepted recommendation: agents and webhooks learn about a review without polling. Webhooks subscribed to every type start receiving it."
    rejected: []
  - id: D15
    question: How big can reviews get?
    answer: At most 200 findings and 2 MiB per review, and 100 reviews per change request. Over a limit the server refuses the review and stores nothing.
    by: user
    why: "Accepted recommendation: reviews are permanent, so a runaway agent needs a ceiling."
    rejected: []
  - id: D16
    question: What happens when a review contains a secret?
    answer: The server stores the review as sent, without scanning it, and never writes review content to a log or an error message.
    by: user
    why: "Accepted recommendation: claims files work this way. A leaked secret has to be revoked, because the review cannot be removed."
    rejected: [scan and refuse, let an admin remove a review]
  - id: D17
    question: What does the change request page show?
    answer: Every review, newest first, with its outcome, reviewer, commit, whether it covers the current head, and counts. A review opens to its findings and report. New reviews appear without a reload, and all of it stays readable after merge.
    by: user
    why: "Accepted recommendation: this is where a person looks for what was reviewed."
    rejected: []
  - id: D18
    question: Must the outcome agree with the findings?
    answer: No. A review with outcome ship and a blocker finding is accepted.
    by: agent
    why: The server records what the reviewer said and does not judge it.
    rejected: [refuse ship when a finding is a blocker]
  - id: D19
    question: What orders reviews?
    answer: The time the server stored them, newest first.
    by: agent
    why: A client's clock can be wrong, and the format then needs no time field.
    rejected: [a review time the client sends]
  - id: D20
    question: How does the page show report and finding text?
    answer: As Markdown under the rules rendered scenario text follows, except that raw HTML shows as the text that was sent instead of being dropped. No script runs.
    by: agent
    why: Review text is untrusted, but the scenario rules drop raw HTML and what it encloses without notice. gs-review puts part of its report in a details element, and code such as Vec<String> would lose text.
    rejected: [drop raw HTML as scenario text does]
  - id: D21
    question: What does the list return?
    answer: Every review of the change request as a summary, in one response with no paging. Only a read of one review returns its findings and report.
    by: agent
    why: A change request holds at most 100 reviews, and summaries are small.
    rejected: [page the list]
  - id: D22
    question: How much slower may reviews make the change request page?
    answer: At most 200 ms with 100 reviews of the largest size.
    by: agent
    why: Members open this page to answer reviews, so stored history must not slow it down.
    rejected: []
  - id: D23
    question: Do public keys and the event also say when a review read uncommitted code?
    answer: Yes. Public keys get the review id, dirty and covers_head besides what D8 names, and the event carries dirty besides what D14 names.
    by: agent
    why: A commit and an outcome without them would let a review of older or uncommitted code pass for a review of the head (A1). The id is needed to read one review.
    rejected: [leave them out for public keys]
  - id: D24
    question: What are the document's fields?
    answer: "format, review_id, commit, dirty, reviewer (name and optional model), outcome, findings and report. A finding has severity, confidence, title and description, and optionally path, line and suggested_fix."
    by: agent
    why: commit, dirty and the client-made UUID follow verify runs, so clients already know them.
    rejected: []
  - id: D25
    question: What is a retry, and when is it recognized?
    answer: The same review_id on the same change request with the same JSON value. It answers 200 with the stored review even at the 100 review limit or after the change request merged or closed.
    by: agent
    why: A client that lost the first answer must be able to learn that its review was stored. A retry stores nothing, so D9 and D15 still hold.
    rejected: [refuse a retry on a merged or closed change request]
  - id: D26
    question: Which policy decides covers_head once a change request is merged or closed?
    answer: The policy version its stored verdict used, as while it is active.
    by: agent
    why: The answer then stays what it was at merge when the policy changes later, as the page's other evidence does.
    rejected: [the project's current policy]
  - id: D27
    question: How does a client tell the refusals apart?
    answer: "Each 409 has its own code: review_id_conflict, change_request_not_active or code_review_limit. When several apply, the document is checked first, then the review id, then the state, then the limit."
    by: agent
    why: A client decides from the code whether to retry, reopen or stop, and a retry can only be recognized once the document has been read.
    rejected: [a message without a code for a merged or closed change request]
  - id: D28
    question: What happens when a large report is slow to format?
    answer: The whole review is readable within 2 seconds of opening it, as plain text when formatting takes longer, and the page keeps working meanwhile.
    by: agent
    why: The current renderer takes 1 to 8 seconds on 1 MiB of Markdown, and running it in the page's process would freeze the page.
    rejected: [cut long reports, let the page wait]
  - id: D29
    question: What does the rule against logging review content cover?
    answer: Findings and reports, in every log line, crash report and error sent to error tracking. A reviewer's name and model are left out of error responses but not kept from logs.
    by: agent
    why: A crash report can hold everything the page has loaded. A reviewer name such as gs-review reveals nothing about the code.
    rejected: [only request logs, keep the reviewer out of logs too]
  - id: D30
    question: Where are errors about U+0000 and out of range numbers reported?
    answer: On body, as on the other change request routes.
    by: agent
    why: Clients already handle these errors there.
    rejected: [name the field that holds the character]
  - id: D31
    question: What does an opened review show for a link it cannot link to, and for an image?
    answer: Its text followed by its address, as plain text. That covers relative links and script links.
    by: agent
    why: "Found while building: the scenario text rules drop such an address, and a review often links a finding to a file in the repository. The page's content security policy blocks images from other sites, so a reader would see neither the image nor its address."
    rejected: [drop the address as scenario text does, load the images]
  - id: D32
    question: When exactly does an opened review show plain text instead of formatted text?
    answer: The page formats the text of all findings together and the report on its own. Either shows as plain text when it has more than 100,000 lines, when formatting fails, or when formatting takes too long. Too long is over 1,500 ms for a review of at most 20,000 bytes and over 500 ms for a larger one.
    by: agent
    why: "Found while building: the browser needs the rest of the 2 seconds to show a large review, and it needs longer than that for more than 100,000 formatted lines. A short review shows at once, but formatting the first one took up to 900 ms on a busy machine that had just started."
    rejected: [one limit of 500 ms for every review, wait the full 2 seconds before plain text]
  - id: D33
    question: Which Git facts decide covers_head when the head has facts for several target branches?
    answer: The facts for the change request's current target branch. After a retarget, a review of an earlier commit covers the head again once facts for the new target are reported.
    by: agent
    why: "Found while building: the verdict reads the same facts, so a review and a verify run on one commit still count alike, as D12 says."
    rejected: [the facts for any target branch]
left_to_builder:
  - The layout of the code review section and of an opened review, as long as outcome, severity and whether a review covers the current head are readable as text and not told apart by color alone.
  - The wording of errors and labels, with the bar that each error names the input or state at fault and what to do next, and never repeats a submitted value.
  - How a review is stored, as long as existing rows need no backfill and the previous server version keeps working while a deploy rolls out.
  - How the verify skill signs an MCP client in and calls a tool, which QA scenario 10 needs.
  - When and how the page loads a review's findings and report, as long as its time limits hold.
  - How each requirement is tested, with the bar that breaking the behavior of any Must scenario fails an automated test.
links:
  threads: ["https://ampcode.com/threads/T-28cfbc02-0f9e-4804-bf3c-18893cb910be"]
---

## Why

tbrewer wants code reviews kept on the change request as documentation and evidence for people and agents. A project should also be able to require that a review was posted, which the next change, `require-code-reviews`, adds as a policy setting.

## Context

A `gs-review` report lists confirmed findings with a severity and `file:line`, the checks that ran and what the review did not cover. `gf-change-build` writes that report into its own checkout, and only a short summary reaches the server, in the change's `verification.md`. Change requests without a linked change get nothing.

Verify runs cannot hold a code review, because each must grade every scenario of a scenario set.

This change waits for no other change. `add-project-archiving` makes archived projects read-only, so whichever of it and this change lands second makes posting a review to an archived project fail.

## Approaches

- A code review record with its own format, picked. People read it on the change request page, agents query the findings, and a later policy setting can check that a review of the right commit exists. It costs a new public format, routes and a page section.
- Generic attachments with a label. It is the smallest build and could hold other evidence, but agents would have to parse the file, and any file with the right label would satisfy a requirement.
- The review as a goodflows job. `required_workflows` can already require it, but the server would learn only that a job passed or failed.
