---
format: qa-scenarios/2
source: intent
change: "add-service-orchestrators"
specs: uncommitted
review: null
scenarios:
  - id: 1
    name: "Create an identity without granting access"
    priority: must
    covers:
      - {capability: "service-accounts", requirement: "Service identities start without access", implied: true}
      - {capability: "service-accounts", requirement: "Project assignments bound consent", implied: true}
  - id: 2
    name: "Review the same grant on narrow and wide screens"
    priority: must
    covers:
      - {capability: "service-accounts", requirement: "Layout follows available width", implied: true}
      - {capability: "service-accounts", requirement: "Consent separates actor from approver", implied: true}
      - {capability: "review-policy", requirement: "The member chooses mcp:policy on the consent screen", implied: true}
      - {capability: "orchestrator-decisions", requirement: "The member chooses mcp:decide on the consent screen", implied: true}
  - id: 3
    name: "Separate project authority from the approving admin"
    priority: must
    covers:
      - {capability: "service-accounts", requirement: "Every service call stays inside its grant", implied: true}
      - {capability: "service-accounts", requirement: "Consent separates actor from approver", implied: true}
  - id: 4
    name: "Change orchestrators without transferring a merge approval"
    priority: must
    covers:
      - {capability: "review-policy", requirement: "Policy and service assignments change together", implied: true}
      - {capability: "service-accounts", requirement: "Project assignments bound consent", implied: true}
      - {capability: "orchestrator-decisions", requirement: "Handoff preserves original merge authority records", implied: true}
  - id: 5
    name: "Isolate webhook owners and destinations"
    priority: must
    covers:
      - {capability: "service-webhooks", requirement: "A grant manages only its own subscriptions", implied: true}
      - {capability: "service-webhooks", requirement: "Only approved destinations receive data", implied: true}
  - id: 6
    name: "Protect the first key and activate only after successful verification"
    priority: must
    covers:
      - {capability: "service-webhooks", requirement: "Registration creates a private setup link", implied: true}
      - {capability: "service-webhooks", requirement: "Verification gates activation", implied: true}
  - id: 7
    name: "Rotate without leaking a key or accepting stale success"
    priority: must
    covers:
      - {capability: "service-webhooks", requirement: "Registration creates a private setup link", implied: true}
      - {capability: "service-webhooks", requirement: "Verification gates activation", implied: true}
  - id: 8
    name: "Refresh and revoke a single connection"
    priority: must
    covers:
      - {capability: "service-webhooks", requirement: "Delivery respects the live grant", implied: true}
      - {capability: "service-accounts", requirement: "A grant can end independently", implied: true}
  - id: 9
    name: "Suspend and retire a service identity"
    priority: must
    covers:
      - {capability: "service-accounts", requirement: "A grant can end independently", implied: true}
  - id: 11
    name: "Remove one project without leaking scopes or stopping another"
    priority: must
    covers:
      - {capability: "service-accounts", requirement: "Every service call stays inside its grant", implied: true}
      - {capability: "service-accounts", requirement: "A grant can end independently", implied: true}
      - {capability: "service-webhooks", requirement: "Delivery respects the live grant", implied: true}
  - id: 10
    name: "Confirm Grok connector callback and secure fill"
    priority: should
    covers:
      - {capability: "service-webhooks", requirement: "Registration creates a private setup link", implied: true}
---

# QA: add-service-orchestrators

Use isolated verify-goodflows fixtures per scenario. Create active Acme projects alpha and beta. Unless testing creation, assign Pilot as alpha orchestrator and beta reader, allow ordinary questions and two-way merges and use disposable OAuth clients with PKCE. Use only synthetic keys and the scripted loopback receiver in development. Keep raw credentials out of evidence.

## Scenarios

### 1. Create an identity without granting access (Must)

1. As owner create Pilot with purpose Review changes and cancel project assignment. Compare management and creation with `artifacts/projects.html#sha256=aad88095ee87df1b9b6589a0a02a4d9d9827297c7f4a97ad5516aa64d4bbebc5` at 390 and 1024 CSS px.
   - Expect: The account has zero projects and grants, no login, and the list stacks only at the narrow width.
2. Try creating " pilot " as owner and creating another bot as the plain member.
   - Expect: Both fail and only one Pilot exists.
3. Assign beta with the default role and start service consent for Pilot.
   - Expect: Only beta appears for Pilot, with read access alone. No grant exists yet.

### 2. Review the same grant on narrow and wide screens (Must)

1. As admin request all scopes. Compare consent with `artifacts/projects.html#sha256=aad88095ee87df1b9b6589a0a02a4d9d9827297c7f4a97ad5516aa64d4bbebc5` at 720 px. Choose Pilot. Select alpha and beta, clear beta read, then restore it. Enable decisions only on alpha and advance to review.
   - Expect: Personal starts selected. No project starts selected. No policy box appears. Empty selection and an empty beta block approval. Decisions and webhooks start off on alpha and are absent on beta. Review names Pilot, the admin, both projects and the Grok sharing risk.
2. Resize to 721 px and back, allow and inspect the token response and grant.
   - Expect: Split view returns to step three without losing choices. One grant records alpha read, write and decide, beta read alone. OAuth reports read, write and decide.
3. Start a personal request for read and webhooks, leave optional boxes clear and allow. Repeat with only webhooks and all boxes clear.
   - Expect: The first token carries read alone. The second request cannot issue a code. Neither offers a webhook checkbox.
4. Start a new personal request for policy and decide, then deny. Try submitting the prior service choice with a plain member's consent request.
   - Expect: Personal scope choices remain independent. Neither denial nor tampering issues a code.

### 3. Separate project authority from the approving admin (Must)

1. Promote the disposable plain member with the verification role helper. Have that admin authorize Pilot on alpha with read and decide. Use an isolated verification fixture to remove only that membership, leaving the seeded owner and teammate intact. Refresh through OAuth requesting policy as well.
   - Expect: The grant still works with only the original scopes. The audit shows who approved it.
2. Call list_projects, get_change_request on beta, set_review_policy and the REST projects endpoint with that token.
   - Expect: Only alpha is listed. No beta data, policy update or REST access results.
3. Answer one ordinary and one risky open question on alpha with answer_question.
   - Expect: Only the ordinary answer persists. The event identifies Pilot via MCP, not the former admin.

### 4. Change orchestrators without transferring a merge approval (Must)

1. Record Pilot's approve_merge on an open alpha request linked to an approved two-way change. Open a dashboard replacement review for a second bot while Pilot has one grant covering both projects.
   - Expect: Review shows the old and new actors, affected grant count and policy version.
2. As owner change an unrelated limit with set_review_policy. Submit the stale dashboard replacement.
   - Expect: The stale save fails. Pilot and both project entries remain. The new limit persists.
3. Replace Pilot with the second bot using the current version through goodflows policy set. Repeat the same write.
   - Expect: One new policy version, the replacement assigned, Pilot absent on alpha, the same token denied on alpha and still able to read beta.
4. Connect the replacement and call approve_merge on that request. Inspect the stored approval and review page.
   - Expect: Pilot remains the original approver. The page calls for a person's merge decision.

### 5. Isolate webhook owners and destinations (Must)

1. Call register_webhook for alpha without mcp:webhooks, then with it against an unapproved loopback destination and a lookalike api2.cursor.sh.example.org URL.
   - Expect: No subscription or outbound call. Discovery lists the new scope but default consent does not grant it.
2. As owner approve one exact local receiver URL. Register it for question_asked with Pilot. Try its sibling path, then list, overwrite and delete the original using a sibling grant.
   - Expect: Only the original succeeds. The sibling sees no subscription. REST lists no service subscription.
3. Remove destination approval and submit the outstanding link. Delete the hook with the original grant.
   - Expect: No request reaches the receiver and the original grant now lists no subscription.

### 6. Protect the first key and activate only after successful verification (Must)

1. Register an approved receiver, open setup twice and submit two distinct disposable keys concurrently. Script a 503 then 200. Emit question_asked before the retry succeeds.
   - Expect: Only one key wins. Only bearer-authenticated webhook_ping bodies arrive before success. The early event never arrives.
2. After activation ask a different question, inspect list_webhooks, server and database logs, errors and activity, and replay the link.
   - Expect: Only the new event arrives. Replay fails. The listing shows active and 200. No key, setup token or private URL path appears in those outputs.

### 7. Rotate without leaking a key or accepting stale success (Must)

1. Re-register an active subscription twice with changed filters. Submit the earlier link, then submit the latest link after 15 minutes.
   - Expect: One paused subscription, no accepted stale submission and no event delivery.
2. Obtain a fresh link, submit a new synthetic key and use an isolated receiver fixture that delays its 200 by five seconds. Re-register before that response, then submit a different key to a receiver returning 401.
   - Expect: Late success cannot activate it. The page and tool show credential refusal and no events arrive.
3. Register again, submit a replacement key, answer 200 and emit a matching event. Inspect application and database logs, errors, listings and activity across every update.
   - Expect: Only the replacement authorizes delivery. No key, private path or setup token appears in those outputs.

### 8. Refresh and revoke a single connection (Must)

1. Activate a hook for question_answered and question_asked. Refresh the grant. Answer as Pilot and ask as a different member.
   - Expect: Only the member's matching event arrives, signed and authenticated.
2. Arrange a retry with 503 and a second pending setup link. Revoke this grant in the dashboard while refreshing. Try the resulting tokens and pending link.
   - Expect: No token works, no setup succeeds and no retry starts after revocation. A sibling grant still reads alpha.

### 9. Suspend and retire a service identity (Must)

1. Suspend Pilot with grants on both projects, then resume it and try both original tokens and refresh tokens.
   - Expect: Neither connection works. Both assignments remain and allow fresh consent.
2. Reconnect and permanently revoke Pilot. Inspect alpha policy and activity.
   - Expect: The new grant fails, the orchestrator is cleared, attribution remains and resume is unavailable.

### 11. Remove one project without leaking scopes or stopping another (Must)

1. Assign Pilot as orchestrator on both projects. Approve one grant with read and webhooks on both and decide only on alpha. Create gamma with a change and assign Pilot read access afterwards. Initialize a batch-capable MCP session (2025-03-26). In one batch answer ordinary questions on alpha and beta and call get_change with gamma's slug and change ID.
   - Expect: Only the alpha answer persists. No gamma data appears. list_projects returns only alpha and beta.
2. Activate distinct hooks on both. Attempt to delete beta's hook through alpha. Arrange an alpha retry and another pending alpha setup. Remove alpha from this connection, try the pending link and both projects on the existing session, refresh requesting all scopes, then emit matching events as another member.
   - Expect: All three assignments remain. Neither token reaches alpha. No alpha setup, retry or new delivery succeeds. Beta still reads and delivers, but cannot decide. Refreshed scope contains only read and webhooks. Only beta is listed.
3. Remove beta from this connection and try the latest access and refresh tokens.
   - Expect: Both fail. The connection has ended and no further beta delivery starts.

### 10. Confirm Grok connector callback and secure fill (Should)

This requires a person with a Grok Bot workspace and an approved test environment.

1. Connect the remote MCP endpoint from Grok Bot and authorize a disposable service account for two projects with read access.
   - Expect: The actual callback completes and list_projects returns exactly the selected readable projects.
2. Create a disposable routine and try secure fill at setup and after rotation. Check the ping and run history. If blocked, test manual entry on a fresh link and record secure fill as unverified or failed.
   - Expect: Secure fill activates the hook without exposing the key. A 200 confirms acceptance only. Run history separately identifies any started run.
