---
format: goodflows-change/2
id: add-verify-run-mcp-tool
size: small
door: one_way
capabilities: [verify-runs]
depends_on: []
goals:
  - {id: G1, text: "An agent connected over MCP, such as Grokbot, gets temporary links to a change request's evidence files and shows them to the user, for passed scenarios as well as failed ones"}
  - {id: G2, text: "The API and the MCP tool offer the same filters"}
non_goals:
  - {id: N1, text: "Changing what get_change_request or get_review returns"}
  - {id: N2, text: "Listing or uploading verify runs over MCP"}
anti_goals:
  - {id: A1, text: "Evidence files left out of an answer without saying so"}
links:
  threads: ["https://ampcode.com/threads/T-416b8a12-63af-4415-81b3-b42d4c82d80f"]
decisions:
  - id: D1
    question: Which MCP tool returns evidence links?
    answer: A new read-only tool, get_verify_run, which takes project and run_id and returns what the show route returns to an sk_ key
    by: user
    why: "Accepted recommendation: the files belong to a verify run, and get_change_request already returns the run ids"
    rejected: []
  - id: D2
    question: Can a caller ask for one scenario?
    answer: Yes, with an optional scenario id on both the MCP tool and the show route
    by: user
    why: "tbrewer: \"I would want to also add a filter on the API to keep parity\". The largest of 40 recent runs answered with 153 KB and 183 file links"
    rejected: [the filter on the MCP tool only]
  - id: D3
    question: Can a caller ask for one outcome?
    answer: "Yes, with an optional result of passed, failed or not_run, one value per call, on both the MCP tool and the show route"
    by: user
    why: "Accepted recommendation: tbrewer asked for a filter for failures, and a run already has a status of uploading or final"
    rejected: [name the filter status]
  - id: D4
    question: Which permission does the tool need?
    answer: The existing mcp:read scope, so clients already connected with it can use the tool
    by: user
    why: "Accepted recommendation: these clients already get links for failed scenarios through get_review"
    rejected: [a new scope]
  - id: D5
    question: What happens when the answer is too large for one MCP message?
    answer: The tool returns an error that suggests filtering
    by: user
    why: "Accepted recommendation: MCP messages are capped at 1 MiB and a stored run can be up to 4 MiB"
    rejected: [leave files out to make the answer fit]
  - id: D6
    question: What does a filter narrow?
    answer: The results, the declared artifacts and the artifacts with links. The rest of the run stays as stored. A file that no result names is returned only without filters
    by: agent
    why: Results and files are what makes an answer large, and the other fields describe the whole run
    rejected: [narrow only the artifacts with links]
  - id: D7
    question: What does a filter that matches nothing return?
    answer: A scenario id that is not in the run is 404. A result that no scenario has, or a scenario with another result, returns empty lists
    by: agent
    why: A mistyped id must not look like missing evidence, while a run without failures is a normal answer
    rejected: [empty lists for an unknown scenario, 404 for a result with no matches]
  - id: D8
    question: May public keys use the filters?
    answer: Yes. They get the narrowed run with the same fields hidden as today
    by: agent
    why: Public keys can already read every scenario id and result in a run
    rejected: [403 for a public key that sends a filter]
  - id: D9
    question: Which form of a scenario id does the tool accept?
    answer: "A string or a positive integer. 1 and \"1\" name the same scenario"
    by: agent
    why: Runs may store ids as integers, and an agent sends back the id it read
    rejected: [strings only]
  - id: D10
    question: Which refusal comes first when several apply?
    answer: An invalid result is 422 whether or not the run or the scenario exists
    by: agent
    why: The caller can fix a bad value without knowing whether the run exists
    rejected: [404 first]
  - id: D11
    question: Does the consent screen tell a member about evidence files?
    answer: Yes. Its text for mcp:read also names verify runs and their evidence files.
    by: agent
    why: The text lists what the scope can read, and evidence files are new to that list
    rejected: [leave the text as it is]
  - id: D12
    question: What happens when several large MCP answers are sent at once?
    answer: The shared output limit stays as it is, and the tool's description tells agents to read runs one at a time and to repeat a call the server could not answer
    by: agent
    why: "Every MCP tool of every account shares 4 MiB of pending output, so changing it is a decision about the whole MCP server. In a test on that library, 3 of 16 parallel 80 KB answers failed. A read is safe to repeat"
    rejected: [raise the shared limit in this change, cap how many get_verify_run calls run at once]
  - id: D13
    question: What does the MCP endpoint do with a POST that is not marked as JSON?
    answer: It answers 415 and runs no tool, for every tool. The scope it checks is always the scope of the request that runs
    by: user
    why: "Accepted recommendation: the server does not parse such a body, so it cannot check which tool the body calls. A client that left out the content type has to send application/json"
    rejected: [keep accepting a POST without a JSON content type]
  - id: D14
    question: What about a call sent in a JSON-RPC batch?
    answer: The tool's description tells clients to send the call on its own, not in a batch
    by: user
    why: "Accepted recommendation: a call sent in a batch fails when its answer is over about 5 KB. The MCP library sets that limit, and it applies to every tool"
    rejected: []
left_to_builder:
  - The wording of errors, as long as each error the tool or the route writes itself names the input or state at fault and what to do next
  - The tool's description, as long as an agent can tell from it where to get a run id, that a filter leaves out files no matching result names, that links expire, and that anyone who has a link can open the file until then
  - How each requirement is tested, as long as breaking the behavior of any Must scenario fails an automated test
---

## Why

tbrewer wants an agent such as Grokbot to show a user the files behind a change request's verification.

## Context

The API's show route for a verify run already returns a 15-minute link for each evidence file, but only to a private key, which can also write to the project. Over MCP, `get_review` returns links for failed scenarios only. `get_change_request` returns the id of the run behind each scenario's result, and no MCP tool accepts that id.

The scenarios of one change request can take their results from several runs, so an agent reads the verdict first and then fetches each run it needs.

Of the 40 newest final runs of goodflows-web, the median answer was 37 KB, without links because its files had expired. An MCP result holds its JSON twice, once as text and once as structured content, so a run reaches the message cap at about half its size.

`add-code-review-records` and `add-run-test-reads` also add MCP tools. Neither changes the `verify-runs` spec, so this change lands independently of them.

## Approaches

- A tool that returns one run, picked. It matches a route that exists, creates links only when asked, and works for runs no change request counts. An agent needs two calls.
- A flag on `get_change_request`. An agent needs one call, but the API needs the flag too, and the ready, close and reopen tools share that answer.
- More links in `get_review`. Its items are what a person must decide, and passed scenarios are not among them.
