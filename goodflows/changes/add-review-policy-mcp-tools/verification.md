---
format: goodflows-verification/1
change: add-review-policy-mcp-tools
base: 739533b96108315b9344f6bdb5658cf7a9a8f63a
deltas:
  "review-policy": 7da250663de247782ac31121e71b80ff7f5b1a1cece87836d02ac14b23cf46ef
files:
  ".agents/skills/verify-goodflows/features/mcp-server.md": 194e11408454f89aa9f642cdaf0292df840c4fab89e202362aa5522bae231650
  "app/config/config.exs": 52d2c451fc5d356f6d27847c210b1f3ec7039d1e3dc0ee67ac3553331596b555
  "app/lib/good_flows/application.ex": 08ef4ee924254ddcc74825a744a926c1216e18dc42480767745bfb9390c4df81
  "app/lib/good_flows/mcp/authorization.ex": 3158ab5361e83c739cf64fd718d5c8a053e4f07c9eafb79e8e290d72c01a85d2
  "app/lib/good_flows/mcp/result.ex": 51b1b27e102424143dd50e5c8a5ba52cc20be0d807ca1d0efc55aca69bb1aa1d
  "app/lib/good_flows/oauth.ex": 40dc10f0e6b750bc9d48e8db6205e23f15b0ace74994ddf0950f7fa0646fc30e
  "app/lib/good_flows/oauth/provisioning.ex": 0fb1900a75a6fafb4ccfd96a6e0d1f442db67f3a611ee9565101d06a944e0cd7
  "app/lib/good_flows/review_policies.ex": 403fc318419c8a59e4f40ddd32eca66516008c559478becc915644e61dc2b3c8
  "app/lib/good_flows/review_policies/version.ex": 256b0720830b887cd221665a01daa42757b082022b8ce881b7416e3a25b0dfab
  "app/lib/good_flows_web/controllers/api/v1/review_policy_controller.ex": dc75936a7522be177fc4f38a90a1eb454ecf86b1f0c4a371e63e02db22f01bbf
  "app/lib/good_flows_web/live/how_to_live.ex": 4c6173b0d307add8c0d5623533d04888d94b3e26826e254738eb083fb0ecc1bd
  "app/lib/good_flows_web/live/oauth/consent_live.ex": fe675f5b86449c96bcb2ea4f32765ed5f554de75105bbec6455aecb743ff9943
  "app/lib/good_flows_web/mcp/auth_plug.ex": d28953cd2db251597a4b452e0ccb82771088b5bbdd1b8198630141423d286a07
  "app/lib/good_flows_web/mcp/error.ex": 1474efa244f097a8ef6b1d8daac5fbe0f3d6c6734c349e18b304a487ff0d2efd
  "app/lib/good_flows_web/mcp/request_meta.ex": 865d58903bd9b3f75392803d49f30118e64f6aafd598062e8a6d92dea5ad0eb3
  "app/lib/good_flows_web/mcp/tools.ex": 1fe4c2264d362c4734327daed50816322ecc2076738fd7252e2cb3284709328b
  "app/lib/good_flows_web/plugs/json_body.ex": 995a4bc834ea49cc807b4ea18f25d5f3f2ec5390945f7ab1c8a963ea869dbaae
  "app/test/good_flows/mcp/mcp_archived_project_test.exs": 670aa2f1b498b5826bcc5bf10dcb7db2e7f191e29de3c1015bcb6e10f41aa105
  "app/test/good_flows/mcp/mcp_oauth_test.exs": 8a22cdf97e0e1b9322465054f07e95dcc5d5541d31baaf31c68e9106781139f6
  "app/test/good_flows/mcp/mcp_review_policy_test.exs": 132c32d320f64e4afd194f1ddcf063d14ea956ecc77c80886f1af1fdd1370e25
  "app/test/good_flows/mcp/mcp_tools_test.exs": b6c944231c249e9a3c44a2bf86eda61bfc356b7f4f0fd0cfbfbd951fc3dec066
  "app/test/good_flows_web/controllers/oauth_test.exs": f0ee2912200bb7446c600ff98a4b2b53dd9ddbfda9c7a6762cd2a964462fd6ed
  "app/test/good_flows_web/live/how_to_live_test.exs": dedc6e18ad217cdd5acdbed0e5a3702caf5ae6b92ea2f98f5c3e6ffaca0322e7
open:
  - "MCP policy writes keep the API's input limits | question | .goodflows/build/add-review-policy-mcp-tools/verify-drift-1.md | The build added an exception to an approved requirement of a one-way change (D7): a call over the MCP server's own limits, 1,000,000 bytes for the request or 64 levels of nesting for the arguments, is refused before the tool runs and the refusal may leave out which argument was at fault. Keep that text? | Recommend: yes"
  - "Policy writes over MCP need the mcp:policy scope | question | .goodflows/build/add-review-policy-mcp-tools/fix-2.md | A refusal for a missing scope now also names the scopes the token already has, so a client that signs in again keeps them. No requirement says so. Add this sentence to the requirement? \"When the token has at least one MCP scope, the challenge of a request refused for a tool's scope SHALL name, in `scope`, every scope the request is missing and the MCP scopes the token already has, except that it SHALL NOT name `mcp:policy` when the request does not need it, and its description SHALL name only the missing scopes; a JSON-RPC batch counts as one request that needs the scopes of all its calls.\" | Recommend: yes"
---

# Verification of add-review-policy-mcp-tools

## What each verifier checked

- **Spec, round 1** (`verify-spec-1.md`). The verifier traced every requirement to its code and tests. The six MCP, OAuth, how-to and archived-project test files ran 60 tests with 0 failures. It found nothing.
- **Drift, round 1** (`verify-drift-1.md`). Every behavior a user or another system can see in the diff has a requirement that states it. The verifier searched the durable specs and found none that this change makes untrue. It raised one row for a person: the builder's D7 exception relaxes an approved SHALL on a one-way change. That row is the first open question.
- **Bars, round 1** (`verify-bars-1.md`). Only D7 (`by: agent`) differs from the approved change. D1 and D2 are followed, and A1 holds on every path the verifier traced. In a private copy, 25 mutants each failed at least one test. One mutant survived: removing `MergeQueue.run_scheduled()`. That code predates the change and no Must step observes it. The verifier also found a gap in the U+0000 test, and fix-1 closed it.
- **Review, round 1** (`gs-review-1.md`). Seven roles took part, with a second opinion on openai/gpt-6.3-astra. They raised five Should-fix findings and confirmed all five: caller `arguments._meta`, the archived-project test, the step-up challenge, the how-to note, and the `enqueue_failed` message. Fix-1 fixed all of them, plus bars-1 (`fix-1.md`).
- **Spec, drift and bars, round 2** (`verify-all-2.md`). The verifier broke each fix-1 fix in a private copy, and each break failed its test. The full suite in that copy ran 3573 tests with 0 failures. It found that a JSON-RPC batch challenge could leave out a held `mcp:policy` the batch needs (spec-1).
- **Review, round 2** (`gs-review-2.md`). The Elixir and Security roles found nothing. Fresh Eyes found two things. First, `previous_version: -0` is accepted over MCP as 0, while the API rejects it. The host dismissed this as below the reporting bar without a second-model pass. Second, the verify feature file was stale. Fix-2 fixed the feature file and spec-1 (`fix-2.md`).
- **Spec, drift, bars and production risk, round 3** (`verify-all-3.md`). A probe compared `Authorization.authorize/2` with the held sentence on 32,888 request and scope pairs. They agreed in every case except a token with no MCP scope. The code is right there and the sentence was reworded, so it is the second open question. Seven breaks of the fix each failed a test. Round 3's review was one reviewer on the host's model.
- **QA in the running app.** Round 1 (`verify-qa-1.md`) and round 2 (`verify-qa-2.md`) drove all three Must scenarios, and each passed. Round 3 (`verify-qa-3.md`) drove only scenario 3, plus the changed steps of `mcp-server.md`, and each passed. It recorded scenarios 1 and 2 as not run because the fix-2 repair did not touch what they check. Every token came from the real authorization-code and PKCE flow with the consent screen.
- **Full gate at close.** `goodflows run ci --env orb` passed all 10 jobs. The test job ran 3589 tests with `:slow` included, and every test passed.

## Not verified

- After fix-2, scenarios 1 and 2 were not driven in the running app. The last round drove only scenario 3. Their last passing run was round 2, before fix-2.
- No second model checked the `previous_version: -0` finding. The host alone dismissed it.
- One reviewer on the host's model did round 3's review, not the multi-role review of rounds 1 and 2.
- The first open question (D7) and the second (the challenge sentence) wait on a person, so the change is not archived.
