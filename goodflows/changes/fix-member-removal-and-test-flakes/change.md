---
format: goodflows-change/2
id: fix-member-removal-and-test-flakes
size: small
door: two_way
capabilities: [account-members, test-suite, account-dashboard-routing]
depends_on: []
goals:
  - {id: G1, text: "Removing a member works whatever order Postgres runs the foreign key actions in, including for records written in the same transaction"}
  - {id: G2, text: "The merge gate's test job fails only on real defects, not on a test database connection that waits too long under CI load"}
  - {id: G3, text: "The dashboard account switcher stops adding database queries to every dashboard page"}
non_goals:
  - {id: N1, text: "A dashboard page, API route or MCP tool that removes members; none exists today, and adding one is a separate change"}
  - {id: N2, text: "Fixing other tests that may time out under load, unless one fails the same way during the build"}
  - {id: N3, text: "Changing which records a removal deletes or keeps"}
anti_goals:
  - {id: A1, text: "A fix that relies on the order Postgres happens to fire foreign key triggers in"}
  - {id: A2, text: "A removal that fails halfway and leaves the membership without its keys, or the keys without the membership"}
decisions:
  - id: D1
    question: How does removal stop depending on the order of the foreign key actions?
    answer: Removal deletes the member's API keys as its own step, in the same transaction and after the membership row lock, before it deletes the membership row
    by: user
    why: "Accepted recommendation: deleting the keys first clears every record's key reference before the membership delete clears the member reference, so the order lives in our code instead of in trigger names"
    rejected: []
  - id: D2
    question: Which keys does that step delete?
    answer: Every key the membership owns, across all of the account's projects, whatever its status, revoked and expired keys included
    by: user
    why: "Accepted recommendation: this is exactly what the cascade removes today"
    rejected: []
  - id: D3
    question: What happens to the records the member or their keys wrote?
    answer: Every one survives with its author fields cleared, including records written in the same transaction as the removal, except the member's pending stored-change pushes, which removal ends as it does today
    by: user
    why: "Accepted recommendation: this is the behavior OrchestratorDecisionsTest already expects, now stated as a requirement"
    rejected: []
  - id: D4
    question: Does the merge gate test removal under the order that failed?
    answer: Yes. A test that does not run alongside others recreates the api_keys foreign key inside its transaction so its cascade fires last, then removes a member who wrote questions and change requests
    by: user
    why: "Accepted recommendation: without it nothing would catch the failing order coming back"
    rejected: []
  - id: D5
    question: How long does a test wait for a database connection?
    answer: The test sandbox repo sets queue_target to 5000 ms and queue_interval to 10000 ms
    by: user
    why: "Accepted recommendation: a checkout under CI load waits instead of being dropped after 50 ms; a real deadlock then takes up to 10 s to fail instead of 1 s"
    rejected: []
  - id: D6
    question: Where does the account switcher get the user's accounts?
    answer: The step that opens the account for a dashboard page loads the user's active memberships, each with its account and role, in place of the membership check it makes today. The switcher lists them from that data and runs no query of its own, on the static render and on connect
    by: user
    why: "Accepted recommendation: the dashboard loads only the current account today, so the other way to save queries would leave the first HTML without the role line and menu until the socket connects"
    rejected: [one query per connected page and none on the static render, skip only the static-render query]
  - id: D7
    question: Is it acceptable that an open page does not show an account the user joined after it loaded?
    answer: Yes. The switcher shows the change on the next page load
    by: user
    why: "Accepted recommendation: the switcher already behaves this way within one page"
    rejected: []
  - id: D8
    question: How is the switcher's query count held to?
    answer: An automated test counts the queries a dashboard page load runs, and requires that the switcher runs none and that opening the account runs no more queries than today
    by: user
    why: "Accepted recommendation: without a number, fewer queries cannot fail a test"
    rejected: []
  - id: D9
    question: What happens when removal fails partway?
    answer: The whole removal rolls back, so the member keeps their membership and keys, and the caller gets the error
    by: user
    why: "Accepted recommendation: the transaction already does this today; this states it"
    rejected: [keep the keys deleted even if the membership delete fails]
  - id: D10
    question: How is member removal proven when no page or route reaches it?
    answer: Its Must scenario runs the CI test job and checks that the removal tests pass; the fix lives in the function, so any removal path added later gets it
    by: user
    why: "Accepted recommendation: the verify skill drives only real user paths and none reaches removal; planning dashboard removal first was the alternative"
    rejected: [plan dashboard member removal first and depend on it]
  - id: D12
    question: Does a key minted for the member while the removal runs need handling?
    answer: No. Minting checks the membership row, so it waits on the removal's row lock and then fails because the membership is gone
    by: agent
    why: The existing FOR UPDATE lock on the membership row already orders the two
    rejected: []
links:
  threads: ["https://ampcode.com/threads/T-49e99c39-52d3-4adf-9e20-4aec73785b24"]
left_to_builder:
  - How each requirement is tested, with the bar that breaking the behavior of any Must scenario fails an automated test
  - Wording of any error a person reads, with the bar that it names the input or state at fault and what to do next
  - How the query count under D8 is measured
  - How the forced-order regression test recreates the foreign key, as long as it leaves the schema as it found it, does not run alongside other tests, and checks that the api_keys cascade really fires last before it removes the member
  - Whether a failed removal step raises or returns an error, as long as the transaction rolls back and the caller can tell the removal failed
---

## Why

Merging change request #64 took three CI reruns and an hour because of two test failures unrelated to that change. The merge gate should fail only on real defects. The owner also wants member removal hardened, so it works however the database's foreign keys were built.

## Context

`Accounts.remove_user_from_account` locks the membership row, unassigns the member's stored changes and deletes the membership. Postgres then runs one action per foreign key: the API keys cascade away, and about 25 tables clear their member and key references (`ON DELETE SET NULL`). Postgres runs these actions in the order of their internal trigger names, which follows when each key was created. When a table clears its member reference before the key cascade runs, and the row was written in the same transaction, Postgres rechecks the row's key reference, finds the key already gone, and raises a foreign key error. Rows committed before the removal come through. A test database migrated in a different order failed `OrchestratorDecisionsTest` this way every time, and recreating the `api_keys` foreign key so it fires last reproduces it on main, on `change_requests_opened_by_api_key_id_fkey` too.

No durable spec covers account membership or test configuration, so removal goes in a new `account-members` capability and the test pool in a new `test-suite` capability; `stored-changes` covers only unassigning a removed member's changes. `account-dashboard-routing` already covers the switcher's links.

The dashboard layout renders `GoodFlowsWeb.Components.AccountSwitcher`, which calls `AccountContext.list_user_accounts` when it mounts, on the static render and again on connect. During a full CI run (8 test files at once on 4 cores, pool size 8) one checkout in `WorkflowRunLive.ShowTest` waited past DBConnection's default 50 ms queue target and was dropped. `config/test.exs` sets no queue limits.

## Approaches

For removal: delete the keys explicitly first (picked); make every foreign key to `api_keys` deferrable, which needs a migration across about 25 constraints and moves errors to commit time; or recreate the foreign keys so the key cascade fires first, which depends on trigger names and the next migration can undo it.

For the timeout: raise the test pool's queue limits (picked) and stop the switcher querying per page (picked too); running fewer test files at once or a bigger pool would slow CI or need more connections.
