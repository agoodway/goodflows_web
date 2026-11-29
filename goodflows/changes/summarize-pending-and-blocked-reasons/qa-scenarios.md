---
format: qa-scenarios/2
source: intent
change: "summarize-pending-and-blocked-reasons"
specs: uncommitted
review: null
scenarios:
  - id: 1
    name: "Pending reasons read as one plain summary line"
    priority: must
    covers:
      - capability: "change-request-dashboard"
        requirement: "The verdict panel summarizes an active verdict"
        implied: true
  - id: 2
    name: "Blocked reasons come first and many of one kind share a count"
    priority: must
    covers:
      - capability: "change-request-dashboard"
        requirement: "The verdict panel summarizes an active verdict"
        implied: true
  - id: 3
    name: "The closed list holds one sentence per reason and stays open on refresh"
    priority: must
    covers:
      - capability: "change-request-dashboard"
        requirement: "The verdict panel summarizes an active verdict"
        implied: true
  - id: 4
    name: "Verdict at merge is summarized with every reason in the closed list"
    priority: must
    covers:
      - capability: "change-request-dashboard"
        requirement: "The verdict at merge is summarized the same way"
        implied: true
---

# QA: summarize-pending-and-blocked-reasons

Run against a local GoodFlows Web with a seeded account member and a project whose policy requires the `ci` workflow.

## Scenarios

### 1. Pending reasons read as one plain summary line (Must)

1. Open an open change request with Git facts and claims at its head, no `ci` run, and an approved intent set no verify run has graded.
   - Expect: the Verdict reasons panel shows one Pending line naming the ci workflow as not finished and the planned QA scenarios as not run, and no rule name, "head", "verify run" or "intent" appears in it.
   - Expect: the ci phrase links to the ci row of Workflow runs.
2. Call `GET /api/v1/projects/<slug>/change-requests/<number>`.
   - Expect: the verdict reasons carry the same messages as before this change, such as "Required workflow ci has no clean, finished run on the head".

### 2. Blocked reasons come first and many of one kind share a count (Must)

1. Set the policy's `coverage.unmapped_areas` to `blocked` and open a change request whose head changes six files that match no feature and has no `ci` run.
   - Expect: a Blocked line comes before the Pending line and counts the 6 files without a feature in one phrase, and no file path shows until the list is opened.

### 3. The closed list holds one sentence per reason and stays open on refresh (Must)

1. On the change request from scenario 2, open the list below the summary lines.
   - Expect: it holds seven sentences, one naming each of the six files and one naming the ci workflow and the head's short commit.
2. Report a `ci` run for another commit through the API while the list is open.
   - Expect: after the page refreshes, the list is still open.

### 4. Verdict at merge is summarized with every reason in the closed list (Must)

1. Merge a change request whose verdict has a pending missing ci workflow and a needs-review one-way door, then open it.
   - Expect: the panel is titled Verdict at merge and shows a Pending line and a Needs review line whose 1 one-way door count is not a link.
2. Open the closed list.
   - Expect: it holds two sentences in the past tense, one naming the ci workflow and the merged commit.
