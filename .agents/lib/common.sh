# Shared helpers for the .agents commands. Source it; do not run it.
# A run directory holds run.env (key=value), steps.tsv, summary.json and logs/.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
AGENTS_DIR="$ROOT/.agents"
STATE_DIR="${TUNE_AGENTS_STATE:-$ROOT/tmp/agents}"
RUNS_DIR="$STATE_DIR/runs"
SCHEMA_VERSION=1
BLOCKED_PROXY="http://127.0.0.1:9"
STEP_FIELDS="name status exit_code duration_ms tests properties doctests failures excluded log note command"

usage() { printf '%s\n' "$USAGE"; exit "${1:-0}"; }
die() { printf 'error: %s\n' "$*" >&2; exit 2; }

hash_stdin() {
  if command -v sha256sum >/dev/null; then sha256sum | cut -d' ' -f1; else shasum -a 256 | cut -d' ' -f1; fi
}

now_ms() {
  if [[ -n "${EPOCHREALTIME:-}" ]]; then
    local t="${EPOCHREALTIME/[.,]/}"
    echo $((10#${t:0:${#t}-3}))
  else
    echo $(($(date +%s) * 1000))
  fi
}

git_sha() { git -C "$ROOT" rev-parse HEAD 2>/dev/null || echo unknown; }
git_dirty() { [[ -n "$(git -C "$ROOT" status --porcelain 2>/dev/null)" ]] && echo true || echo false; }
tracked_digest() { git -C "$ROOT" diff HEAD --binary 2>/dev/null | hash_stdin; }

worktree_digest() {
  {
    git_sha
    git -C "$ROOT" diff HEAD --binary
    git -C "$ROOT" ls-files --others --exclude-standard | (cd "$ROOT" && git hash-object --stdin-paths)
  } 2>/dev/null | hash_stdin
}

lock_digest() {
  if [[ -f "$ROOT/mix.lock" ]]; then echo "sha256:$(hash_stdin <"$ROOT/mix.lock")"; else echo missing; fi
}

locked_version() {
  sed -nE -e "s/^ *\"$1\": \{:git, \"[^\"]+\", \"([[:xdigit:]]+)\".*/\1/p" \
    -e "s/^ *\"$1\": \{:hex, :$1, \"([^\"]+)\".*/\1/p" "$ROOT/mix.lock" 2>/dev/null | head -1
}

elixir_version() {
  command -v elixir >/dev/null && elixir --short-version 2>/dev/null || echo missing
}

otp_version() {
  command -v erl >/dev/null &&
    erl -noshell -eval 'io:put_chars(erlang:system_info(otp_release)), halt().' 2>/dev/null || echo missing
}

tool_lines() {
  echo "tool.elixir=$(elixir_version)"
  echo "tool.otp=$(otp_version)"
  local dep
  for dep in req_llm llm_db plumbline; do echo "tool.$dep=$(locked_version "$dep")"; done
}

require_elixir() {
  local have
  have="$(elixir_version)"
  if [[ "$have" != "$1".* && "$have" != "$1" ]]; then
    echo "Elixir $1 is required for this scope; found $have."
    echo "Recovery: install Elixir $1 with OTP 29 and run .agents/setup"
    return 1
  fi
  echo "Elixir $have"
}

offline_guard() {
  GUARD=(env)
  local name
  for name in $(compgen -e); do
    case "$name" in
      *_API_KEY | *_API_TOKEN | *_ACCESS_KEY* | *_SECRET* | HF_TOKEN | HEX_API_KEY | NO_PROXY | no_proxy)
        GUARD+=(-u "$name")
        ;;
    esac
  done
  mkdir -p "$STATE_DIR"
  printf '%s\n' '{lookup, [file]}.' '{hosts_file, ""}.' '{host, {127,0,0,1}, ["localhost"]}.' \
    '{host, {0,0,0,0,0,0,0,1}, ["localhost"]}.' >"$STATE_DIR/offline.inetrc"
  GUARD+=(HEX_OFFLINE=1 "ERL_INETRC=$STATE_DIR/offline.inetrc")
  for name in HTTP_PROXY HTTPS_PROXY ALL_PROXY http_proxy https_proxy all_proxy; do
    GUARD+=("$name=$BLOCKED_PROXY")
  done
}

run_set() {
  local key="$1" value="$2" file="$RUN_DIR/run.env"
  grep -v "^$key=" "$file" >"$file.tmp" || true
  printf '%s=%s\n' "$key" "$value" >>"$file.tmp"
  mv "$file.tmp" "$file"
}

run_init() {
  local scope="$1" stamp
  stamp="$(date -u +%Y%m%dT%H%M%SZ)"
  RUN_DIR="$RUNS_DIR/$stamp-$scope"
  [[ -e "$RUN_DIR" ]] && RUN_DIR="$RUN_DIR-$$"
  mkdir -p "$RUN_DIR/logs"
  : >"$RUN_DIR/steps.tsv"
  {
    echo "schema_version=$SCHEMA_VERSION"
    echo "sha=$(git_sha)"
    echo "dirty=$(git_dirty)"
    echo "worktree_digest=$(worktree_digest)"
    echo "lock_digest=$(lock_digest)"
    echo "scope=$scope"
    echo "started_at=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "status=incomplete"
    tool_lines
  } >"$RUN_DIR/run.env"
  GUARD=(env)
  FIRST_FAIL=""
  FIRST_CODE=0
  START_TRACKED="$(tracked_digest)"
  trap 'run_interrupted' INT TERM
  echo "Run directory: ${RUN_DIR#"$ROOT"/}"
}

run_interrupted() {
  run_set status incomplete
  write_summary_json "$RUN_DIR" >"$RUN_DIR/summary.json"
  echo "Interrupted: run left incomplete." >&2
  exit 130
}

record_step() {
  local IFS=$'\t' fields=() field
  for field in "$@"; do fields+=("${field:--}"); done
  printf '%s\n' "${fields[*]}" >>"$RUN_DIR/steps.tsv"
}

read_step() {
  local field
  IFS=$'\t' read -r $STEP_FIELDS || return 1
  for field in $STEP_FIELDS; do [[ "${!field}" == - ]] && printf -v "$field" '%s' ""; done
  return 0
}

summary_counts() {
  sed -E $'s/\x1b\\[[0-9;]*m//g' "$1" |
    grep -E '^(Result: |[0-9]+ (doctests?|propert(y|ies)|tests?|failures?)[ ,])' | tail -1 || true
}

count_of() {
  grep -oE "([0-9]+/)?[0-9]+ $2" <<<"$1" | head -1 | sed -E 's#^([0-9]+/)?([0-9]+).*#\2#' || true
}

parse_counts() {
  local line passed total
  line="$(summary_counts "$1")"
  tests="$(count_of "$line" 'tests?')"
  props="$(count_of "$line" 'propert(y|ies)')"
  docs="$(count_of "$line" 'doctests?')"
  fails="$(count_of "$line" 'failures?')"
  excl="$(count_of "$line" 'excluded')"
  if [[ "$line" =~ ^Result:\ (([0-9]+)/)?([0-9]+)\ passed ]]; then
    total="${BASH_REMATCH[3]}"
    passed="${BASH_REMATCH[2]:-$total}"
    fails=$((total - passed))
    [[ -n "$tests$props$docs" ]] || tests="$total"
  elif [[ "$line" == Result:* && -n "$tests$props$docs" ]]; then
    fails=0
  fi
}

_run() {
  local kind="$1" name="$2"
  shift 2
  local log="logs/${name//[^A-Za-z0-9._-]/_}.log" cmd="$*" code=0 start status note=""
  local tests="" props="" docs="" fails="" excl=""
  if [[ -n "$FIRST_FAIL" ]]; then
    record_step "$name" unrun "" "" "" "" "" "" "" "" "" "$cmd"
    echo "unrun   $name"
    return 0
  fi
  start="$(now_ms)"
  if declare -F "$1" >/dev/null; then
    (cd "$ROOT" && "$@") >"$RUN_DIR/$log" 2>&1 || code=$?
  else
    (cd "$ROOT" && "${GUARD[@]}" "$@") >"$RUN_DIR/$log" 2>&1 || code=$?
  fi
  local duration=$(($(now_ms) - start))
  status=passed
  [[ $code -ne 0 ]] && status=failed
  if [[ "$kind" == tests ]]; then
    parse_counts "$RUN_DIR/$log"
    if [[ -z "$(summary_counts "$RUN_DIR/$log")" ]]; then
      status=failed
      note="no test summary found"
    elif [[ $((${tests:-0} + ${props:-0} + ${docs:-0})) -eq 0 ]]; then
      status=failed
      note="no tests ran"
    fi
  fi
  record_step "$name" "$status" "$code" "$duration" "$tests" "$props" "$docs" "$fails" "$excl" "$log" "$note" "$cmd"
  printf '%-7s %s (%d ms)%s\n' "$status" "$name" "$duration" "${note:+ - $note}"
  if [[ "$status" == failed ]]; then
    FIRST_FAIL="$name"
    FIRST_CODE=$code
    if [[ $FIRST_CODE -eq 0 ]]; then FIRST_CODE=1; fi
  fi
}

run_step() { _run plain "$@"; }
run_test_step() { _run tests "$@"; }

run_finish() {
  if [[ -z "$FIRST_FAIL" && "$(tracked_digest)" != "$START_TRACKED" ]]; then
    record_step worktree failed 1 0 "" "" "" "" "" "" "tracked files changed during the run" "git diff HEAD"
    FIRST_FAIL=worktree
    FIRST_CODE=1
  fi
  if [[ -n "$FIRST_FAIL" ]]; then run_set status failed; else run_set status passed; fi
  run_set finished_at "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  write_summary_json "$RUN_DIR" >"$RUN_DIR/summary.json"
  trap - INT TERM
  "$AGENTS_DIR/summarize" "$RUN_DIR" || true
  return "$FIRST_CODE"
}

json_str() {
  local s="$1"
  s="${s//\\/\\\\}"
  s="${s//\"/\\\"}"
  s="${s//$'\t'/\\t}"
  s="${s//$'\n'/\\n}"
  s="${s//$'\r'/\\r}"
  printf '"%s"' "$s"
}

json_num() { if [[ "$1" =~ ^-?[0-9]+(\.[0-9]+)?$ ]]; then printf '%s' "$1"; else printf null; fi; }

env_get() { sed -n "s/^$2=//p" "$1/run.env" | tail -1; }

json_object_from_prefix() {
  local dir="$1" prefix="$2" kind="$3" sep="" key value
  printf '{'
  while IFS='=' read -r key value; do
    [[ "$key" == "$prefix".* ]] || continue
    printf '%s%s: ' "$sep" "$(json_str "${key#"$prefix".}")"
    if [[ "$kind" == num ]]; then json_num "$value"; else json_str "$value"; fi
    sep=", "
  done <"$dir/run.env"
  printf '}'
}

write_summary_json() {
  local dir="$1" fresh="${2:-true}" sep="" first="null"
  local name status exit_code duration_ms tests properties doctests failures excluded log note command
  printf '{\n'
  printf '  "schema_version": %s,\n' "$(json_num "$(env_get "$dir" schema_version)")"
  printf '  "repo": "tune",\n'
  printf '  "sha": %s,\n' "$(json_str "$(env_get "$dir" sha)")"
  printf '  "dirty": %s,\n' "$(env_get "$dir" dirty)"
  printf '  "worktree_digest": %s,\n' "$(json_str "$(env_get "$dir" worktree_digest)")"
  printf '  "lock_digest": %s,\n' "$(json_str "$(env_get "$dir" lock_digest)")"
  printf '  "tools": %s,\n' "$(json_object_from_prefix "$dir" tool str)"
  printf '  "scope": %s,\n' "$(json_str "$(env_get "$dir" scope)")"
  printf '  "status": %s,\n' "$(json_str "$(env_get "$dir" status)")"
  printf '  "fresh": %s,\n' "$fresh"
  printf '  "started_at": %s,\n' "$(json_str "$(env_get "$dir" started_at)")"
  printf '  "info": %s,\n' "$(json_object_from_prefix "$dir" info str)"
  printf '  "metrics": %s,\n' "$(json_object_from_prefix "$dir" metric num)"
  printf '  "steps": ['
  while read_step; do
    printf '%s\n    {"name": %s, "command": %s, "status": %s, "exit_code": %s, "duration_ms": %s, ' \
      "$sep" "$(json_str "$name")" "$(json_str "$command")" "$(json_str "$status")" \
      "$(json_num "$exit_code")" "$(json_num "$duration_ms")"
    printf '"counts": {"tests": %s, "properties": %s, "doctests": %s, "failures": %s, "excluded": %s}, ' \
      "$(json_num "$tests")" "$(json_num "$properties")" "$(json_num "$doctests")" \
      "$(json_num "$failures")" "$(json_num "$excluded")"
    printf '"log": %s, "note": %s}' "$( [[ -n "$log" ]] && json_str "$log" || printf null)" \
      "$( [[ -n "$note" ]] && json_str "$note" || printf null)"
    sep=","
    if [[ "$first" == null && "$status" == failed ]]; then
      first="{\"step\": $(json_str "$name"), \"exit_code\": $(json_num "$exit_code"), \"log\": $(json_str "$log")}"
    fi
  done <"$dir/steps.tsv"
  printf '\n  ],\n'
  printf '  "first_failure": %s\n' "$first"
  printf '}\n'
}
