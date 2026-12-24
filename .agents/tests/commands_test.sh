#!/usr/bin/env bash
# Offline acceptance tests for the .agents commands. Uses stub mix, elixir
# and erl in a throwaway git checkout, so it needs no Elixir or network.
# Run: .agents/tests/commands_test.sh
set -uo pipefail

SRC="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
FAILS=0
PASSES=0

check() {
  local label="$1"
  shift
  if "$@"; then PASSES=$((PASSES + 1)); else FAILS=$((FAILS + 1)); echo "FAIL: $label"; fi
}

STUB_REAL_ERL="$(command -v erl || true)"
export STUB_REAL_ERL
mkdir -p "$WORK/bin"
cat >"$WORK/bin/mix" <<'EOF'
#!/usr/bin/env bash
echo "mix $*" >>"$STUB_CALLS"
for name in OPENAI_API_KEY ANTHROPIC_API_KEY; do
  [[ -z "${!name:-}" ]] || { echo "provider key leaked: $name"; exit 42; }
done
[[ "$1" == local.* || "$1" == deps.get || "$1" == compile ]] ||
  [[ "${HEX_OFFLINE:-}" == 1 && "${HTTPS_PROXY:-}" == http://127.0.0.1:9 && -z "${NO_PROXY:-}" ]] ||
  { echo "network allowed"; exit 43; }
[[ -z "${GENERIC_API_KEY:-}" ]] || { echo "provider key leaked: GENERIC_API_KEY"; exit 42; }
[[ "${STUB_LIVE:-}" == "$1" ]] && { echo "** (Tune.Error) attempted live call to api.openai.com"; exit 44; }
[[ "${STUB_FAIL:-}" == "$1" ]] && { echo "stub failure in $1 ${STUB_SENTINEL:-}"; exit "${STUB_CODE:-1}"; }
if [[ "${STUB_NET:-}" == curl ]]; then
  curl -sS --max-time 5 https://api.openai.com/v1/models
  exit $?
fi
if [[ "${STUB_NET:-}" == beam ]]; then
  "$STUB_REAL_ERL" -noshell -eval 'R = gen_tcp:connect("api.openai.com", 443, [], 5000), io:format("~p~n", [R]), halt(case R of {ok, _} -> 0; _ -> 7 end).'
  exit $?
fi
if [[ "$1" == test* && -n "${STUB_RESULT+x}" ]]; then
  printf 'Running ExUnit with seed: 1\n%s\n' "$STUB_RESULT"
  exit "${STUB_TEST_CODE:-0}"
fi
if [[ "$1" == test* ]]; then
  if [[ -n "${STUB_EMPTY:-}" ]]; then echo "0 tests, 0 failures"; exit 0; fi
  if [[ "$*" == *test/perf* ]]; then
    echo "  * test four concurrent replays keep every case and score without model calls (812.4ms) [L#5]"
    [[ -n "${STUB_BENCH_MISSING:-}" ]] || echo "500-row replay median 3.49 ms across 5 samples"
    echo "2 tests, 0 failures"
  else
    echo "Result: 14 passed (2 properties, 12 tests)"
  fi
fi
exit 0
EOF
printf '#!/usr/bin/env bash\necho 1.20.4\n' >"$WORK/bin/elixir"
printf '#!/usr/bin/env bash\nprintf 29\n' >"$WORK/bin/erl"
chmod +x "$WORK/bin/"*
export PATH="$WORK/bin:$PATH" STUB_CALLS="$WORK/calls"
unset TUNE_AGENTS_STATE TUNE_SEED

R="$WORK/repo"
mkdir -p "$R/deps/req_llm" "$R/deps/llm_db" "$R/deps/plumbline" "$R/_build/test"
cp -R "$SRC" "$R/.agents"
printf '%%{\n  "req_llm": {:hex, :req_llm, "1.33.0", "x"},\n  "llm_db": {:hex, :llm_db, "2026.12.1", "x"},\n  "plumbline": {:git, "https://github.com/agentjido/plumbline.git", "abc123", []},\n}\n' >"$R/mix.lock"
printf '/tmp/\n/deps/\n/_build/\n' >"$R/.gitignore"
git -C "$R" init -q -b main
git -C "$R" -c user.email=t@example.com -c user.name=t add -A
git -C "$R" -c user.email=t@example.com -c user.name=t commit -qm init

A="$R/.agents"
latest() { ls -1td "$R/tmp/agents/runs"/*/ | head -1; }
json() { "$A/summarize" --json "$(latest)"; }
has() { grep -q -- "$2" <<<"$1"; }

for cmd in setup resume preflight verify benchmark summarize; do
  out="$(env -u PATH /usr/bin/env PATH="/usr/bin:/bin" "$A/$cmd" --help)"
  check "$cmd --help works without Mix" has "$out" "Usage: .agents/$cmd"
done
"$A/verify" --bogus >/dev/null 2>&1
check "unknown option is a usage error" test $? -eq 2

out="$("$A/resume")"
check "resume before setup asks for setup" test $? -eq 1
check "resume names the recovery" has "$out" "Recovery: .agents/setup"

"$A/setup" >/dev/null
check "clean setup passes" test $? -eq 0
check "setup uses the locked deps" grep -q "mix deps.get --check-locked" "$STUB_CALLS"
check "setup records the Git revision" grep -q "tool.plumbline=abc123" "$R/tmp/agents/state.env"
check "setup records ReqLLM" grep -q "tool.req_llm=1.33.0" "$R/tmp/agents/state.env"

"$A/resume" >/dev/null
check "warm resume reports no change" test $? -eq 0
"$A/preflight" >/dev/null
check "preflight passes after setup" test $? -eq 0

printf '  "plumbline": {:hex, :plumbline, "0.7.0", "x"},\n' >>"$R/mix.lock"
out="$("$A/resume")"
check "changed lockfile fails resume" test $? -eq 1
check "resume reports the lock digest" has "$out" "changed lock_digest"
out="$("$A/preflight")"
check "preflight fails on a changed lockfile" test $? -eq 1
check "preflight gives the recovery" has "$out" "recovery: .agents/setup"
git -C "$R" checkout -q -- mix.lock

: >"$STUB_CALLS"
OPENAI_API_KEY=sk-test GENERIC_API_KEY=k NO_PROXY="*" TUNE_SEED=7 "$A/verify" --quick >/dev/null
check "quick verify passes and strips provider keys" test $? -eq 0
check "quick verify records the seed" grep -q -- "--seed 7" "$STUB_CALLS"
j="$(json)"
check "summary has schema 1" has "$j" '"schema_version": 1'
check "summary has the scope" has "$j" '"scope": "quick"'
check "summary has the sha" has "$j" "\"sha\": \"$(git -C "$R" rev-parse HEAD)\""
check "summary has test and property counts" has "$j" '"tests": 12, "properties": 2'
check "summary uses relative logs" has "$j" '"log": "logs/quick.log"'
check "summary hides the key" bash -c '! grep -rq sk-test "$1"' _ "$(latest)"
check "summary has no absolute paths" bash -c '! grep -q "$1" "$2/summary.json"' _ "$WORK" "$(latest)"

: >"$STUB_CALLS"
"$A/summarize" "$(latest)" >/dev/null
check "summarize passes a fresh pass" test $? -eq 0
check "summarize does not start Mix" test ! -s "$STUB_CALLS"

STUB_LIVE=test "$A/verify" --quick >/dev/null
check "an attempted live call fails the run with its exit code" test $? -eq 44

for name in OPENAI_API_KEY GENERIC_API_KEY; do
  check "guard removes $name before assignments" env "$name=fake" bash -c \
    '. "$1/lib/common.sh"; offline_guard; g=" ${GUARD[*]} "; [[ "$g" == *" -u $2 "* && "${g%%HEX_OFFLINE=1*}" == *"-u $2"* && "${g#*HEX_OFFLINE=1}" != *" -u "* ]]' \
    _ "$A" "$name"
done

if [[ -n "$STUB_REAL_ERL" ]]; then
  STUB_NET=beam "$A/verify" --quick >/dev/null
  check "a BEAM connection to a provider host fails the run" test $? -eq 7
  check "the BEAM resolver refused the provider host" grep -q "nxdomain" "$(latest)logs/quick.log"
else
  echo "skip: erl missing, BEAM network double not run"
fi

if command -v curl >/dev/null; then
  STUB_NET=curl OPENAI_API_KEY=sk-test "$A/verify" --quick >/dev/null
  code=$?
  check "an attempted network call fails the run with curl's exit code" test "$code" -eq 7
  check "the network call hit the blocked local proxy" grep -q "127.0.0.1" "$(latest)logs/quick.log"
else
  echo "skip: curl missing, network double not run"
fi

summary_case() {
  local label="$1" line="$2" native="$3" want="$4" note="${5:-}"
  STUB_RESULT="$line" STUB_TEST_CODE="$native" "$A/verify" --quick >/dev/null
  check "$label exits $want" test $? -eq "$want"
  [[ -z "$note" ]] || check "$label notes $note" has "$(json)" "\"note\": \"$note\""
}
summary_case "1.20 tests with exclusions" "Result: 70 passed, 6437 excluded" 0 0
check "1.20 counts are read" has "$(json)" '"tests": 70, "properties": null, "doctests": null, "failures": 0, "excluded": 6437'
summary_case "1.20 all excluded" "Result: 0 tests, 6437 excluded" 0 1 "no tests ran"
summary_case "1.20 all excluded keeps native exit" "Result: 0 tests, 6437 excluded" 1 1
summary_case "1.20 partial failure" "Result: 69/70 passed, 6437 excluded" 2 2
check "1.20 failure count is read" has "$(json)" '"tests": 70, "properties": null, "doctests": null, "failures": 1'
summary_case "a pass line with a nonzero exit" "Result: 70 passed" 3 3
summary_case "older all excluded" "0 tests, 0 failures, 12 excluded" 0 1 "no tests ran"
summary_case "older passing summary" "1 doctest, 2 properties, 45 tests, 0 failures" 0 0
summary_case "unknown summary" "Finished in 0.1 seconds" 0 1 "no test summary found"

STUB_EMPTY=1 "$A/verify" --quick >/dev/null
check "an empty test selection fails" test $? -eq 1
check "empty selection is explained" has "$(json)" '"note": "no tests ran"'

STUB_FAIL=quality STUB_CODE=7 STUB_SENTINEL=SENTINEL-raw-row-7f3a "$A/verify" >/dev/null
check "forced failure keeps the native exit code" test $? -eq 7
j="$(json)"
check "failing run status is failed" has "$j" '"status": "failed"'
check "first failure is quality" has "$j" '"first_failure": {"step": "quality", "exit_code": 7'
check "later steps are unrun" has "$j" '"name": "plumbline.climb", "command": "mix plumbline.climb", "status": "unrun"'
out="$("$A/summarize" "$(latest)")"
check "text summary names the first failure" has "$out" "First failure: quality (exit 7), log logs/quality.log"
check "the failed log holds the sentinel" grep -q SENTINEL-raw-row-7f3a "$(latest)logs/quality.log"
check "text summary omits log contents" bash -c '! grep -q SENTINEL <<<"$1"' _ "$out"
check "JSON summary omits log contents" bash -c '! grep -q SENTINEL <<<"$1"' _ "$j"
check "saved summary omits log contents" bash -c '! grep -q SENTINEL "$1/summary.json"' _ "$(latest)"
check "verify output omits log contents" bash -c \
  '! STUB_FAIL=quality STUB_SENTINEL=SENTINEL-raw-row-7f3a "$1/verify" 2>&1 | grep -q SENTINEL' _ "$A"

"$A/verify" >/dev/null
check "full verify passes with all steps" test $? -eq 0
check "full verify runs plumbline in order" bash -c \
  'grep "^mix plumbline" "$1" | tr "\n" " " | grep -q "mix plumbline --only package_rules mix plumbline mix plumbline.climb"' _ "$STUB_CALLS"

"$A/benchmark" >/dev/null
check "benchmark passes with both cases" test $? -eq 0
j="$(json)"
check "benchmark records the median" has "$j" '"bench_500_median_ms": 3.49'
check "benchmark records the load run" has "$j" '"load_4x1000_duration_ms": 812.4'
STUB_BENCH_MISSING=1 "$A/benchmark" >/dev/null
check "a missing benchmark case fails" test $? -eq 1

mkdir -p "$R/tmp/agents/runs/99999999T000000Z-quick/logs"
printf 'schema_version=1\nsha=%s\nscope=quick\nstatus=incomplete\n' "$(git -C "$R" rev-parse HEAD)" \
  >"$R/tmp/agents/runs/99999999T000000Z-quick/run.env"
: >"$R/tmp/agents/runs/99999999T000000Z-quick/steps.tsv"
"$A/summarize" >/dev/null
check "an incomplete run does not pass" test $? -eq 1
rm -rf "$R/tmp/agents/runs/99999999T000000Z-quick"

"$A/verify" --quick >/dev/null
passed_run="$(latest)"
echo change >"$R/new_file.ex"
out="$("$A/summarize" "$passed_run")"
check "a changed worktree makes an old pass stale" test $? -eq 1
check "stale reason is shown" has "$out" "stale"
rm "$R/new_file.ex"
git -C "$R" -c user.email=t@example.com -c user.name=t commit -qm next --allow-empty
"$A/summarize" "$passed_run" >/dev/null
check "a new revision makes an old pass stale" test $? -eq 1

echo "$PASSES passed, $FAILS failed"
[[ $FAILS -eq 0 ]]
