---
format: goodflows-change/2
id: accept-covering-scenarios-after-approval
size: project
door: one_way
capabilities: [qa-scenario-sets, stored-changes, change-request-dashboard]
depends_on: []
goals:
  - {id: G1, text: "A build that only adds scenarios covering requirements of the approved change can archive in every project, and in projects whose scenarios.approver is any its intent set upload is credited with the change approval, with no second approval"}
  - {id: G2, text: "The person who approved the change can see which scenarios were added after their approval"}
non_goals:
  - {id: N1, text: "The goodflows CLI and skills changes in agoodway/goodflows that use this contract; they come in a later change"}
  - {id: N2, text: "Letting ordinary pushes into a change in in_progress or later"}
anti_goals:
  - {id: A1, text: "An approval credited to a set that edits, removes, reorders or demotes an approved scenario, or changes any text outside the added scenarios"}
  - {id: A2, text: "An approval that rests on section digests the client sent rather than on bytes the server checked"}
  - {id: A3, text: "An added scenario credited when it covers no requirement of the approved change"}
  - {id: A4, text: "Additions approved by measuring against an earlier credited or archived set instead of the set the person approved"}
decisions:
  - id: D1
    question: What counts as a set that only adds scenarios?
    answer: "Its front matter equals the reference set's front matter except that scenarios holds extra entries; every reference entry keeps its id, name, priority and covers, and change, specs, coverage and review stay equal. Its body equals the reference body byte for byte once the added scenarios' sections are cut out, and every reference scenario's section is byte-equal. The server checks the bytes itself, splitting sections with its port of the CLI's section rule; this is the one place an upload's body is read"
    by: user
    why: "Accepted recommendation: the server stores section digests as the client sends them, so a rule that trusted them would let a client rewrite an approved scenario and resend its old digest"
    rejected: ["trust the sent section digests plus the front matter, as the compare route does", "also allow specs to be re-pinned to a new commit"]
  - id: D2
    question: What may an added scenario cover?
    answer: "Every added scenario has covers, and each covers entry names a capability with a delta in the reference version and a requirement under that delta's ADDED or MODIFIED heading, by exact name. Otherwise the set does not qualify"
    by: user
    why: "Accepted recommendation: an added scenario that covers nothing, or a requirement the change never touched, adds acceptance checks outside what was approved"
    rejected: ["also allow requirements of the durable specs that the change does not touch"]
  - id: D3
    question: What priority may an added scenario have?
    answer: "Any: must, should or could"
    by: user
    why: "Accepted recommendation: an added scenario only raises the bar; the risk that a Must asserts more than its requirement is met by showing the added scenarios (D4), since the server cannot judge what steps mean"
    rejected: ["only should or could, with an added Must needing approval again"]
  - id: D4
    question: How does the person see what was added?
    answer: "The credited decision stores the ids of the scenarios added since the reference version; decision responses and the upload's change_approval carry them, and the dashboard shows them as added after the approval. Under scenarios.approver any, the person is not asked to approve them again; under other_member or admin they are (D13)"
    by: user
    why: "Accepted recommendation: without a record, an approval credited to a set with extra scenarios looks the same as an approval of the exact file"
    rejected: ["a review item the person must answer before merge", "record nothing"]
  - id: D5
    question: Which reason does a set that does not qualify get?
    answer: "content_differs, the existing reason, for every way a set can fail to only add scenarios. No new reason value"
    by: user
    why: "Accepted recommendation: CLIs that already know the four reasons keep working"
    rejected: ["a new reason such as not_additive"]
  - id: D6
    question: Does the archive push take the same rule?
    answer: "Yes. An archive push accepts a qa-scenarios.md that only adds scenarios to the qa-scenarios.md of the change's approved_version, under D1 and D2. Every later set is judged against that approved version, never against an earlier credited or archived set"
    by: user
    why: "Accepted recommendation: otherwise a build that adds a covering scenario still cannot archive without a second approval, and judging against the approved version keeps additions from building on each other"
    rejected: ["keep the archive push byte-equal and change only the credit"]
  - id: D7
    question: Which file is the reference for the change approval credit?
    answer: "The qa-scenarios.md of the version the approving move named. The decision keeps linking the version it links today: the approved_version, or the archived version when the change has no approved_version"
    by: agent
    why: "Today the credit falls back to the archived version's bytes when approved_version is unset. Once archive pushes may carry added scenarios, that file would hide its additions and record added as empty. For data stored today the two files are equal, because the archive push required it"
    rejected: ["the archived version's qa-scenarios.md"]
  - id: D8
    question: What about the section digests an upload sends?
    answer: "For a credit of a set that adds at least one scenario, each section digest stored with the uploaded version must equal the SHA-256 of that scenario's section in the uploaded content as the server splits it; for a duplicate upload these are the digests its first upload stored, not the ones just sent. Otherwise the set does not qualify (content_differs). A file byte-equal to the reference is credited whatever digests were sent, as today. The upload is still stored as today"
    by: agent
    why: "The stored digests feed the compare route and the dashboard, so a credited set with additions must not carry digests that describe other text (A2). Skipping the check for an exact file keeps released CLIs from losing a credit they get today when their section split and the server's port drift"
    rejected: ["check the digests on exact files too", "check the digests sent with a duplicate upload"]
  - id: D9
    question: Where do the added ids appear on the wire?
    answer: "A decision's change object becomes {id, version, added}, where added lists the added scenario ids as strings in the set's order. change_approval carries added when recorded is true. Change approvals recorded before this change read added as an empty list, which is true of them, since they were credited only on exact bytes"
    by: agent
    why: "change is already the change-approval object and is null for every other decision, so the field needs no null rule of its own"
    rejected: ["a top-level added field on every decision"]
  - id: D10
    question: How strict is the comparison outside the added sections?
    answer: "Front matter is compared as parsed values, so re-quoting an approved entry still qualifies. Approved entries keep their relative order, and added entries may sit anywhere. The body is compared as bytes, so any text outside the added sections, such as a new group heading or a note in the intro, means the set does not qualify, as does an added scenario nested inside an approved scenario's section. Each body is read as an alternating sequence of scenario sections and the text between them; with the added sections dropped, the pieces must match the reference's one for one, ignoring only trailing whitespace at the end of each piece, so a scenario appended at the end or inserted between two others qualifies however blank lines and line endings fall around it. When the reference file does not give each approved scenario exactly one section, only a byte-equal file qualifies"
    by: agent
    why: "Front matter values carry no prose a verifier reads, while body text outside a section could change how an approved scenario is read (A1). The last section runs to the end of the file, so without the blank-line rule the common way of adding a scenario, at the end, would never qualify"
    rejected: ["strict bytes everywhere, which refuses a scenario appended at the end"]
  - id: D12
    question: Must an added covers entry that names a spec scenario name one that exists?
    answer: "Yes: an entry with scenario must name a scenario of that requirement in the reference version's delta, as goodflows change validate requires"
    by: agent
    why: "Keeps the credit and the change validator in agreement, so a set the validator rejects is never credited"
    rejected: ["check the capability and requirement only"]
  - id: D13
    question: Does the change approval cover added scenarios in projects whose scenarios.approver is other_member or admin?
    answer: "No. Under other_member or admin, the change approval is credited only to a file byte-equal to the reference file; a set with added scenarios is stored, gets content_differs, and needs its own approval under the project's policy. Projects whose scenarios.approver is any keep the additive rule. The policy read is the project's current one at upload. This narrows D4 for those projects: there, added scenarios are approved again"
    by: user
    why: "Accepted recommendation: those projects chose a second person or an admin for their scenarios, and crediting additions would skip that review"
    rejected: ["credit additions under every policy", "under other_member, credit additions only when the uploader is not the approver"]
  - id: D14
    question: What does the archive push do in projects where additions are not credited?
    answer: "The archive push accepts a set that only adds scenarios under every scenarios.approver setting, since archiving approves nothing. In other_member or admin projects the added set is approved through the normal set approval on the change request before merge"
    by: user
    why: "Accepted recommendation: refusing the archive would leave the build stuck until the change is approved again"
    rejected: ["under other_member or admin, the archive push needs exact bytes"]
  - id: D15
    question: Does a change approval already credited to a set with additions still stand when the project later moves to other_member or admin?
    answer: "Yes. A change approval already standing on a digest is not judged again when the policy changes, as qa-scenario-sets already does for every change approval; D13 applies to approvals recorded after the policy changed"
    by: agent
    why: "Approvals bind to the digest and the approver policy is not applied again to a standing one; re-judging would make a past approval depend on a later setting"
    rejected: ["drop or ignore the standing approval after the policy tightens"]
  - id: D11
    question: Do project events and webhooks carry the added ids?
    answer: "No. The scenario_set_approved event stays as it is; readers get the ids from the decision"
    by: agent
    why: "Keeps this change off the event contract; adding a field to events later stays possible"
    rejected: []
  - id: D16
    question: How does the only-adds check compare scenario ids, and how does it read a section nested inside another?
    answer: "Ids are compared in string form, as uploads compare them, so an approved entry whose id 1 is rewritten as \"1\" keeps its id. A section that lies inside another scenario's section is read as part of that outer section, so an approved section nested in an approved one is compared with it, and an approved section nested in an added one is dropped with it, which means the set does not qualify"
    by: user
    why: "Accepted recommendation (tbrewer confirmed it after the build). Found while building: the requirement said neither. Uploads, coverage rows and verify-run results already treat 1 and \"1\" as the same scenario. The alternating sequence of sections and text is only defined when sections do not overlap, and a reference file may nest one approved scenario's section inside another's"
    rejected: ["compare ids as raw YAML values, so re-quoting an id disqualifies the set", "refuse every file with nested sections"]
  - id: D17
    question: Should the durable requirement that lists the order a push is checked in stop saying an archive push needs the approved bytes?
    answer: "Yes. Its last clause now refuses an archive push whose qa-scenarios.md does not only add scenarios to the approved version's, as the archive push requirement says"
    by: user
    why: "Accepted recommendation: otherwise the durable spec would contradict the code once the change archives"
    rejected: ["leave the durable requirement as it is"]
left_to_builder:
  - "Wording of the archive push's 422 error and any other error a person reads, with the bar that each says which condition disqualified the file (an approved scenario changed, missing or reordered, a front matter value changed, text outside the added scenarios, an added scenario nested in another or without valid covers, or a reference file whose sections cannot be split) and may name scenario ids and requirement names, but never echoes other submitted text"
  - "How each requirement is tested, with the bar that breaking the behavior of any Must scenario fails an automated test"
  - "Where the only-adds check lives and how it is shared, with the bar that the archive push and the credit give the same answer for the same pair of files"
  - "How the added ids are stored and migrated, with the bar that rolling the deploy back leaves stored decisions readable"
  - "Layout of the added ids on the change request page, as long as each change approval with added scenarios lists their ids, labelled as added after the approval"
  - "Performance: the check reads only the reference version and its deltas, and must not raise the upload or push limits that exist today"
links:
  threads: ["https://ampcode.com/threads/T-c7dfff2d-e2c1-473d-b24d-5ff1526f7f0b"]
---

## Why

A build sometimes needs a scenario the planner did not write, such as a Must for an edge of an existing requirement that only shows up in the code. Today that sends the change back to the person: the server credits the change approval to an intent set only when its `qa-scenarios.md` is byte-equal to the approved one, and an archive push must carry those same bytes. On change request #11 one added covering scenario cost a re-approval round of more than four hours.

The change decides what a person's approval covers, so the rule has to stay narrow.

## Context

Two server gates enforce byte equality today:

- The archive push (`check_base` in `app/lib/good_flows/stored_changes.ex`, around line 544) refuses a `qa-scenarios.md` that differs from the `approved_version`'s, with 422 on `files.qa-scenarios.md`. A change in `in_progress` or later also refuses ordinary pushes (`change_locked`), so the archive push is the build's only way to send a new set to the change.
- The change approval credit (`change_approval/3` in `app/lib/good_flows/scenario_sets.ex`) records an `approve` decision with channel `change` only when the uploaded content equals the approving version's file (`content_differs` otherwise).

The server parses only a set's front matter on upload, and stores each scenario's section digest as the client sends it, unchecked (qa-scenario-sets: *Section digests match the scenario IDs*). `GoodFlows.ScenarioSets.Sections` is a port of the CLI's section rule that only the dashboard uses today. The server's change validator (`stored_changes/validator.ex`) already parses delta requirement headings.

`approved_version` stays set through `in_progress`, `in_review` and `done`. A change can have an archived version and no `approved_version` when it was stored before states existed, or when it moved out of `in_progress` or `in_review` after an archive push.

The goodflows CLI sends `"approval": "change"` on every intent upload to a change request linked to a change, and describes the credit as applying to the file of the version the approving move named. The later change in agoodway/goodflows builds on this contract: a build that adds covering scenarios uploads the new set and gets `change_approval.recorded` true with `added`, then archive-pushes the same file. goodflows 0.18.0's `change archive` also refuses, on its own side, a `qa-scenarios.md` that is not the approved version's bytes, so that change has to relax the CLI's check to match this one.

## Approaches

Server-side, client-side and dropping the idea were weighed in the planning thread T-67fc4b0b. tbrewer picked server-side, so the server accepts additive sets and credits the change approval to them. The skills-only option, where the person approves the set in gf-change-land, keeps a human step that G1 removes. Dropping the idea keeps today's re-approval cost.

Within server-side, D1 records how the server decides that a set only adds scenarios, and the option it rejected.
