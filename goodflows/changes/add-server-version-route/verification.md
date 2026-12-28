---
format: goodflows-verification/1
change: add-server-version-route
base: 4041f293454f7182399f95c828dcaf60ec83b114
deltas:
  "server-version": c04615b8c432bc78f2ddb3ba3ff69cad4515752ac217a9efc6a04f3014c28bd3
files:
  ".agents/README.md": 005d35e686df1f339b8ea6df1b6e9944d102466d25ff1f17be66f0f93d92494b
  ".agents/skills/deploying-goodflows/SKILL.md": 4fdaa1288ce047fc2e5da00c30497d2db7e232d56864fd2ed24c0323ddfd6f6e
  ".agents/skills/run-ci-goodflows/SKILL.md": 64630b02d32e50d93eba7d2675d4f3ecccfaa89baa222859435ed89e8cfafe59
  "app/Dockerfile": df13bbfff5f156e385a2cf7d29128bb3fa9ababf570af486191d8d496ada9e28
  "app/README.md": 7a88c31a41b0d21ef1c0a6c01831e4eeded6703ab08a43ecec9d6db7be35d3cb
  "app/lib/good_flows_web/api_spec.ex": 3b411ac4a382f4cb4d3192b3d1572ce91d416049155ce42079c854b30f2a9718
  "app/lib/good_flows_web/api_version.ex": 45414aa8c64347c7d6cd4fd17e801c6258bcb7036af433fd08abeec0c3435975
  "app/lib/good_flows_web/controllers/api/v1/version_controller.ex": 16ce86cb4eea0c953d1b5029fb605b1dc9821fde75c054aefddb1b0f2832b880
  "app/lib/good_flows_web/endpoint.ex": 662ae630d30d6cbe0764899841f60f95aaca7d12d28c3ee652c209130f5eba99
  "app/lib/good_flows_web/minimum_cli_version.ex": a31727c2b71886312701c4b3ffd09303ca91393c89176962dd97361687647448
  "app/lib/good_flows_web/plugs/version_query.ex": 32641fcd829b9b591693b748b6cfeff5984d0b82057d93e51b1a9da5e5086058
  "app/lib/good_flows_web/router.ex": cb105666d0f1ed43bc8340594918c949c9d6a4f7b740f220da5652b46b938fa1
  "app/lib/good_flows_web/schemas/version_response.ex": b501633f4b6acd85fdc136da8fff55bf31ec45db529a67949a77ecd4a614353c
  "app/mix.exs": 99a6ba76e7bb47575ea7cec54cc53b43496a7be0643d53b1fc0767b1c270293e
  "app/test/ci/api_contract_test.exs": 8829bc29aa75b83fdec1276cfc2df423aea637affb7c2bf3078de770f2fd5b34
  "app/test/ci/api_version_check_test.exs": f80d0cb6a436b54372590d36bbf4d8932be160ee6e3f1960dbd28382dcb23616
  "app/test/ci/cli_release_test.exs": 75fa93d5f3812e3d8f790af2e1f7825e6b91387c8ce883fb52422dfae1124f25
  "app/test/ci/cli_walkthrough_test.exs": ab4522de3edb2a12418bf9ed269d7a72839f57ef523e6b746dc6e710012a5705
  "app/test/ci/command_test.exs": 59bf0ca0f303e49878e84a1392137bf5edda00ee45f0fb45f92ba215c735b130
  "app/test/ci/minimum_cli_check_test.exs": fafcdc0ca88c3d24df25c95df11890c58c4968ecdf739cdcb4ea538f1f2d2982
  "app/test/ci/version_check_test.exs": c307f021b24305dd589731a9d1ff6d60751ff40848ce8b731bfb35516ef85f03
  "app/test/ci/workflow_test.exs": 0b9a5f42bb9f6a3bdba230d60f2ac698c195ca454d12c0fefa577a58ff9af56a
  "app/test/good_flows_web/controllers/api/v1/version_controller_test.exs": 9b8319cad3c73283ef2fa3031a23ae435e91a84d77a110cac3050265c9b7d417
  "app/test/good_flows_web/minimum_cli_version_test.exs": f00dd6e1ac10e726f15e82c5d6eeeb1ba1f545f5fe70601c87893e7ab654e9ce
  "app/test/support/ci/api_contract.ex": 0bcca23d6cc46acf6e80819b7bae37790224af62705d8b2da6a0d091a2580e89
  "app/test/support/ci/api_reader.ex": 73449ca3c27f1f21cd42ab8ffaed721affcde9cd4c92004275b46aa4e8a3ada0
  "app/test/support/ci/check_server.ex": 394a988b9bcacb6f579c84035da7a419ea4b8054f5f1ed4a851a0ba574f42575
  "app/test/support/ci/cli_release.ex": 131145517ca733140b3872b9a2ad7ad6cbe9bdaac5e2d00235e8e8660b30c666
  "app/test/support/ci/cli_walkthrough.ex": 5dc9265a22514e530465f1cc5821a5ea6aaa55468252ac1b3914a9b5852c1059
  "app/test/support/ci/command.ex": 1e67cd108ff7a7b862368cf3025acda51fd7194e7d53a2afc71545ea24837975
  "app/test/support/ci/comparison_commit.ex": 61f6957ff959cd781149a1fae6beb9e797fbe3a3884a03b8560591d99098845a
  "app/test/support/ci/print_api.exs": 407021450fc4501aced9a9f9d0c5e2ca478d5404077af1c4536316db460cc01b
  "app/test/support/ci/tasks/api.version_check.ex": 7afa4f3658e9c0ca5f73440ab50c02283b23d155eed193193a81ec31f9a5b9e1
  "app/test/support/ci/tasks/minimum_cli.check.ex": 261a18662c0a66d11651fa04b50ba587247c30d7f6c363f0181ba4f9bc943038
  "app/test/support/ci/version_check.ex": 21a72860ec121bfcd2e64df77b3da40bbf0349f0631b33c03fee3de0d9895f08
  "app/test/support/ci/walkthrough/change/change.md": a012d777116427bdb8f01ab9da659f6fb571d8cad245bf33d448f8e056b222f8
  "app/test/support/ci/walkthrough/change/qa-scenarios.md": e31d3b6a015c0f4eb8afdbf3ca518ea78ab7a6f44130f7ed2cca7d051fe1c16c
  "app/test/support/ci/walkthrough/change/specs/auth/spec.md": bead24491e6dfec1a2e9010cf609452a5e3e348edb4df07ff265667ac2ef29f3
  "app/test/support/ci/walkthrough/goodflows.toml": d9817df79c2595a0ecc308e6058279f5cc48f2b13280fbbc75999a1a5d3d5646
  "app/test/support/ci/walkthrough/scenarios.md": 1ebf7f899c2cd242a1eb7faec628303b5a52bdafa42552bd0b7e6a54561d1473
  "app/test/support/ci/workspace.ex": 45fe8eda973520334bea907f4d578b35171d69642ec3536c2b50ddfcda137ebe
  "app/test/support/mix_command.ex": ad487673c36baad3a923225dcb7ac7ecfc0be59b9f8fbd0e49dc14eda8f7ad42
  "app/test/support/release_server.ex": 4a458c185ddbada92ffc3d6d4cefa50be0952c3fd9350ebc499248538cfb5d38
  "goodflows.toml": 55aaa9171d2c153a0b2c9690ae490c23e7907c9971261eb7d85d76d00115c89b
  "goodflows/review-policy.toml": b971684b0dbcd32d5bd7fb4751786facf83f34cdb885a0b7e95ac2f2401f12c4
open:
  - "scenario 9 | not_verified | .goodflows/build/add-server-version-route/build-1.md | The whole Docker image was not built: the Tailwind download failed TLS verification inside the build container in this orb. The ARG/ENV lines alone were built and gave both values. | Recommend: none"
  - "The version route names the server and the CLIs it supports | question | .goodflows/build/add-server-version-route/verify-drift-1.md | The route answers 406 when a request's Accept header does not allow JSON, and the approved requirement says only that it answers 200. Keep the 406 and leave the approved text as it is? | Recommend: yes, keep it"
---

The check gate, `goodflows run ci --env orb`, ran twice on the same uncommitted code. The first run failed on one test of 3,147, "two versions of 1,000 lines together, every line different, get a line diff fast" in `stored_change_live_test.exs`. It opens a page and allows 5,000 ms, and it took 9,239 ms. The test is flaky and outside this change. It also failed on the base commit 4041f29, once, in the same test order beside other CI jobs, at 7,647 ms. No test this change adds ran beside it in the failed gate. The second run passed all 10 jobs, and all 3,147 tests passed. The test is not fixed, so it can fail a later run.

The verifiers worked in three rounds. Round 1 covered the whole branch. Rounds 2 and 3 covered only the repairs made after the round before.

**Spec to code.** Round 1 found all eight requirements built, except that a malformed query got a 400 without `Cache-Control: no-store`. Round 2 found the same gap for a percent-encoded path. Round 3 sent 5,343 requests with and without the repair. Only the `Cache-Control` header of 25 GET and HEAD 400 responses on the version route's path differed.

**Code to spec.** Round 1 found behavior the requirements did not state. Two sentences were added to the requirements of the CI checks, with decisions D23 and D24. The 406 answer waits for a person and is in the open list. Round 3 found nothing new except the image build below.

**Decisions, limits and tests.** The code follows every decision a person made. Round 1 found that neither CI check was tested as a whole, and that some errors did not say what to do next. Both are repaired. Rounds 2 and 3 broke the code on purpose to test the tests, and no break that changed the behavior of a Must scenario went unnoticed. In round 2 the two checks and their tests added 38 seconds to a warm CI run, in one measurement each way. The limit is 3 minutes.

**QA scenarios.** All eight Must scenarios passed in round 1. Scenarios 1, 6, 7 and 8 passed again in rounds 2 and 3. Scenarios 2 to 5 were last driven in round 1, before both repairs. Round 3 compared the files behind scenarios 2 to 4 with that run and found the same bytes. It also found no change to the run upload code behind scenario 5.

**Code review.** Round 1 asked for a test that the version check reads the comparison commit, which now exists. Rounds 2 and 3 found nothing. The second opinion came from the same model vendor each time.

**Not verified.** Scenario 9, a Should, has not run. The full Docker image could not be built in this orb, because the Tailwind download failed TLS verification inside the build container. The `ARG` and `ENV` lines were built alone and gave both values. No one has read `commit` and `built_at` from a server running the real image.
