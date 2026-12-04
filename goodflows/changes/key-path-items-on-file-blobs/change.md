---
format: goodflows-change/1
id: key-path-items-on-file-blobs
status: proposed
size: small
door: one_way
capabilities: [change-requests, change-request-review]
depends_on: []
goals:
  - {id: G1, text: "A rename that keeps a file's content keeps the answer to its path_match review item"}
  - {id: G2, text: "Git facts can report each changed file's git object id, so the server can tell whether a file's content changed between heads"}
non_goals:
  - {id: N3, text: "Carrying answers to a new head; the existing carry rules and review.carry (a separate change) decide that"}
anti_goals:
  - {id: A1, text: "An answer that counts for a sensitive file whose content changed"}
  - {id: A2, text: "A CLI that sends blob being refused in a shape it cannot strip and retry"}
decisions:
  - id: D1
    question: What does git-facts/1 gain so the server can see file content identity?
    answer: "An optional `blob` on every file entry of `diff.files` and `commits[].changed_files`: the git object id of the file at `head` (for a `diff.files` entry) or at that commit (for a `changed_files` entry), 40 or 64 lowercase hex. It is absent for deleted files and submodules, and a `blob` on an entry with `status` `deleted` is refused. No format bump: an old server refuses it as an unknown field in today's shape, and the CLI strips every blob and retries once."
    by: user
    why: "Accepted recommendation, answered by tbrewer on its own in the CLI thread (T-01a24061-8123-742e-8051-4746150d0c7c): blob goes on diff.files[] and commits[].changed_files[], absent for deleted files and submodules, one silent strip-and-retry on an old server. Refusing it on a deleted entry was proposed in this thread and fits that shape."
    rejected: [git-facts/2, a blob only on diff.files, a separate map of path to blob]
  - id: D2
    question: How is a sensitive_path item identified?
    answer: "Its id is `path_match:` plus the digest of `[glob | sorted keys]`. Keys come per matched `diff.files` entry (an entry whose `path` or `old_path` matches the glob): an entry with a `blob` gives one key, its blob, whichever of its paths matched; an entry without one gives its matched paths as bare strings, as today, so an item without blobs keeps today's id exactly. A blob key is encoded so that no path can equal it (a bare 40-hex file name is a legal path). Keys are deduplicated. The verdict reason's subject stays `[glob | paths]` and the packet still shows the paths."
    by: user
    why: "Accepted recommendation, answered by tbrewer on its own in this thread (\"Q2 yes\"). A migration rename that keeps the content keeps its key, so the item keeps its id and its answer. Encoding and per-entry keys were settled by agent after the review and builder checks."
    rejected: [keep path ids and add a second lookup by blob key with a new stored column, keys per path (a renamed file present at the merge base would get a blob key and a path key and change id)]
  - id: D3
    question: What is a sensitive_path item's content?
    answer: "An entry without a blob contributes exactly what it does today (path, old_path, additions, deletions), and its decisions keep their paths, so an item without blobs keeps today's content digest. An entry with a blob contributes its blob, additions and deletions, and the claims decisions on its matched paths take that blob in place of the path (a path that is one entry's path and another's old_path takes the key of the entry whose path it is). In an item with at least one blob, entries are ordered by key, then additions and deletions; an item with no blob keeps its entries in diff.files order (see D7). status is left out, so a pure rename (modified at one head, renamed at the next) keeps the digest."
    by: user
    why: "Accepted recommendation, part of Q2 (\"Q2 yes\"): without it a rename would still change the content and fail the carry and re-apply checks. Amended during the build to order only items with a blob: tbrewer answered \"yes\" to the held question in the coordinating thread (T-c80c00e3-8be8-46a7-be74-5d5ba796ada3)."
    rejected: [keep paths in the content, include status, list entries in diff.files order]
  - id: D4
    question: What happens to answers on open change requests when ids change?
    answer: "Nothing is migrated, and nothing changes at deploy: items without blobs keep today's id and content. The first report with blobs, including a retarget report for an unchanged head (or a retarget report without blobs after one with them), loses the change request's sensitive_path answers once: their ids differ, so neither carry nor re-apply can reach them."
    by: user
    why: "Accepted recommendation, answered by tbrewer on its own in this thread (\"Q3 yes\")."
    rejected: [a migration that rewrites stored answer ids, a bridge from legacy ids]
  - id: D5
    question: Is a re-report that only adds or drops blobs a different report?
    answer: "No. Like diff.patch_id, a re-report that differs from the stored report only by having or lacking blob on file entries (and diff.patch_id) is an equal report: 200, nothing stored, and the stored report stays. A blob with a different value is a different report (409)."
    by: agent
    why: "Same reason as for diff.patch_id: a CLI upgraded in the middle of a change request must not get 409 on a head an older CLI already reported."
    rejected: [409 when blobs are added on re-report]
  - id: D6
    question: Do Q4 and the item scope stay as recommended?
    answer: "Only sensitive_path items change; unmapped_area keeps its path ids."
    by: user
    why: "Accepted recommendation: tbrewer said \"take the recommendations for Q2–Q9\" in the coordinating thread (T-c80c00e3-8be8-46a7-be74-5d5ba796ada3)."
    rejected: [key unmapped_area items on blobs too]
  - id: D7
    question: In what order does a sensitive_path item's content list its entries?
    answer: "An item with at least one blob orders its entries by key (blob keys, encoded as the object {\"blob\": <id>}, sort before path keys), then additions and deletions. An item with no blob keeps its entries in diff.files order, as before this change."
    by: agent
    why: "Found while building: ordering every item by key would change the content digest of a no-blob item whose diff.files are not in path order, which D3 and D4 rule out; ordering only items with a blob keeps both. The pin test in review_reapply_test.exs uses an unsorted diff and fails if no-blob items are reordered."
    rejected: [order every item by key]
  - id: D8
    question: Which key does a claims decision take when its path is one entry's path and another entry's old_path?
    answer: "The key of the entry whose `path` it is. D3 already answers this; the requirement text now says it too."
    by: agent
    why: "Found while building: Packet.path_keys/2 gives the `path` entry precedence and the choice changes the content digest, so it decides whether an answer carries or can be re-applied, but the requirement did not state it. Tested in review_reapply_test.exs (\"a decision on one file's path and another's old_path takes the path file's blob\")."
    rejected: [leave the tie-break to D3 alone]
  - id: D9
    question: Does the server check that a submodule entry has no blob?
    answer: "No. `blob` is absent for submodules, as D1 says, and the server does not check this, because a git-facts/1 file entry does not say whether it is a submodule."
    by: agent
    why: "Found while building: D1 and the OpenAPI description say blob is absent for submodules, but the requirement did not, and the validator cannot tell a submodule entry from a file entry, so it accepts any well-formed blob there."
    rejected: [refuse blob on submodule entries]
  - id: D10
    question: What happens if this deploy is rolled back?
    answer: "It is a known rollback cost, accepted: after a rollback, a head already stored with blob gets 409 when a CLI re-reports it (the old server refuses blob, the CLI strips it and retries, and the old equality check sees a different report) until this change is deployed again. Nothing else breaks, and redeploying clears it."
    by: user
    why: "tbrewer answered \"yes\" to the held question (accept and document it rather than an earlier tolerant deploy or a flag) in the coordinating thread (T-c80c00e3-8be8-46a7-be74-5d5ba796ada3). Rollback is rare."
    rejected: [ship the tolerant equality check in an earlier deploy, put blob handling behind a flag]
left_to_builder:
  - "How a blob key is encoded in the id digest, as long as no path can produce it and path keys stay bare strings."
  - "Wording of the new 422 errors, with the bar that each error names the key at fault and what a valid value looks like."
  - "How each requirement is tested, with the bar that breaking the behavior of any Must scenario fails an automated test."
---

## Why

Review answers reset whenever a change request gets a new head. Twice between 11-22 and 12-04 (CR 24 and CR 25) the reset came from renaming a migration: a `path_match` item's id is its glob plus the matched paths, so the renamed file made a new item even though its content was what the reviewer had approved.

## Context

A `path_match` reason's subject is `[glob | matched paths]`, where the matched paths are every `path` and `old_path` of the head's `diff.files` that matches the glob, deduplicated and sorted. Items take their id from the digest of the subject (`Item IDs are rule plus subject digest`), and answers, carry and re-apply all look answers up by item id. The content digest of a `sensitive_path` item covers its glob, the matched files' paths and line counts, and the claims decisions on those paths. Git facts carry paths and line counts but no file content, so the server cannot tell a rename from a rewrite. The CLI (agoodway/goodflows) is building `report-changed-file-blobs` to send `blob` and strip it on refusal. Another change in flight, `add-merge-conflict-resolution-report`, also edits the git facts validator and `change-request-review`; it does not touch sensitive_path ids, so this change does not wait for it.

## Approaches

1. Keep path ids and look answers up a second way by blob key. Needs a stored column and a second identity everywhere answers are matched.
2. Key the item id on blobs. Picked: one identity, no schema change, at the cost of a new id when a matched file is edited.
