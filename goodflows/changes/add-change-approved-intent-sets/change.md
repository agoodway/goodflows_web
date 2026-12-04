---
format: goodflows-change/1
id: add-change-approved-intent-sets
status: approved
size: project
door: one_way
capabilities: [qa-scenario-sets, project-events, change-request-dashboard]
depends_on: []
goals:
  - {id: G1, text: "When an intent set upload holds exactly the qa-scenarios.md a person approved with the change, the set is approved without a second human approval"}
  - {id: G2, text: "History shows that such an approval came from the change approval, with the change id and version, not from a fresh click"}
non_goals:
  - {id: N1, text: "Changing goodflows cr open or the ship step; that lives in agoodway/goodflows"}
  - {id: N2, text: "Changing how scenarios.require_approved_intent grades a change request"}
  - {id: N3, text: "Approving uploads that do not ask for the change's approval"}
anti_goals:
  - {id: A1, text: "An approval recorded on bytes that no approved or archived change version holds"}
  - {id: A2, text: "A change approval overriding a rejection a person made"}
  - {id: A3, text: "A change approval shown as an approval that member clicked"}
decisions:
  - id: D1
    question: How does an upload ask for the change's approval, and what is refused?
    answer: "An optional body field approval whose only accepted value is \"change\". Any other value, or approval on a diff set upload, is 422 with an error on approval, and nothing is stored"
    by: user
    why: "Accepted recommendation: the opt-in keeps every existing upload's behavior, and a typo must not silently skip the approval"
    rejected: ["approve every matching upload without an opt-in", "ignore unknown values"]
  - id: D2
    question: Which stored change version can approve an upload?
    answer: "Any version of the stored change named by the change request's change_id with status approved or archived whose files[\"qa-scenarios.md\"] equals the uploaded content byte for byte; when several match, the newest. A newer proposed version does not stop an older matching one from counting"
    by: user
    why: "Accepted recommendation: approval follows the bytes, as intent approvals already do; the person approved exactly these bytes"
    rejected: ["only the stored change's latest version counts"]
  - id: D3
    question: Who is the decision attributed to?
    answer: "The membership and the key that pushed the matching change version, with channel change and a link to that version. The scenario_set_uploaded event keeps the uploader as its actor"
    by: user
    why: "Accepted recommendation: the pusher of the approved version stands for the change approval; the uploader only carried the bytes"
    rejected: ["the uploader's membership and key"]
  - id: D4
    question: Who may approve this way?
    answer: "The project's current scenarios.approver applied to the pusher's membership, exactly as for an approval through the API; when it refuses, nothing is recorded and the reason is approver_forbidden"
    by: user
    why: "From the brief: the change approval must not get around the policy that governs set approvals"
    rejected: []
  - id: D5
    question: What happens when the uploaded digest's latest decision is a rejection?
    answer: "Nothing is recorded and the reason is digest_rejected"
    by: user
    why: "Accepted recommendation: running cr open again must never override a person's rejection"
    rejected: ["record the change approval anyway"]
  - id: D6
    question: What happens when the digest is already approved?
    answer: "A change approval is recorded unless the digest's latest decision is already a change approval from the same change version, in which case nothing new is recorded. Both answer recorded true"
    by: user
    why: "Accepted recommendation: history shows the change approval even after an earlier click, and repeating the upload adds no rows"
    rejected: ["record nothing when the digest is already approved"]
  - id: D7
    question: How does the upload response say what happened?
    answer: "A field change_approval with recorded (boolean) and, when recorded is false, reason: one of digest_rejected, no_approved_change_version, content_differs or approver_forbidden. The field is absent when the body had no approval. It is present on created and duplicate uploads alike"
    by: user
    why: "From the brief: the upload still succeeds when nothing is approved, and when require_approved_intent is false the response drops approved, so this field is the CLI's only signal"
    rejected: []
  - id: D8
    question: Which wire fields show the change approval?
    answer: "Decisions: channel can be change, and every decision has change, {id, version} for a change approval and null otherwise. scenario_set_approved event data adds via \"change\", change_id and change_version, and the event actor has channel change with the pusher's user_id and key_id"
    by: user
    why: "Accepted recommendation: readers tell a change approval from a click by its channel, and find the version without another request"
    rejected: []
  - id: D9
    question: How does the dashboard show a change approval?
    answer: "As approved with change <id> v<N>, naming the member who pushed that version and the channel change, not as a decision that member made"
    by: user
    why: "Accepted recommendation"
    rejected: []
  - id: D11
    question: In which order are the reasons checked?
    answer: "digest_rejected first, then no_approved_change_version (no version of the change is approved or archived, or no stored change exists), then content_differs (approved or archived versions exist but none matches); then, when the digest's latest decision is a change approval linked to the matching version, recorded true with nothing new and no approver check; then approver_forbidden"
    by: agent
    why: "A rejection matters whatever the change says; then the reasons go from the broadest to the narrowest. Repeating an upload whose approval already stands must not flip to approver_forbidden because the policy changed since"
    rejected: []
  - id: D12
    question: What if the matching version's pusher membership was deleted?
    answer: "The reason is approver_forbidden and nothing is recorded. A key is deleted only with its membership, so this also covers a deleted key"
    by: agent
    why: "The server cannot apply scenarios.approver to a member it no longer has, and a decision needs a member"
    rejected: ["fall back to an older matching version", "attribute it to the uploader"]
  - id: D14
    question: Does a duplicate upload that records a change approval recompute the verdict?
    answer: "Yes. The verdict the upload responds with reflects the approval, and an upload that stores a version and records a change approval writes at most one verdict_changed event"
    by: agent
    why: "The verdict must see the approval as soon as the upload returns, and feed readers must not see a verdict state that never held. The second half was found by the builder check"
    rejected: []
  - id: D15
    question: How does a change approval compare with other decisions for the rule that a repeated decision adds no row?
    answer: "Decisions that are not change approvals keep today's rule (same membership, decision and note as the latest adds no row), and a decision that is not a change approval never equals a change approval"
    by: agent
    why: "Found by the review check: under today's rule the member's click after a change approval, or a change approval after the member's click, would add no row and D6 could not hold. Existing channels keep their behavior"
    rejected: ["compare the channel for every decision, which changes today's dedupe of cli and dashboard decisions"]
  - id: D17
    question: Do pk_ keys see a decision's change?
    answer: "Yes, as stored"
    by: agent
    why: "pk_ keys already read a change request's change_id and the stored change list"
    rejected: ["null for pk_ keys"]
  - id: D18
    question: Is a new channel value a compatible change, and which side ships first?
    answer: "New channel values are additive; readers must accept unknown ones. The server ships before a CLI release that sends approval, because a server without this change answers 422 on an unknown body key"
    by: agent
    why: "Channels already grew from cli to dashboard, mcp and carried the same way"
    rejected: []
  - id: D19
    question: Does a version pushed with a key that was later revoked or has expired still approve uploads?
    answer: "No. Such a version records nothing, and the reason is approver_forbidden"
    by: user
    why: "Accepted recommendation: a revoked key, such as a leaked one, must not keep producing approvals in its member's name, and reusing approver_forbidden keeps the four reasons the CLI builds against"
    rejected: ["keep approving through the revoked key"]
  - id: D20
    question: Which scenario_set_approved events may carry via, change_id and change_version?
    answer: "Only the event of a change approval; every other scenario_set_approved event carries none of them"
    by: agent
    why: "Found while building: the requirement's text forbade the three fields on every scenario_set_approved event, contradicting D8 and the scenario that shows them on a change approval"
    rejected: []
  - id: D21
    question: How does the dashboard show a change approval whose link to its change version is missing?
    answer: "As an approval with the change that names the member who pushed the version but no change id or version (Approved with the change, pushed by <email>), with channel change. It never falls back to Approved by <member>"
    by: agent
    why: "Found while building: the dashboard needs wording for a change approval stored without change_id or change_version. Every change approval stores both, so this is a fallback, and the requirement was silent on it. A3 rules out the generic member line"
    rejected: ["the generic Approved by <member> line"]
  - id: D22
    question: Does the requirement text state D14's limit of one verdict_changed event?
    answer: "Yes. \"A change approval follows the approved change's bytes\" says that an upload that stores a new version and records a change approval writes at most one verdict_changed event, computed after it records the approval"
    by: agent
    why: "Found while building: the code and its tests keep D14's limit, but the requirement only said the response verdict reflects the approval, so two recomputes, one before and one after the decision, would have met its text"
    rejected: []
left_to_builder:
  - Wording of errors a person reads; each names the input at fault and what to do next
  - Layout and wording of the dashboard's change approval line, as long as it names the change id, the version and the pusher, and reads as an approval from the change
  - How each requirement is tested, with the bar that breaking the behavior of any Must scenario fails an automated test
  - Column, function and module names, and the migration's name
  - How a decision links to its change version, as long as existing decisions read change null and a change approval keeps channel change and its history if its stored change is ever deleted
  - Whether the change version lookup takes the stored change lock, as long as it adds no lock order against the change request row lock
---

## Why

A person approves `qa-scenarios.md` when they approve the change in gf-change-write. Then they must approve the same bytes again as the change request's intent set. On CR #2 that second approval was the longest wait, 24 h 42 m. The goodflows CLI is changing `cr open` and the ship step so they upload the intent set "as approved" when the change is approved and the set matches it. The server has to accept that without hiding where the approval came from.

## Context

`GoodFlows.ScenarioSets.upload/3` stores an intent or diff set version, or answers duplicate when the digest equals the current version's. An intent set's `change` must equal the change request's `change_id`. Decisions (`scenario_set_decisions`) record approve or reject on a digest with a membership, a key and a channel (`cli`, `dashboard`, `mcp`). A digest is approved when its latest decision is approve. `GoodFlows.StoredChanges` keeps every pushed version of a change with its `status` and `files`, including `qa-scenarios.md`, and the membership and key that pushed it. The `scenario_set_approved` event carries `source` and `digest`, and its actor the channel.

The server cannot see who approved a change in gf-change-write. It trusts the status in the pushed `change.md` and the membership that pushed it; any `sk_` key may push a change, and `scenarios.approver` then decides as it does for a click.

## Approaches

- Server checks the upload against stored change versions (picked). The server decides from bytes it already stores, so nobody can claim an approval the change does not hold, and history names the version.
- The CLI calls the approval route with the person's key. No server work, but history shows a click that never happened, and it needs the approver's key in the builder's orb.
