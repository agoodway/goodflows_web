---
format: qa-scenarios/2
source: intent
change: "add-change-types"
specs: uncommitted
review: null
scenarios:
  - id: 1
    name: "Creating and reading typed changes"
    priority: must
    covers:
      - {capability: "stored-changes", requirement: "A change is created in Backlog before it has content", implied: true}
      - {capability: "stored-changes", requirement: "Change reads return the type", implied: true}
      - {capability: "stored-changes", requirement: "A change has a type", implied: true}
  - id: 2
    name: "Each type is held to its own rules"
    priority: must
    covers:
      - {capability: "stored-changes", requirement: "A change's type decides what it must contain", implied: true}
      - {capability: "stored-changes", requirement: "Every stored version is validated with the server's change rules", implied: true}
  - id: 3
    name: "A chore is approved and archived without scenarios"
    priority: must
    covers:
      - {capability: "stored-changes", requirement: "Moving a change into Ready for agent approves its latest version", implied: true}
      - {capability: "stored-changes", requirement: "An archive push stores the build's final version", implied: true}
  - id: 4
    name: "An archive cannot change the approved type"
    priority: must
    covers:
      - {capability: "stored-changes", requirement: "An archive push stores the build's final version", implied: true}
  - id: 5
    name: "Only a chore skips the approved intent set"
    priority: must
    covers:
      - {capability: "change-requests", requirement: "An approved intent set is required", implied: true}
      - {capability: "review-policy", requirement: "Scenario settings are opt-in", implied: true}
      - {capability: "change-request-review", requirement: "Pending and blocked reasons are context only", implied: true}
      - {capability: "change-request-review", requirement: "The packet describes the current head", implied: true}
  - id: 6
    name: "A member creates a chore and turns it into a fix"
    priority: must
    covers:
      - {capability: "stored-changes-dashboard", requirement: "Members create changes from the dashboard", implied: true}
      - {capability: "stored-changes-dashboard", requirement: "Members edit a change's files in the dashboard", implied: true}
      - {capability: "stored-changes-dashboard", requirement: "Members add and remove files in the draft", implied: true}
      - {capability: "stored-changes-dashboard", requirement: "The dashboard shows a change's type", implied: true}
  - id: 7
    name: "Changes stored before the upgrade read as features"
    priority: must
    covers:
      - {capability: "stored-changes", requirement: "A change has a type", implied: true}
---

# QA: add-change-types

Run against the isolated server the verify skill launches, with its disposable private key and its two seeded people. Use a project whose specs snapshot has one capability.

## Scenarios

### 1. Creating and reading typed changes (Must)

1. Create change `a-fix` with `type` `fix`, and `a-plain` with no `type`.
   - Expect: Both answer `201`, with `type` `fix` and `feature`.
2. Create a change with `type` `docs`.
   - Expect: `422` on `type`, and the change list does not hold it.
3. Push a valid chore's `change.md` as version 1 of `a-fix`, then read the change, version 1 and the change list.
   - Expect: `type` is `chore` in all three.
4. Read the change list with a public key.
   - Expect: Both rows carry the same `type` values.

### 2. Each type is held to its own rules (Must)

1. Validate a `fix` with no spec delta, one goal, one `by: user` decision and one Must scenario.
   - Expect: `valid` is true with no errors and no warnings.
2. Validate the same files without `qa-scenarios.md`, then with only a Should scenario.
   - Expect: Each is invalid, with an error on `qa-scenarios.md`.
3. Validate the step 1 files without the `type` key.
   - Expect: Invalid, with an error that no requirement cites the decision.
4. Validate a `chore` that holds only `change.md` with door `two_way`.
   - Expect: `valid` is true with no errors and no warnings.
5. Validate that chore three more times: with a spec delta, with `qa-scenarios.md`, and with door `one_way`.
   - Expect: Each is invalid, with an error on the delta, on `qa-scenarios.md` and on `change.md` in turn.
6. Push a change whose `type` is `docs`.
   - Expect: `201`, the version's `type` is `feature`, and its `validation` has an error on `change.md`.

### 3. A chore is approved and archived without scenarios (Must)

1. Push a valid chore, move it to `ready_for_human`, then to `ready_for_agent` naming its version.
   - Expect: Both moves answer `200`, and `approved_version` is that version.
2. Open a change request that links it, then send an archive push that adds `verification.md`.
   - Expect: `201`, and the new version is `archived`.
3. Send another archive push that also adds `qa-scenarios.md`.
   - Expect: `422` on `qa-scenarios.md`, and no new version.
4. Push a `fix` without `qa-scenarios.md` to another change, and try to approve it from `backlog`.
   - Expect: `422` naming `qa-scenarios.md`, and the state stays `backlog`.

### 4. An archive cannot change the approved type (Must)

1. Approve a `fix` with a Must scenario and open a change request that links it.
   - Expect: The change is `in_progress`.
2. Send an archive push with the same `qa-scenarios.md`, `verification.md`, and no `type` key in `change.md`.
   - Expect: `422` on `change.md`, and the latest version number is unchanged.
3. Send it again with `type` `fix`.
   - Expect: `201`, and the version is archived.

### 5. Only a chore skips the approved intent set (Must)

1. Write a policy with `scenarios.require_approved_intent` true. Open a change request for an approved chore and one for an approved fix, and upload no scenario set.
   - Expect: The fix's verdict has a `scenario_set_approval` reason. The chore's has none, and still has `git_facts_missing`.
2. Add a required workflow `ci` to the policy, then report Git facts and claims for the chore's head with no `ci` run.
   - Expect: The chore's verdict is `pending` with `required_workflow_missing`.
3. Upload an intent set to the chore's change request and approve nothing. Read the review packet of both change requests.
   - Expect: The chore's packet has no `scenario_set_approval` in `items` or `pending`. The fix's `pending` list has a `scenario_set_approval` entry with subject `[]`.

### 6. A member creates a chore and turns it into a fix (Must)

1. Sign in, open the project's board and create a change with New change, choosing chore.
   - Expect: Its detail page and its card in Backlog both say chore.
2. Choose Write the change.
   - Expect: The draft holds `change.md` with `type: chore` and no `qa-scenarios.md`.
3. Change the type to `fix` in the draft, add `qa-scenarios.md` with the editor's control, and save.
   - Expect: Version 1 is stored with both files, and the detail page and the list row say fix.
4. Press Approve on the detail page.
   - Expect: The dialog says fix.

### 7. Changes stored before the upgrade read as features (Must)

1. Launch the commit this change branched from, push a change with no `type`, and note its `validation`. Then launch this change's commit on the same database.
   - Expect: The change, its version and its list row have `type` `feature`, and `validation` is unchanged.
