---
format: goodflows-change/2
id: add-service-orchestrators
size: project
door: one_way
capabilities: [service-accounts, review-policy, orchestrator-decisions, service-webhooks]
depends_on: []
links:
  threads: ["https://ampcode.com/threads/T-2e379f89-39bd-4a90-b9d1-6d05d0719e6e"]
goals:
  - {id: G1, text: "Connect Grok Bot through OAuth without a bot login and control what it can do on each project"}
  - {id: G2, text: "Let the bot register and maintain its own routine webhook without reading its key"}
non_goals:
  - {id: N1, text: "Static service keys, machine client credentials and service access to REST"}
  - {id: N2, text: "Running Grok routines or performing Git merges inside GoodFlows"}
anti_goals:
  - {id: A1, text: "The bot inherits the approver's authority or another project's data"}
  - {id: A2, text: "A routine key appears in chat, MCP arguments or logs"}
decisions:
  - id: D1
    question: Who acts for the connector?
    answer: A service membership without login, authorized by an owner or admin through OAuth. Grants survive that person's departure.
    by: user
    why: "Accepted recommendation: automation belongs to the organization. The approving person and the actor must be distinguishable."
    rejected: [personal bot login, grant bound to the approving person]
  - id: D2
    question: What can a new bot do?
    answer: Nothing until assigned and connected. Default each project to read only. Orchestrator is the only other role. Require fresh consent after role changes.
    by: user
    why: "Accepted recommendation: one bot can review one project and only observe another."
    rejected: [account-wide access]
  - id: D3
    question: Which writers control the orchestrator?
    answer: All policy writers enforce the same atomic assignment and revocation rules. A replacement removes the outgoing bot's access to that project.
    by: user
    why: "Accepted recommendation: a CLI or MCP policy edit must not leave a former bot with decision rights."
    rejected: [dashboard-only enforcement]
  - id: D4
    question: What happens to a prior orchestrator's recorded merge approval?
    answer: Preserve it under its original author. Require a person to approve the merge when it no longer counts. Never transfer it.
    by: user
    why: "Accepted recommendation: a handoff is not approval of outstanding work."
    rejected: [rewrite the approval]
  - id: D5
    question: How does an admin review access?
    answer: Use the approved split view above 720 px and the guided consent and stacked management view at or below it.
    by: user
    why: "Accepted recommendation: show identity and authority together where space permits."
    rejected: [compact form]
  - id: D6
    question: Who owns a subscription?
    answer: Its registering OAuth grant and project. Offer register_webhook, list_webhooks and delete_webhook under mcp:webhooks. Exclude the bot's own events.
    by: user
    why: "Accepted recommendation: refresh must keep delivery working and revocation must stop it. A bot should not wake for its own answers."
    rejected: [ownership by access token]
  - id: D7
    question: Where can events go?
    answer: Allow Grok routine endpoints and additional destinations approved by admins.
    by: user
    why: "Accepted recommendation: a connector must not export events to arbitrary receivers."
    rejected: [any public URL]
  - id: D8
    question: How does a subscription start?
    answer: Use a single-use 15-minute key page for secure fill or a person. Require a successful ping before sending events. Retry transient failures and let the caller recover from rejected keys.
    by: user
    why: "Accepted recommendation: Grok can read the URL and rotate the key but the live test returned only a secret name."
    rejected: [pass the key as a tool argument, activate before testing]
  - id: D9
    question: Which projects can one connection reach?
    answer: One service account per grant, with one or more explicitly selected projects. Choose permissions and revoke access independently per project. New assignments and expanded roles never widen an existing connection.
    by: user
    why: "Accepted recommendation: Grok shares connectors across bots on one account. A single connection can serve several projects without giving each the same powers."
    rejected: [one project per grant, automatic access to all assignments]
  - id: D10
    question: How should setup handle collisions, rotation and delivery failure?
    answer: Isolate service subscriptions from REST, reject cross-owner collisions, allow exact additional URLs and pause on replacement. Use the existing delivery retry window and require HTTP 200 for the ping.
    by: agent
    why: A stale probe or queued delivery must never activate or disclose events to a different destination or key.
    rejected: [reuse an unverified subscription, accept redirects]
  - id: D11
    question: How do consent, token scopes and revocation interact?
    answer: Start projects, decisions and webhooks unchecked. Report the union of live project scopes in OAuth responses but enforce each project separately. Losing the last project ends the grant. Suspension preserves assignments but ends all grants. Personal consent omits webhooks and keeps eligible scopes.
    by: agent
    why: OAuth reports one scope list. Treating it as authority would let a reader act as orchestrator elsewhere.
    rejected: [account-wide scope checks, dormant grants that can regain access]
left_to_builder:
  - Choose isolated verification helpers for scenarios 3 and 7. Support removing only the run's disposable approver membership, preserving the seeded owner and teammate, and delaying a scripted loopback response by five seconds. Expose no production controls.
  - Choose storage and rollout so existing users, OAuth grants, policy history and REST hooks keep working. Enable service access only when all serving nodes enforce it.
  - Choose internal structure and UI wording. Each error identifies the input or state at fault and what to do next without disclosing secrets or other tenants.
  - Choose automated tests so breaking the behavior of any Must scenario fails a test.
---

## Why

Today someone has to register a routine by hand and keep the registering person's key active. When that person leaves, a project can lose the notifications its builders rely on.

## Context

GoodFlows already checks an OAuth token against an account MCP resource and a member. The policy names one user. The tool that lists projects currently returns the account's active projects. REST webhooks depend on the registering API key. Existing builders compare the recorded merge approver with the current policy.

Every bot on one Grok account can use its connected accounts (https://docs.x.ai/grok-bot/computer-and-apps). Separate connector labels help route calls but cannot isolate bots. GoodFlows attributes a call to the authorized service identity.

Grok documents OAuth with PKCE and refresh at https://docs.x.ai/grok-bot/mcp. Its actual callback and the ability to fill a routine secret into another site's form still need a live check. The attached prototype uses sample data and simulates the ping.

## Approaches

Extend the existing consent flow with a choice of actor. A pasted bearer key needs separate MCP authentication and manual rotation. A separate principal type like Goodbase's would also require changing the membership references on decisions and events. A non-login membership keeps those references while requiring explicit project checks on every service request.
