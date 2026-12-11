---
format: goodflows-verification/1
change: add-public-project-and-release-pages
base: 19854ca55b43cb9dac7573db3f0f89e6b8446bbc
deltas:
  "project-overview": 8c4c7ab29243117ec583440251156a40101409b1f879e62035effc9725699f7f
  "projects": 94769f2e1ae5dd601b7713b53f5535ab0f2ca97a41a515fcaba2ba3beca361c2
  "public-pages": fae0397fba06792eb6502c69979849083afe3f9997f0215768b94ab46420a9c4
  "releases": a30d73561463330c040a1bb6b0a06e3d2519d5944247d0307b8ba89504b4a007
files:
  "app/.env.sample": 7cf9d9e9e5d8a91e2690b87dddd6e2db96d34752c07a09f68742549b2b5f8934
  "app/assets/js/app.js": e7fae30e82db2b3c4059665b3c50022e23c243d8dfe4358a487f6b4c9d5b9ff0
  "app/config/runtime.exs": 98dff5cd5b9bbf4c18796670961d46b04470e05e3462ec68e96220d711dabe66
  "app/lib/good_flows/account_context.ex": 5ae73f81e63478fa180c3d0d0ce485a3d5092d286b3ac1b983765ca1ea01b8b8
  "app/lib/good_flows/application.ex": f0abd99c090f25c7711f6811b215cb789454fbd3620084fba701b521f370a3ae
  "app/lib/good_flows/projects.ex": 49a0b36fc2af91d008ed315f76dd571cb4d9d274bd23106504cb29ad059a277d
  "app/lib/good_flows/projects/project.ex": 9c6275285864adc56dabd1912704dbe28a88975b58e6e1f221ca6ae1fe80c18e
  "app/lib/good_flows/public_projects.ex": d2def9a90e1565a95c62f8021b86b719fcc578931fdef367778bb89c75f774b7
  "app/lib/good_flows/releases.ex": ed2061671845799ae542cce8b5fe6d65c11235e1a2841656aca361dab22c6d5e
  "app/lib/good_flows_web/components/core_components.ex": c55dc5b08f1048b704dc8fd898ff167f1a3e239f58740ac3b8cc9349436d84aa
  "app/lib/good_flows_web/components/layouts.ex": 620c192958d9ed754a5409cb6153c673fccbd34bf3921a6547acda4a4e65725c
  "app/lib/good_flows_web/components/layouts/root.html.heex": 8541e56d2412bc7b75b3c43db3733d34cd3fd305a0fafe9e8ede637e9c78c847
  "app/lib/good_flows_web/components/project_components.ex": 0408f2e2007143a5deaa6daa47067c15ae39cbf2e02abc8a8c080ab55a1c6864
  "app/lib/good_flows_web/components/public_release_components.ex": 4033e46e3ede298e809b917a4e5ce89a78bb450456f797ed91a531df1f2cfb38
  "app/lib/good_flows_web/controllers/api/v1/project_controller.ex": 217969610b1a6fe8465e90200bb0fe0b6f68763a6d30441590befe49ebdb440e
  "app/lib/good_flows_web/controllers/api/v1/project_json.ex": 2afe3e2a0032adfc608894ccda33626eeb93c300cfcb72e07bc75ea004dc10a1
  "app/lib/good_flows_web/controllers/public_atom.ex": 1354393fc3e7d509ea86d6d781de18ff7ab557fb021147735e13e5acb726c35a
  "app/lib/good_flows_web/controllers/public_controller.ex": 739d4b74531cc99c6d4ea523253b1157f902497f04dc9ec3a80d2cff4d31a806
  "app/lib/good_flows_web/controllers/public_format.ex": 390808b6f250730d3e9706682f38d8d59b9430d1207d5f59677fbbe329a57172
  "app/lib/good_flows_web/controllers/public_html.ex": 216df364d2ca94a2b1f9942c7e067b974f9d7a3e324e025632c2126322c25a7d
  "app/lib/good_flows_web/controllers/public_markdown.ex": 950bc6810ee539dfe8650ffdac7da491064a4cead033746ff7468f9dce44244c
  "app/lib/good_flows_web/controllers/public_page.ex": 4a68f6f45e5d762da97576d5fa46b26268a9bb2d6afa6d338deb4cd59fb933c3
  "app/lib/good_flows_web/live/project_live/index.ex": 1c64d6680b88d313c1bc7f9987576b5798513bb5ecf34e85319f3870269701b8
  "app/lib/good_flows_web/live/project_live/settings.ex": 010e0112ebc540a035a977e4e49f23b0d5e0007fc0b41b14eff2ec5d3083e043
  "app/lib/good_flows_web/live/project_live/show.ex": f10e9e899be40042ac6725a6c27927f4c2704bf59f488bbee5b09ee385b950c0
  "app/lib/good_flows_web/mcp/tools.ex": 13e7476db4ab7e3b66a0d18b55f2bf0660dd59e36356e4b6f6e4a59fe9ad239f
  "app/lib/good_flows_web/plugs/csp_nonce.ex": 5416f0429067737fc192d2f8dba09aa4a9f9314e3ef522789091b7f6ea47157a
  "app/lib/good_flows_web/public_download_limiter.ex": 64c588d60f12c0e6b1b5dbc0c044fae4a28c37084ac0b78457abd8b356e9b6e9
  "app/lib/good_flows_web/router.ex": 910a46d81405e5bb35157254f9f858a351b9f7ded7a0e8f8df5430577b9a9593
  "app/lib/good_flows_web/schemas/project.ex": d81a56f930eb832683c444735debb05fa90c6fc50362c51f762575c9e1df0ae7
  "app/lib/good_flows_web/schemas/project_request.ex": a6208ae7ed63ebcafef96daed4288dfcfb66bc50f149dfa938cecea1dee03732
  "app/lib/good_flows_web/schemas/project_update_request.ex": 0ea0339e9a8db35640a17f0720097c24beccc91802541a3b5a9f2606b27a7e99
  "app/lib/good_flows_web/schemas/release_request.ex": 01e5242d55e8eb1c61c2622095914888e4ae49d1c0aae31312e2fe9bd5b7d3a8
  "app/priv/repo/migrations/20261211213834_add_visibility_and_metadata_to_projects.exs": 25b9f88f9508b9d016252fbd00879da6fa2ce55b8dfc5fd98b9fadba1a8272c0
  "app/priv/repo/migrations/20261211214952_index_published_releases.exs": b7c6b61d5b6ddd9b0cda9611a01438a66f896fb78af2304bb217fd3a290f2dbf
  "app/test/good_flows/migrations/create_projects_migration_test.exs": cc8e34c3be20e1ed2da19006e615e0c890ccc87b8aedb51705e3d79f5a795cee
  "app/test/good_flows/projects_test.exs": 6e42d7ef88952c41648a5ebb0fd4fd911e285e3e3e95dc8880ed7124905d7ff2
  "app/test/good_flows/runtime_config_test.exs": 3d6e335be19c74c5a4b95d808ac83135d70cfd6663e29d113d225e2162be7d4c
  "app/test/good_flows_web/controllers/api/v1/project_controller_test.exs": 93d2c0ff4343dae7e33ecee6b61d7bda95019bbacd9eb7f11679562bac1eb04b
  "app/test/good_flows_web/controllers/api/v1/release_controller_test.exs": b79f3057a8f3517352496957ce7c60ea55a953babf1f5180389018ee2f2ff775
  "app/test/good_flows_web/controllers/public_controller_test.exs": 707f045e9895c5981e6dd8871f704628635ba362e563474628edaaa998f3730d
  "app/test/good_flows_web/controllers/public_representation_test.exs": f2299c7cd136a8ee645e9bb2fd4d60be3af6040f87199e834bdbb922f3a7c325
  "app/test/good_flows_web/live/project_live/settings_test.exs": a5d8194fa102b08eff021ff7baf62377fb750a575b902953031d3aa29c441194
  "app/test/good_flows_web/live/project_live/show_test.exs": a84edbcdd22668037c4ec8cc480ba779bd1a857584c009b42b14d23de9550227
  "app/test/good_flows_web/live/project_live_test.exs": 0fa80a04c1c74dacec450be83b8fc7159380ce6c6f0488068684d40c64c1485f
  "app/test/good_flows_web/public_download_limiter_test.exs": 3907ae9ec712bb92d465a348705a059b4ab1e0ab0484cfcb0ea95521b9a9daf3
  "app/test/js/copy_button.test.mjs": 840983655b5098ad4daa58159df49b8b674d31a1cff88d329cb2162c54d8760e
  "app/test/support/object_store_fake.ex": fa6a5e29aebb4c4889212cae3db515723707cef558a63d9e843e3ab14531b2c7
open:
  - "Public latest release route | question | .goodflows/build/add-public-project-and-release-pages/verify-spec-1.md | How should existing lowercase latest releases get stable detail and file links? | Recommend: Use /releases/by-version/latest and its /files/:name child only for the legacy literal, preserving bare latest as the newest selector."
  - "Content negotiation and discovery on public pages | question | .goodflows/build/add-public-project-and-release-pages/verify-drift-1.md | Should we specify the existing error bodies? | Recommend: Negotiate 400 via Accept with a plain-text fallback and use plain text for 406."
  - "Public file downloads redirect to presigned GETs and are rate limited | question | .goodflows/build/add-public-project-and-release-pages/verify-drift-1.md | Should the contract explicitly cover 404 caching? | Recommend: Specify no-store for every file route response as implemented."
---

The spec and drift reviews compared the API, settings, and public routes with the approved decisions. They found a legacy release URL collision and two details missing from the HTTP contract. The open questions above cover those findings.

The production review found that an old settings form could publish metadata after another admin changed visibility. The save now locks the project row and rejects stale submissions. The follow-up review checked that fix, quoted Accept parameters, Markdown escaping, and the Atom response type. The test review checked discovery links, enclosures, file bytes, and empty states.

All nine Must scenarios passed against an isolated local instance. They covered project permissions, publication, the public formats, signed downloads, rate limits, and uniform privacy errors. Repeat this run at the clean pushed commit for server grading.

All eight local CI jobs passed, including 2,882 tests. Both clipboard tests passed separately with Node.
