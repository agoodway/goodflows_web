#!/usr/bin/env bash
# Runs .agents/setup against stub commands, so it checks the script's control
# flow without installing anything: setup must finish with or without a GitHub
# credential for the private goodflows release. Run: goodflows run tooling
set -euo pipefail

repo=$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)
failures=0

# $1: "none" (git has no credential) or "token" (it has one).
run_setup() {
  local work
  work=$(mktemp -d)
  mkdir -p "$work/repo/.agents" "$work/repo/app/config" "$work/bin" "$work/home/.mix/archives/hex-2.0.0" \
    "$work/home/.mix/elixir/1-19-otp-28" "$work/home/.local/share/goodflows/elixir-1.19.4/bin" \
    "$work/home/.local/share/goodflows/otp-28.1.1/bin"
  cp "$repo/.agents/setup" "$work/repo/.agents/setup"
  printf 'config :esbuild,\n  version: "0.0.1"\n\nconfig :tailwind,\n  version: "9.8.7",\n' \
    >"$work/repo/app/config/config.exs"
  touch "$work/home/.mix/elixir/1-19-otp-28/rebar3"

  stub() { printf '#!/usr/bin/env bash\necho "%s $*" >>"$STUB_LOG"\n%s\n' "$1" "${2:-}" >"$3"; chmod +x "$3"; }
  local bin=$work/bin tc=$work/home/.local/share/goodflows
  for cmd in apt-get curl unzip tar sha256sum gh goodflows; do stub "$cmd" "" "$bin/$cmd"; done
  stub sudo "" "$bin/sudo"
  stub dpkg-query "echo 'install ok installed'" "$bin/dpkg-query"
  stub mix "" "$tc/elixir-1.19.4/bin/mix"
  stub erl "" "$tc/otp-28.1.1/bin/erl"
  stub elixir "" "$tc/elixir-1.19.4/bin/elixir"
  if [[ $1 == token ]]; then
    stub git 'cat >/dev/null; echo password=test-token' "$bin/git"
    stub gh '[[ $1 == release && $2 == view ]] && echo v9.9.9; exit 0' "$bin/gh"
  else
    stub git "cat >/dev/null; echo \"fatal: could not read Username for 'https://github.com'\" >&2; exit 128" "$bin/git"
  fi

  local status=0
  STUB_LOG=$work/calls.log HOME=$work/home PATH="$bin:/usr/bin:/bin" \
    bash "$work/repo/.agents/setup" >"$work/out.log" 2>&1 || status=$?
  echo "$work $status"
}

check() {
  local name=$1
  shift
  if "$@"; then echo "ok    $name"; else echo "FAIL  $name"; failures=$((failures + 1)); fi
}

read -r work status < <(run_setup none)
check "no credential: setup exits 0" test "$status" -eq 0
check "no credential: setup reaches the end" grep -q 'GoodFlows orb setup ready' "$work/out.log"
check "no credential: deps, compile, and databases still run" \
  bash -c "grep -q 'mix deps.get --check-locked' '$work/calls.log' && grep -q 'mix ecto.migrate' '$work/calls.log'"
check "no credential: curl installs the configured Tailwind version" \
  bash -c "grep -q '^curl .*/v9.8.7/tailwindcss-linux-x64' '$work/calls.log' && test -x '$work/repo/app/_build/tailwind-linux-x64-9.8.7'"
check "no credential: warns and skips the CLI" grep -q 'skipping the goodflows CLI' "$work/out.log"
check "no credential: never calls gh" bash -c "! grep -q '^gh ' '$work/calls.log'"
[[ $failures -eq 0 ]] || { echo "--- setup output:"; cat "$work/out.log"; }

read -r work status < <(run_setup token)
check "credential: setup exits 0" test "$status" -eq 0
check "credential: downloads the release" grep -q '^gh release download v9.9.9' "$work/calls.log"

exit $((failures > 0))
