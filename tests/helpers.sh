#!/bin/bash
set -euo pipefail

TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$TESTS_DIR/.." && pwd)"
RALPH_RUN="$REPO_ROOT/bin/ralph-run"

TEST_TMP_ROOT=""
TEST_COUNT=0
TEST_PASS_COUNT=0
TEST_FAIL_COUNT=0

setup_test_tmpdir() {
  local prefix="${1:-ralph-tests}"
  TEST_TMP_ROOT="$(mktemp -d "/tmp/${prefix}.XXXXXX")"
  trap cleanup_test_tmpdir EXIT
}

cleanup_test_tmpdir() {
  if [ -n "${TEST_TMP_ROOT:-}" ] && [ -d "$TEST_TMP_ROOT" ]; then
    rm -rf "$TEST_TMP_ROOT"
  fi
}

fail() {
  echo "$*" >&2
  return 1
}

pass_line() {
  echo "PASS: $1"
}

fail_line() {
  echo "FAIL: $1"
}

run_test() {
  local name="$1"
  shift
  TEST_COUNT=$((TEST_COUNT + 1))
  local status=0
  set +e
  (
    set -e
    "$@"
  )
  status=$?
  set -e
  if [ "$status" -eq 0 ]; then
    TEST_PASS_COUNT=$((TEST_PASS_COUNT + 1))
    pass_line "$name"
  else
    TEST_FAIL_COUNT=$((TEST_FAIL_COUNT + 1))
    fail_line "$name"
  fi
}

finish_tests() {
  echo "Summary: ${TEST_PASS_COUNT} passed, ${TEST_FAIL_COUNT} failed"
  [ "$TEST_FAIL_COUNT" -eq 0 ]
}

assert_eq() {
  local expected="$1"
  local actual="$2"
  local message="${3:-expected '$expected', got '$actual'}"
  [ "$expected" = "$actual" ] || fail "$message"
}

assert_ne() {
  local left="$1"
  local right="$2"
  local message="${3:-values should differ}"
  [ "$left" != "$right" ] || fail "$message"
}

assert_contains() {
  local haystack="$1"
  local needle="$2"
  local message="${3:-missing '$needle'}"
  [[ "$haystack" == *"$needle"* ]] || fail "$message"
}

assert_not_contains() {
  local haystack="$1"
  local needle="$2"
  local message="${3:-unexpected '$needle'}"
  [[ "$haystack" != *"$needle"* ]] || fail "$message"
}

assert_file_exists() {
  local path="$1"
  [ -f "$path" ] || fail "missing file: $path"
}

assert_dir_exists() {
  local path="$1"
  [ -d "$path" ] || fail "missing directory: $path"
}

assert_symlink_exists() {
  local path="$1"
  [ -L "$path" ] || fail "missing symlink: $path"
}

assert_not_exists() {
  local path="$1"
  [ ! -e "$path" ] || fail "unexpected path exists: $path"
}

assert_file_contains() {
  local path="$1"
  local needle="$2"
  local message="${3:-$path missing '$needle'}"
  grep -Fq "$needle" "$path" || fail "$message"
}

assert_file_not_contains() {
  local path="$1"
  local needle="$2"
  local message="${3:-$path unexpectedly contains '$needle'}"
  if grep -Fq "$needle" "$path"; then
    fail "$message"
  fi
}

line_count_for() {
  local path="$1"
  local needle="$2"
  grep -Fx "$needle" "$path" 2>/dev/null | wc -l | tr -d ' '
}

create_temp_repo() {
  local name="$1"
  local branch="$2"
  local repo_dir="$TEST_TMP_ROOT/$name"
  mkdir -p "$repo_dir"
  git -C "$repo_dir" init -q
  git -C "$repo_dir" config user.name "Ralph Tests"
  git -C "$repo_dir" config user.email "ralph-tests@example.com"
  git -C "$repo_dir" checkout -b "$branch" -q
  printf "# %s\n" "$name" > "$repo_dir/README.md"
  git -C "$repo_dir" add README.md
  git -C "$repo_dir" commit -m "chore: init test repo" -q
  echo "$repo_dir"
}

setup_ralph_env() {
  local key="$1"
  export RALPH_TOOL_DIR="$REPO_ROOT"
  export RALPH_STATE_DIR="$TEST_TMP_ROOT/state"
  export RALPH_OVERLAY_DIR="$TEST_TMP_ROOT/overlay"
  export RALPH_STATE_KEY="$key"
}

extract_bash_function() {
  local function_name="$1"
  local script_path="${2:-$RALPH_RUN}"
  RALPH_SOURCE_ONLY=1 RALPH_TOOL_DIR="$REPO_ROOT" bash -lc "source \"$script_path\" >/dev/null 2>&1; declare -f \"$function_name\""
}

load_ralph_functions() {
  local fn
  for fn in "$@"; do
    local body
    body="$(extract_bash_function "$fn")"
    [ -n "$body" ] || fail "could not extract function: $fn"
    eval "$body"
  done
}
