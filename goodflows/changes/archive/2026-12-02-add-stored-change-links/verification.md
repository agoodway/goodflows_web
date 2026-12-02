---
format: goodflows-verification/1
change: add-stored-change-links
base: cf0181269b3a9a977a9d9ea2f30ca221ad40984b
deltas:
  "stored-changes": 5d4f8de2120f7bc80a474975e2a3110c5259276f142a72829d7bef3d7f94c548
  "stored-changes-dashboard": c9575068becb18e9aeb314d3a786403a901e30be91aca24a18ee1eb9995d9c94
files:
  "app/lib/good_flows/stored_changes.ex": 154d64ed808349bf7b3fb2889acf7777893bc4af0a8d2b3654fc56c26b6f08b8
  "app/lib/good_flows/stored_changes/push.ex": 5df029cf40430d694c91d13484b8142e73b9cd5774c16f78222f9a4574d933d9
  "app/lib/good_flows/stored_changes/version.ex": f5f2b4d3ccdc4cb7f5b5c126b42b7452b96c6d79fa80613d0f7cdd22ebd0704a
  "app/lib/good_flows_web/controllers/api/v1/stored_change_json.ex": 6aea0cc8b1576c1872e48214e68f2141494c23f87b54d9a2a4893294247e4d66
  "app/lib/good_flows_web/live/stored_change_live/show.ex": d7da3bc0f20e36ebd3913f8e37dabcecf0da3e98c731745ffcee3e7bd85b94cc
  "app/lib/good_flows_web/schemas/stored_change_response.ex": 01b9d524ca1e1b6995bbfd118c152d047ffbdc2b82f91e62197654a19d26af15
  "app/lib/good_flows_web/schemas/stored_change_version.ex": a629be56997211dcd5eaff51d49cfe74468e8db656345782239774ea0a3d7139
  "app/lib/good_flows_web/schemas/stored_change_version_response.ex": 24f656e420a42989ec30f678881d386e083ea7e5945a2abb589bb9f90238ee2f
  "app/priv/repo/migrations/20261202105918_add_links_to_stored_change_versions.exs": 297b9d868a76f60ea4d3692256d42a2f2c2fffcc6f64b12cf49a42abbe0e6e0c
  "app/test/good_flows_web/controllers/api/v1/stored_change_artifact_test.exs": 44e0594286a0848042ecc4285733797646e3e1a7e41e8ba03c1db3339a0a9ad2
  "app/test/good_flows_web/controllers/api/v1/stored_change_controller_test.exs": 97894dd5dd71b3f671e6a8f961f26f97a067516b5c6f355d2b7e211091c598d1
  "app/test/good_flows_web/live/stored_change_live_test.exs": 5e2055b37a4daed5682cddb3260d30f0a646f6bda0d55780754480b5a623b2b2
open: []
---

# Verification: add-stored-change-links

- **Spec to code (verify-spec-1):** I traced each added requirement to the code. Links are read with the run rules (`links_spec/0` plus `links_errors/1`). Any error stores null for the whole object, and the push is never refused. The change read and version read return `links`. The push, the duplicate push, the committed pending push and both lists leave it out. Versions stored before this change read null. The detail page shows the Tickets and Threads rows for the opened version. 101 stored-change tests passed. No findings.
- **Code to spec (verify-drift-1):** Every behavior in the diff traces to a delta requirement, or to a durable requirement it does not contradict. change.md matches the approved copy. 101 stored-change tests and 203 OpenAPI-related tests passed. No findings.
- **Decisions and bars (verify-bars-1):** D1 to D8, G1 and G2 are met, N1 and N2 were not built, A1 is not violated, and every left_to_builder item holds. The tests cover each Must scenario, and running the shared validator directly on extra malformed inputs returned errors for each. No findings.
- **QA scenarios (verify-qa-1):** The verify-goodflows skill drove Must scenarios 1 to 5 and Should scenario 6 against the running app, and all passed. The evidence is in `.verify/goodflows/20261202T111110Z-cf01812/`, which validates. Scenario 4 ran the pre-change tree and then migrated. No findings. One observation: the migration timestamp sorts before migrations already on the base branch. This only affects which migration `ecto.rollback --step 1` undoes in development.
- **Full gate:** `goodflows run ci --env orb` passed all 8 jobs (compile, test, deps, format, credo, doctor, sobelow, dialyzer).

No check was reported not_verified.
