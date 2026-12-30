#!/usr/bin/env bash
# Runs the verify-goodflows control script in a scratch Git repository with
# stub mix, dropdb, goodflows, and agent-browser, so it checks the script's
# failure paths without a database or server. Run: goodflows run tooling
set -euo pipefail

repo=$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)
script=.agents/skills/verify-goodflows/scripts/control-goodflows
failures=0

work=$(mktemp -d)
trap 'kill "$(cat "$work/child.pid" 2>/dev/null)" 2>/dev/null || true; rm -rf "$work"' EXIT
scratch=$work/repo
mkdir -p "$scratch/$(dirname "$script")" "$scratch/app" "$work/bin" "$work/home"
cp "$repo/$script" "$scratch/$script"
git -C "$scratch" init -q
git -C "$scratch" -c user.name=test -c user.email=test@example.com commit -q --allow-empty -m init

stub() { printf '#!/usr/bin/env bash\necho "%s $*" >>"$STUB_LOG"\n%s\n' "$1" "${2:-}" >"$work/bin/$1"; chmod +x "$work/bin/$1"; }
stub agent-browser
stub pg_isready
stub dropdb
# Answers an update of the plain member's role with the new role.
stub psql 'sed -n "s/.*update account_users au set role = .\([a-z]*\).,.*member@example.com.*/\1/p" <<<"$*"'
stub goodflows 'exit "${VALIDATE_STATUS:-0}"'
# ecto.setup succeeds unless ECTO_STATUS says otherwise. phx.server leaves a
# child in its process group and exits, like a server that crashes at boot.
stub mix 'case $1 in
  ecto.setup) exit "${ECTO_STATUS:-0}" ;;
  run) case "$*" in
      *member@example.com*) [[ -n ${MEMBER_MINT_FAILS:-} ]] || echo "TOKEN=${MEMBER_TOKEN:-sk_member}" ;;
      *) [[ -n ${MINT_FAILS:-} ]] || echo "TOKEN=sk_test" ;;
    esac ;;
  phx.server) sleep 300 & echo $! >"$CHILD_PID"; exit 1 ;;
esac'

export STUB_LOG=$work/calls.log CHILD_PID=$work/child.pid HOME=$work/home PATH="$work/bin:$PATH"
C=$scratch/$script

check() {
  local name=$1
  shift
  if "$@"; then echo "ok    $name"; else echo "FAIL  $name"; failures=$((failures + 1)); fi
}
runs() { find "$scratch/.verify/goodflows" -mindepth 1 -maxdepth 1 2>/dev/null | wc -l; }

# A launch that dies in mix ecto.setup leaves nothing behind.
status=0
ECTO_STATUS=1 "$C" launch >"$work/launch1.out" 2>&1 || status=$?
check "ecto.setup failure: launch exits non-zero" test "$status" -ne 0
check "ecto.setup failure: no run folder is left" test "$(runs)" -eq 0
check "ecto.setup failure: drops the run database" grep -q '^dropdb --if-exists --force good_flows_verify_' "$STUB_LOG"

# A server that exits during startup has its process group killed.
: >"$STUB_LOG"
status=0
"$C" launch >"$work/launch2.out" 2>&1 || status=$?
check "server exit: launch exits non-zero" test "$status" -ne 0
check "server exit: no run folder is left" test "$(runs)" -eq 0
check "server exit: drops the run database" grep -q '^dropdb ' "$STUB_LOG"
check "server exit: the server's leftover child is killed" \
  bash -c "[[ -f '$CHILD_PID' ]] && ! kill -0 \$(cat '$CHILD_PID') 2>/dev/null"
check "server exit: closes the teammate's browser session too" grep -q '^agent-browser --session verify-goodflows-.*-teammate close' "$STUB_LOG"

# A launch whose disposable key cannot be minted leaves nothing behind.
: >"$STUB_LOG"
status=0
MINT_FAILS=1 "$C" launch >"$work/launch3.out" 2>&1 || status=$?
check "mint failure: launch exits non-zero" test "$status" -ne 0
check "mint failure: no run folder or cli.env is left" test "$(runs)" -eq 0
check "mint failure: drops the run database" grep -q '^dropdb --if-exists --force good_flows_verify_' "$STUB_LOG"
check "mint failure: never starts the server" bash -c "! grep -q '^mix phx.server' '$STUB_LOG'"

# So does one whose plain member's key cannot be minted. A database without that
# member, as an older commit's seeds make, still launches.
: >"$STUB_LOG"
status=0
MEMBER_MINT_FAILS=1 "$C" launch >"$work/launch4.out" 2>&1 || status=$?
check "member mint failure: launch exits non-zero" test "$status" -ne 0
check "member mint failure: no run folder or member.env is left" test "$(runs)" -eq 0
check "member mint failure: never starts the server" bash -c "! grep -q '^mix phx.server' '$STUB_LOG'"
: >"$STUB_LOG"
MEMBER_TOKEN=no_member VERIFY_OBJECT_STORE=none "$C" launch >"$work/launch5.out" 2>&1 || true
check "no plain member: says so and still starts the server" \
  bash -c "grep -q 'there is no member.env' '$work/launch5.out' && grep -q '^mix phx.server' '$STUB_LOG'"
check "launch: prints no key" bash -c "! grep -q 'sk_' '$work'/launch*.out"

# finish validates a run that graded a set, and says a set-less run is local only.
make_run() {
  local dir=$scratch/.verify/goodflows/$1
  mkdir -p "$dir/notes"
  echo '# run' >"$dir/run.md"
  cat >"$dir/instance.env" <<ENV
GF_PID=
GF_DB=good_flows_verify_test_dev
GF_SHA=0000000000000000000000000000000000000000
GF_BRANCH=main
GF_DIRTY=false
GF_STARTED_AT=2026-01-01T00:00:00Z
GF_SET_PATH=$([[ $2 == set ]] && echo qa-scenarios.md)
GF_BROWSER_SESSION=verify-goodflows-$1
ENV
  [[ $2 == set ]] && printf '## Scenarios\n\n### 1. One\n' >"$dir/scenarios.md"
  return 0
}

: >"$STUB_LOG"
make_run no-set none
status=0
RUN_ID=no-set "$C" finish pass >"$work/finish1.out" 2>&1 || status=$?
check "set-less finish: exits 0" test "$status" -eq 0
check "set-less finish: says the run is local evidence only" grep -q 'local evidence only' "$work/finish1.out"
check "set-less finish: does not call the validator" bash -c "! grep -q '^goodflows' '$STUB_LOG'"

make_run with-set set
status=0
RUN_ID=with-set "$C" finish pass >"$work/finish2.out" 2>&1 || status=$?
check "set finish: validates the run folder" grep -q "^goodflows cr validate $scratch/.verify/goodflows/with-set" "$STUB_LOG"
check "set finish: exits 0 when it validates" test "$status" -eq 0
status=0
VALIDATE_STATUS=1 RUN_ID=with-set "$C" finish pass >"$work/finish3.out" 2>&1 || status=$?
check "set finish: exits non-zero when validation fails" test "$status" -ne 0

# role changes only the plain member's role, and only in a run database.
: >"$STUB_LOG"
RUN_ID=no-set "$C" role admin >"$work/role1.out" 2>&1 || true
check "role: updates the member in the run database" \
  grep -q "^psql .*-d good_flows_verify_test_dev .*set role = 'admin'.*member@example.com.*Acme Corp" "$STUB_LOG"
check "role: says the new role" grep -q 'member@example.com is now admin' "$work/role1.out"
: >"$STUB_LOG"
status=0
RUN_ID=no-set "$C" role owner >"$work/role2.out" 2>&1 || status=$?
check "role: refuses any other role" bash -c "[[ $status -ne 0 ]] && ! grep -q '^psql' '$STUB_LOG'"
stub psql ':'
status=0
RUN_ID=no-set "$C" role admin >"$work/role4.out" 2>&1 || status=$?
check "role: without the plain member, says to launch a new run" \
  bash -c "[[ $status -ne 0 ]] && grep -q 'has no member@example.com.*launch a new run' '$work/role4.out'"
sed -i 's/^GF_DB=.*/GF_DB=good_flows_dev/' "$scratch/.verify/goodflows/no-set/instance.env"
: >"$STUB_LOG"
status=0
RUN_ID=no-set "$C" role admin >"$work/role3.out" 2>&1 || status=$?
check "role: refuses a database no run made" bash -c "[[ $status -ne 0 ]] && ! grep -q '^psql' '$STUB_LOG'"
check "role: then says to launch a new run" grep -q 'not a run database; launch a new run' "$work/role3.out"

exit $((failures > 0))
