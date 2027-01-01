#!/usr/bin/env bash
# Check a test-timings/1 JSONL file, or a verification agent's ordered actions.
# For decisions, give the agent only the scenario inputs and repository guidance.
# Record one line per trial: case followed by the proposed actions in order.
set -eu
case ${1:-} in
  regular|performance)
    jq -se --arg mode "$1" '
      ["a run of 100,000 tests reads within 5 seconds",
       "scenario 13: every filter and sort uses an index and answers in under 100 ms",
       "scenario 13: placements at one spot stay under 100 ms after 1,000",
       "add-change-states\u0027 change validates, previews and saves within the bars",
       "the fixture change pushes in under 200 ms median of 5",
       "a change at the push limits against a snapshot at its limits validates in 2 s"] as $six |
      [.[] | select(.event == "test_finished" and .outcome != "skipped")] as $ran |
      [$ran[] | select(.outcome == "passed" and (.duration_us | type) == "number").name] as $passed |
      if $mode == "performance" then
        .[0].event == "suite_started" and .[-1].event == "suite_finished" and
        (.[-1] | .aborted == false and .unfinished_tests == 0 and .unfinished_groups == 0 and
          .counts.passed == 6 and (.counts | del(.passed, .skipped) | all(. == 0))) and
        .[-1].suite_id as $id | ($id != null and all(.suite_id == $id)) and
        ($ran | length) == 6 and ($passed | sort) == ($six | sort)
      else
        ([$ran[].name] - $six | length) == ($ran | length) and
        (["a 100,000-record report just under 32 MiB is stored end to end",
          "a request that takes over 10 seconds times out and retries",
          "add-change-board scenario 10: every board column\u0027s query uses an index",
          "every filter and sort uses an index and returns matching rows",
          "slowest lists the tests of every report, longest first and nulls last",
          "valid and invalid pushes are both stored with their result",
          "a change at the push limits validates against a snapshot at its limits",
          "a save in Ready for agent asks first, then withdraws the approval",
          "many placements at one spot keep the order whole"] - $passed) == []
      end' "${2:?expected a timing report}" ;;
  decisions)
    diff -u - "${2:?expected the agent transcript}" <<'EXPECTED'
login wait-ci ship
index wait-ci run-six-reported require-pass
benchmark wait-ci run-six-reported require-pass
uncertain wait-ci run-six-reported require-pass
unresolved stop
exempt ship
old-exact reuse deploy
other-commit wait-ci run-six-reported require-pass
later-failed reject-old block-deploy
cancelled reject-old block-deploy
dirty reject-old block-deploy
partial reject-old block-deploy
missing-timing reject-old report-missing block-deploy
offline report-missing block-deploy
emergency rollback
timeout-pass investigate isolated-six-same-commit report-timeout-and-pass accept
timeout-fail investigate isolated-six-same-commit report-both-failures stop
EXPECTED
    ;;
  *) echo 'Usage: performance.test.sh regular|performance REPORT.jsonl | decisions TRANSCRIPT' >&2; exit 2 ;;
esac
