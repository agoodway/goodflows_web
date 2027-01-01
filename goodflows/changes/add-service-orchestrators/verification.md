---
format: goodflows-verification/1
change: add-service-orchestrators
base: 8a611a8a0e346ea4d673dd9fe1cb7c62a4b50deb
deltas:
  "orchestrator-decisions": 4c948c460bead7525198e368b76123f9f7d13d3da2a48bfd7d113f9d678e1b06
  "review-policy": a1f9612354b67031ea16df73652b35440b972c43878cc188818f4cd6aeb2cc60
  "service-accounts": e0f6372b85945b16d1e98eb3ec0cbb93263f28b31117525a6179ee3aeda2dbb5
  "service-webhooks": a867f3f3331439f9205c8ddbb6f34e056b4c6e16502f2e26c36f9dccda603503
files:
  ".agents/skills/deploying-goodflows/SKILL.md": d2e503434a82b2e2d7bc29c1c18397b1bb885bedbe5e98d6555e626b732e71cd
  ".agents/skills/verify-goodflows/SKILL.md": 306dafd2fc1095efd272be28bb48ba26fb587e6640e7dc8a7aac645e5d4a4e89
  ".agents/skills/verify-goodflows/scripts/control-goodflows": 14ba6c08f6e4f300e2a98bc5ea328481ade7e38189bad1538479ab4e351cacf1
  ".agents/skills/verify-goodflows/scripts/webhook-receiver": bfecad1187fdcedc8c75d96b0ea15b51388ad03f4bc083754beeaa75f8399059
  "app/config/config.exs": 13d2bb2893ef5ea3c85202eaa03e93994a7979503224b59707812f53fb8f0960
  "app/config/runtime.exs": a54edaf1d4cff49932343e76297dc7b24d1d041c638dbc6b873d9e7b536e956d
  "app/lib/good_flows/accounts.ex": 9fcec911fc2889732d81c83193ad68d50bbe88e6cb2b87b4647e218055ec473d
  "app/lib/good_flows/accounts/user.ex": 170748280932b2e28c75b1c82916a2ce1773f89e0a5b0e4ec7289110f0f59497
  "app/lib/good_flows/mcp/authorization.ex": 21f548b9cf0025348672bf9eaa57d064714b1edd0e736c9a0f0aeac61d6cc491
  "app/lib/good_flows/mcp/current_tool.ex": a5d32a06428ec5d0b360cfd444461ac4c2a6f1fcf085cbdf5a8da79f9bf0c22e
  "app/lib/good_flows/mcp/result.ex": 78ee837703d4efe02d0b1074f4e427d7e7f947e14327e49a27151322711bce60
  "app/lib/good_flows/mcp/scope.ex": 1c823bdaa739735a37eb9e93405c5a6f2af0d442d9426b844384f17634cadf29
  "app/lib/good_flows/oauth/token_resource.ex": 2c2775b01511beaf7d675052aadd752df8b5c77bd27aee7ea8d91bd03c85e807
  "app/lib/good_flows/orchestrator_decisions.ex": c895e21373e469f387ec06fd578c869825bf4a94e254bd73f1ab023e8f6e77d7
  "app/lib/good_flows/projects.ex": f1fe26ec657a7b4001e33e7e6fcbd813162890e036026d7a15e783906dbad2e4
  "app/lib/good_flows/release.ex": b2b6e875de224aea72225e73856cbb168ae82cdc0d5fd9bd88c0920658fd7f4a
  "app/lib/good_flows/review_policies.ex": d9bbab5b27041d59d182d43fd927509a70b6d21d71f725746ee0083912cae053
  "app/lib/good_flows/service_accounts.ex": ac88fab3e20265820c115134b07b8d383b3c616f91a953102c1c7f6c39d9ba97
  "app/lib/good_flows/service_accounts/access.ex": 51686e1812d927a9a5872b009a40a80df052e4dcb1973f0a098586f3135b4aa8
  "app/lib/good_flows/service_accounts/activity.ex": a8f9de33d51c098eedbe78339c334c3dbee256ca9e1be4ad201cb400e51975b7
  "app/lib/good_flows/service_accounts/assignment.ex": 7267536c0cf35698db12ea910e1404359bae375fd1676deb2810686e6f0bbb90
  "app/lib/good_flows/service_accounts/grant.ex": 24b95f7d1c702421ea5f5099af88510d542d6c043aa53a9b2dbb9b03112960d2
  "app/lib/good_flows/service_accounts/grant_project.ex": 9dc486debe303fb61c148c905154310ae27737c6853e74a0c6139305fa71b6c2
  "app/lib/good_flows/service_accounts/service_account.ex": f1450d2af19ac50e014a119c665a905d3d5649f006f92abc6b3026545c955ea7
  "app/lib/good_flows/service_webhooks.ex": 413a377fdf052e9b5d8fcc957cd9b86434cfaca68dc0bc6ad46fa62d27934b5d
  "app/lib/good_flows/service_webhooks/destination.ex": 9278f25816e2b8c71a079c21a9771756a7aba5ba6f9fd6c58ed708fd12946ef2
  "app/lib/good_flows/webhooks.ex": b438b2e566e0e2cfab7b1e886daab263a1bc0a483cc98f8f886725e59f52284b
  "app/lib/good_flows/webhooks/dispatcher.ex": a4b4683a8fd1078f502643a8a7333bdb00f39d667aa53039912077e77009014f
  "app/lib/good_flows/webhooks/webhook.ex": 15e927454f0405991477ac745c2a00dda9ff7bf51619c0cc1f7ba47febc382d5
  "app/lib/good_flows_web/components/layouts.ex": 34aa1333a52c2cf7bc8c360dfd74d1259b0676dad40e1a5dc6e8dac305416634
  "app/lib/good_flows_web/controllers/api/v1/webhook_json.ex": a453597abbb04d8961c376bda29be5d008743eed913d69c9a74a253d17e99a9d
  "app/lib/good_flows_web/controllers/oauth/authorize_controller.ex": f0b8f02bf73f6c923a88d3ec8c29cd7d5cbeeaac2bd1dcdb91353a2f7c24ca0a
  "app/lib/good_flows_web/controllers/oauth/consent_choice.ex": 49821793e742becb35ddd2d7fc136702b7fbba999fc31ee34bd30ad815e15f3a
  "app/lib/good_flows_web/controllers/oauth/token_controller.ex": 11d1c9f20f1c0233a712fc3bcbce92a0e16a68ef7119dbb861aa1e6168c6df05
  "app/lib/good_flows_web/controllers/webhook_setup_controller.ex": 46ea112a3fc04fae2a1dcbd92efdedcad53e9202060f482b6d8cd8a1b837c839
  "app/lib/good_flows_web/controllers/webhook_setup_html.ex": 4d73f40e17d55e6d8a1475c2f8dd3c2130ec6fc65e14fa0ef1b31cab7cb54f91
  "app/lib/good_flows_web/controllers/webhook_setup_html/page.html.heex": 87e2bedd80b32219a548c0239aa43f5d87fefc2deab2d617b74e540d577ccd16
  "app/lib/good_flows_web/endpoint.ex": 0de314400095aa5490959e99402c2ac10222d62cad2e36bb5cb5ed4c443cfc8f
  "app/lib/good_flows_web/live/change_request_live/show.ex": ba1e14d6585c5ddd81d66e71b06b342d4e6900f051b168d56aa5240ea15e3f1e
  "app/lib/good_flows_web/live/how_to_live.ex": 749220c9f15491bc655bacd6d913fb0624297037d91eb823f7c65fb22d255484
  "app/lib/good_flows_web/live/oauth/consent_live.ex": fbde5f7077df80d20cad15c1c2e5d8562c314a4d0b39daf439ba54370b56b0f5
  "app/lib/good_flows_web/live/service_account_live/index.ex": 8bf8785b04a89888fde783f6cafdc36fe968b1d91eb77f01cbe2edb81d1a6123
  "app/lib/good_flows_web/live/stored_change_live/actions.ex": 16ff68616d83138c758d4442285e8863977c46a3180817827cd44afd00f037ac
  "app/lib/good_flows_web/live/stored_change_live/index.ex": 7ec131ebbe9e485752d120f2a69890abcb5617a76f038ae9ff7d8430007a1698
  "app/lib/good_flows_web/mcp/auth_plug.ex": d5edfea9f870b7d160c093e594cfc2dbb2ffc875d12fd392d09256936c5703b7
  "app/lib/good_flows_web/mcp/error.ex": 433925215c2b4b0e067573d4efbe4daa56f19743ff1837fa7b9b0c72d649ffc1
  "app/lib/good_flows_web/mcp/tools.ex": 45928d35411018c83bea5df271b304c343be2f0fcaba3a3bd0e21bd2f6024547
  "app/lib/good_flows_web/plugs/sentry_context.ex": c95d6b9083d9223c85e49c9ad1edab86568c06f1dbd20e97863a499f3b8e62a0
  "app/lib/good_flows_web/router.ex": af982f2829f16d1c43f0b29ec2ca5a3808e3dff9825a48c836668150df8d3389
  "app/priv/repo/migrations/20270101090000_create_service_accounts.exs": 61a15ff3f092c31b57058f8321207a5791dbce79985ab4c5cc30be1f8a74e94e
  "app/priv/repo/migrations/20270101100000_create_service_webhooks.exs": 1a7fc4ee63ab0ed87578396c87891c1bd150e117b1c9d981dac5cfc80a27bcdf
  "app/test/good_flows/mcp/mcp_archived_project_test.exs": bf5eeb273ae81b36a5b9774f2ea1be65768cbdcbe44153228067cc6fbb7eac4d
  "app/test/good_flows/mcp/mcp_service_accounts_test.exs": a4c88e80039c202c283697d862ac0ede2a6f8eb4566a54c3e54d9222b227731a
  "app/test/good_flows/mcp/mcp_service_decisions_test.exs": b25788b9b3dc971e10537b1c653cbd329731dcd9066a143006ddc67559c20cf4
  "app/test/good_flows/mcp/mcp_service_policy_test.exs": 57e8a0e784f0f6ff111a3b2ad44e1d00609d42277cfa527655b5388cb5661b00
  "app/test/good_flows/mcp/mcp_service_webhooks_test.exs": a8a041154cf2f870af9a07183189ebebea298a6ae0859f13b424e9c49e153d05
  "app/test/good_flows/mcp/mcp_tools_test.exs": 5a2771a52587147500d43db61dbcb78153bbd0ca2d1da48a9df44bfeed833e44
  "app/test/good_flows/mcp/mcp_verify_run_test.exs": 20373f3940f90850555f9eff57acefc69fa91ecf1c9c8bc572e34e082cccebbc
  "app/test/good_flows/migrations/create_projects_migration_test.exs": d7c49eb42768fc3bcb17bcbab873e72baed0cddc76392595e8db7965fa52e89b
  "app/test/good_flows_web/controllers/oauth_test.exs": a33e9da36903884a1ef282bd5b5f2d990428e2a9484ce7aeb7c5e88c9c2f682b
  "app/test/good_flows_web/live/how_to_live_test.exs": c2e2a6613c262dc4ba865964f0145cdf72a9dfedbd16392f8d89ab15a5b20ac5
  "app/test/good_flows_web/live/service_account_live_test.exs": 8acc5cf7b8d2294edab3bba5d1f515b39eb2c9864636e098f3b11e8c7613ae43
  "app/test/good_flows_web/plugs/sentry_context_test.exs": 73dfb2d28e5594c9d754ff9fb68f83cf041316af5917b8a8470edfc0614d7c4b
  "app/test/support/mcp_case.ex": 10e52cccd344b1686e5d97012a50657d85dc9912800b83acbad988e2c1c840c6
  "app/test/support/webhook_receiver.ex": 98773fa32a193c34e23a353a3f63c65cae57a60843411a5e33208de66f3085d4
open:
  - "Delivery respects the live grant | question | .goodflows/build/add-service-orchestrators/verify-bars-1.md | The approved \"A grant can end independently\" says archiving a project \"preserves entries and existing webhook delivery rules\", and REST webhooks keep delivering for archived projects. The build's D15 instead pauses a service subscription while its project is archived: it sends nothing, drops deliveries that come due, and resumes once the project is unarchived (the subscription is kept). Should service subscriptions of an archived project pause as D15 says, or keep delivering like REST webhooks? The answer also settles two related fixes: a verification ping that comes due on an archived project currently deletes the subscription, and setup links also refuse keys while the project is archived. | Recommend: pause as D15 says (an archived project is hidden from the bot's calls, so its events should not reach the bot either); keep the subscription and let its ping wait while archived, and state both in the requirement text"
  - "Every service call stays inside its grant | question | .goodflows/build/add-service-orchestrators/verify-review-1.md | While SERVICE_ACCOUNTS_ENABLED is off, refreshing a still-active service grant answers 400 invalid_grant \"the connection has ended\". OAuth clients then throw away the refresh token, so every bot needs new consent once access is back, and the old grant still owns its webhook URLs, so the new grant's registration is refused. Changing the answer is an edit to the OAuth token endpoint's wire contract on a one-way change. Should the token endpoint answer a retryable 503 temporarily_unavailable for active service grants while access is off, keeping invalid_grant for grants that really ended? | Recommend: yes, answer 503 temporarily_unavailable while access is off, and state it in the requirement"
  - "Policy and service assignments change together | question | .goodflows/build/add-service-orchestrators/verify-review-1.md | While service access is off (the release ships with it off), an admin can still create a service account and name it a project's orchestrator through the page or a policy write, which makes the human orchestrator's approve_merge refused while the bot cannot connect. The build will add a notice on the service accounts page. Should policy writes (page, REST, CLI and MCP) also refuse to newly name a service account orchestrator while access is off? That is a new refusal on a public API of a one-way change. | Recommend: yes, refuse with an error that says service access is off and to ask an operator to turn it on"
  - "test app/test/good_flows/mcp/mcp_service_decisions_test.exs::personal consent of mcp:webhooks, which the server supports / the server supports it | question | .goodflows/build/add-service-orchestrators/verify-review-1.md | The review would delete this test: it only checks that Oauth.scopes() contains mcp:webhooks, which both oauth_test.exs metadata tests already guard through the public endpoints. Delete it? | Recommend: delete it"
  - "Handoff preserves original merge authority records | question | .goodflows/build/add-service-orchestrators/fix-1.md | When approve_merge finds a merge approval stored by another member that no longer counts (the former orchestrator after a handoff), it returns that approval as a success, which reads like the successor inherited it. Changing this alters the public approve_merge tool answer (MCP and REST) on a one-way change. Should approve_merge answer a tool error naming the original author and saying a person's merge approval is needed, only when the stored approval has lapsed? | Recommend: yes, return that error only when the stored approval has lapsed, keep the idempotent success for the same author's retry, and state it in the requirement"
---

## What was verified

- **Spec to code.** Verify-spec round 3 checked the requirements that the round 2 repair touched against the code and the tests.
  - "A grant manages only its own subscriptions": `ServiceWebhooks.upsert!/5` refuses a matching REST or other-grant subscription as taken.
  - "A grant can end independently": `ServiceAccounts.end_all_grants/1` and `Release.end_service_grants/0` cover the operator ending every grant before a rollback.
  - The consent screen offers `mcp:decide` and `mcp:webhooks` only when the client requests them.
  - The two test files it ran passed, 45 tests with 0 failures, and it raised no rows.
- **Drift.** Verify-drift round 3 found no behavior without a requirement and no unrecorded delta edit. D18 and D19 are recorded as agent decisions and cited on their requirements.
- **Bars.** Verify-bars round 3 found that change.md differs from the approved version only by the agent decisions D12 to D19. It also checked the following:
  - The new consent test cannot pass on a page that failed to render.
  - The deploy skill's roll-forward step matches `config/runtime.exs`.
  - qa-scenarios.md is identical to approved version 7.
- **QA.** Verify-qa round 2 drove every Must scenario (1 to 9 and 11) through the verify-goodflows skill on one isolated instance, and every one passed. Its run folder is `.verify/goodflows/20270101T025032Z-b3d365b/`, and `goodflows cr validate` accepted it. It also checked these repairs in the running app:
  - the consent wizard at 720 px (two steps without an identity, focus moving to each step heading, and an aria-live step counter);
  - the notices shown above the steps;
  - a sibling grant's overwrite refused as taken;
  - entries ending with their grant.
- **Review.** gs-review round 1 confirmed 15 findings to fix. Each became a row, and fix round 1 fixed them. One test deletion went to a person and is listed under open. Rounds 2 and 3 each raised one finding in the deploy skill's rollback section, and fix rounds 2 and 3 fixed them. The round 3 fix was checked by reading the edited section.
- **Check gate.** Close round 1 found five credo `--strict` issues and 16 dialyzer warnings. The warnings came from a narrow spec on `Access.authorize_project/3` and one unreachable clause. Fix round 4 fixed all of them. `goodflows run ci --env orb` then passed on every job: compile, test, deps, format, credo, doctor, sobelow, dialyzer, api-version and minimum-cli.

## Not verified

- **Scenario 10 (Should).** It was not run because it needs a person with a Grok Bot workspace.
- **The service accounts page notice while service access is off.** It was not driven in the running app, because the verify instance always has access on and nothing turns it off. LiveView tests cover it.
- **gs-review round 2's single finding.** It was confirmed by reading the cited lines rather than by a second model.
