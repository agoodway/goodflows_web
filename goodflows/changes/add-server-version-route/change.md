---
format: goodflows-change/2
id: add-server-version-route
size: small
door: one_way
capabilities: [server-version]
depends_on: []
links:
  threads: ["https://ampcode.com/threads/T-01a2b7fd-304e-738c-8a26-a366aa651c5b"]
goals:
  - {id: G1, text: "Anyone, or any tool, can ask a GoodFlows server which version it is and which goodflows CLI versions it supports"}
  - {id: G2, text: "The answer stays true as the server changes, so a tool can base upgrade advice on it"}
non_goals:
  - {id: N1, text: "A maximum CLI version, or a list of supported versions"}
  - {id: N2, text: "Reporting which goodflows release's change validation rules the server applies"}
  - {id: N3, text: "Git tags for server versions"}
  - {id: N4, text: "The CLI's doctor command and the gf-update skill, which a later change in agoodway/goodflows covers"}
  - {id: N5, text: "Versioning the MCP tools; a separate change can give the MCP server a real version of its own"}
anti_goals: []
decisions:
  - id: D1
    question: Where does the server advertise the CLI versions it supports and its own version?
    answer: In a dedicated route, GET /api/v1/version
    by: user
    why: tbrewer asked for a route that advertises supported CLI versions, then for the server to have a version too. A server without the route answers 404, which itself says the server is older than this change.
    rejected: [extra fields in the API description, GET /api/v1/cli-versions]
  - id: D2
    question: Who can read the route?
    answer: Anyone, without an API key
    by: user
    why: "Accepted recommendation: a tool can report the version even when the caller's key is wrong. It exposes a private repository's commit id and build time, but no code."
    rejected: [require an API key]
  - id: D3
    question: What does the response hold?
    answer: "A data object with exactly version, commit, built_at and minimum_cli_version"
    by: user
    why: "Accepted recommendation: the data wrapper matches the server's other routes, and the commit tells apart builds that share a version."
    rejected: [the app's fixed 0.1.0, leaving out the commit and build time]
  - id: D4
    question: Which version does the server start at?
    answer: 1.1.0, and the API description shows the same number
    by: user
    why: "Accepted recommendation: the API description has always said 1.0.0, so starting there would make old and new servers look alike."
    rejected: [1.0.0]
  - id: D5
    question: When does the server version change?
    answer: Only when the API does. An addition raises the middle number and resets the last to 0. A breaking change or a higher minimum CLI raises the first number and resets the others to 0. A fix that leaves the API alone does not change the version.
    by: user
    why: tbrewer chose this over a new version for every deploy.
    rejected: [a new version for every deploy of new code]
  - id: D6
    question: What does the server advertise about supported CLIs?
    answer: One minimum version. That release and every newer one are supported. A release is unsupported when the server refuses, or answers in a way the CLI misreads, a server command that release has; lacking a newer command does not make it unsupported.
    by: user
    why: "Accepted recommendation: a list or a maximum would need a server deploy for every CLI release."
    rejected: [a list of versions, a minimum and a maximum]
  - id: D7
    question: What decides the minimum, and where does it start?
    answer: It starts at 0.17.0. It rises only when a server change breaks that release, and a person approves the raise.
    by: user
    why: "Accepted recommendation: every command tested works in 0.17.0 and in each newer release. Context has the results."
    rejected: [a number picked by hand, raising it as releases age]
  - id: D8
    question: Does the server refuse a CLI older than the minimum?
    answer: No. The minimum is advice only.
    by: user
    why: "Accepted recommendation: refusing old CLIs would stop teams' CI the moment the minimum rose."
    rejected: [refuse requests from older CLIs]
  - id: D9
    question: What keeps the minimum true?
    answer: Every goodflows run ci runs the released minimum CLI against the server through uploading a run, opening and pushing a change request, reading its verdict and review, uploading scenarios, and creating, pushing, pulling and approving a change
    by: user
    why: "Accepted recommendation: a server change that breaks the minimum CLI fails before it merges."
    rejected: [a documented release step, running the check only when API code changes]
  - id: D10
    question: What catches an API change that forgot its version?
    answer: goodflows run ci fails when the API description's routes or fields change and the version does not. Changes to its wording do not count.
    by: user
    why: "Accepted recommendation: this covers the main risk of not raising the version on every deploy."
    rejected: [rely on reviewers]
  - id: D11
    question: What does the route report for a commit or build time the server was not given, or that is malformed?
    answer: null for that field, with the rest of the response unchanged
    by: agent
    why: A development server has neither, and a guessed value would mislead someone reporting a problem.
    rejected: [fail to start, leave the field out]
  - id: D12
    question: May a response be cached?
    answer: No, it is sent with Cache-Control no-store
    by: agent
    why: Production sits behind a CDN, and a cached answer after a deploy would name the old server.
    rejected: [a short cache lifetime]
  - id: D13
    question: How can fields be added to the response later?
    answer: The API description tells clients to ignore fields they do not recognize
    by: agent
    why: Released CLIs will read this response for years, so an addition must not break them.
    rejected: []
  - id: D14
    question: What does the minimum CLI check do when it cannot get the release?
    answer: It fails and is never skipped. It runs only a release archive whose published SHA-256 matches, and may reuse a verified copy it already has.
    by: agent
    why: A skipped check reads as a pass.
    rejected: [skip with a warning]
  - id: D15
    question: Which server and key does the minimum CLI check use?
    answer: Only a loopback server of the commit under test, with its own data and a key made for the check. It never reads the caller's GOODFLOWS_URL, GOODFLOWS_API_KEY or ~/.env.
    by: agent
    why: CI runs with the production URL and key set, and the check creates change requests and changes. The CLI also reads ~/.env after a 401.
    rejected: []
  - id: D16
    question: How is a person's approval of a higher minimum enforced?
    answer: goodflows/review-policy.toml gets a path rule with outcome needs_review for the file that holds the minimum
    by: agent
    why: The policy already sends migrations and auth code to a person this way. The rule takes effect once an owner or admin stores the policy on the server.
    rejected: [rely on reviewers noticing]
  - id: D17
    question: How does an image learn its build time?
    answer: From a BUILT_AT build argument beside today's GIT_SHA, each kept as an environment variable of the same name
    by: agent
    why: Deploys already pass GIT_SHA this way. A time computed inside the build could come from a cached layer.
    rejected: [compute the time inside the image build]
  - id: D18
    question: What does the version check compare a commit with?
    answer: Its merge base with origin's default branch. On that branch itself, a merge commit is compared with its first parent, and any other commit passes with nothing to compare. When the check cannot read the commit it needs, it fails.
    by: agent
    why: A branch behind main would otherwise fail for API changes it did not make. A fast-forward lands several commits that already passed together on their branch, and comparing them one by one would fail correct code. Two branches can still each raise 1.1.0 to 1.2.0, and the check then fails on the second one's merge commit.
    rejected: [compare with the tip of the default branch, compare every commit on the default branch with its first parent]
  - id: D19
    question: Which edits to the API description count as wording?
    answer: Descriptions, summaries, examples, tags, titles, operation ids, schema names, the server address and the order of entries whose order has no meaning. Everything else counts as routes or fields, including types, formats, limits, enum values, required fields and response statuses.
    by: agent
    why: Those are the parts a client's requests or parsing can depend on. Operation ids and schema names come from the server's module names, so counting them would raise the version for a refactor.
    rejected: [count only added and removed paths and properties]
  - id: D20
    question: Can the minimum go down?
    answer: Yes, when an older release is shown to be supported. That counts as an addition, so it raises the middle number of the server version, and it needs a person's review like a raise.
    by: agent
    why: A minimum found to be too high would otherwise keep telling people to upgrade for no reason.
    rejected: [only ever raise it]
  - id: D21
    question: What is "the API" that the version follows?
    answer: What the OpenAPI document describes under /api/v1. MCP tools, OAuth scopes and web pages do not raise the version, and the MCP server keeps its own version. The version route's description says that the version does not cover MCP tools.
    by: user
    why: "Accepted recommendation: the version answers whether a CLI works with this server, and the CLI does not call the MCP tools. tbrewer settled the MCP tools and the line in the description; leaving out OAuth scopes and web pages is the agent's fill, for the same reason."
    rejected: [count MCP tools and OAuth scopes too]
  - id: D22
    question: What does the version check compare when the checkout has uncommitted changes?
    answer: The working tree with the merge base of HEAD and origin's default branch, which is HEAD itself when HEAD is on that branch
    by: agent
    why: A developer sees the failure before committing instead of after.
    rejected: [ignore uncommitted changes]
  - id: D23
    question: What does the minimum CLI check accept as the release?
    answer: An archive it already verified, reused without a request once it matches the published SHA-256 again, and only a program that reports the version the check asked for
    by: agent
    why: "Found while building: the requirement stated neither the reuse, which D14 allows, nor the version comparison. A matching archive can still hold another version's program, and the check would then test the wrong CLI."
    rejected: [download the release on every run, trust the archive's name]
  - id: D24
    question: Which failures to get the comparison commit's API fail the version check?
    answer: All of them. The check fails when it cannot find the commit, read it or build it, and a dependency it cannot fetch counts as a failed build.
    by: agent
    why: "Found while building: the check builds the comparison commit to read its API, and D18 and the requirement named only a commit it cannot read. A check that passed without that API would hide an API change."
    rejected: [pass with a warning when the commit does not build]
left_to_builder:
  - Where the server version and the minimum are kept, as long as each has one source that the route, the API description and the CI checks all read, and raising only the version does not touch the file D16 sends to a person
  - The CI checks' job names and structure, as long as both run in the ci workflow, runs in two checkouts on one machine do not collide, a stuck server or CLI fails the check within 10 minutes, and the two checks together add at most 3 minutes to a warm goodflows run ci --env orb
  - How the check compares API descriptions, within D18 and D19
  - The instructions for building an image and for deploying, as long as both pass GIT_SHA and BUILT_AT, and the deploy instructions compare the live route with the deployed commit
  - Wording of errors a person reads, as long as each names the input or state at fault and what to do next
  - How each requirement is tested, as long as breaking the behavior of any Must scenario fails an automated test
---

## Why

People run goodflows CLIs and skills that are out of step with the server they use, and nothing tells them which side is old. tbrewer wants a skill that diagnoses this and helps people upgrade. That needs a server that can say what it is and which CLIs it supports.

## Context

The server has no usable version today. The app is always `0.1.0` and the API description always says `1.0.0`. Production deploys pass `GIT_SHA` into the image, but no server code reads it, and nothing passes a build time. The API description and its docs page are the only `/api/v1` reads that need no key.

Old CLIs can blame the wrong side. When `change pull` fails on CLI 0.16.0 against today's server, it says to update the GoodFlows server, although the CLI is the old side.

Past releases 0.7.0 to 0.20.0 ran against a local server at 71e3f4c:

| CLI | Result |
|---|---|
| 0.17.0 to 0.20.0 | Every server command tested works |
| 0.11.0 to 0.16.0 | `change push` and `change pull` fail |
| 0.10.0 | Everything tested works; it has no `change push` or `change pull` |
| 0.9.0 | Cannot open a change request linked to a change |
| 0.7.0 and 0.8.0 | Uploading and listing runs works; they have no change request commands |

Those runs did not cover cache transfers, verification run uploads, registering webhooks, archiving or a full merge, and neither does the check in D9. A break there could leave the minimum too low. CI also proves only that the version rose, so a reviewer still checks that the right number did.

`add-deployment-external-id` and `add-change-types` also add to the API. They do not touch this capability, so the three land in any order, and each one that lands after this change raises the version. `add-review-policy-mcp-tools` adds only MCP tools and an OAuth scope, so it does not.

## Approaches

- A version route that names the server version and the minimum CLI (picked). It costs a version to maintain, and CI carries most of that.
- A version route that names only the commit. It needs no upkeep, but a commit cannot say which server is newer or what it supports.
- No server change, with the CLI inferring support from the routes in the API description. It cannot detect a server that has moved past the CLI.
