#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/helpers.sh"

setup_test_tmpdir "ralph-unit"
load_ralph_functions \
  hash_path \
  is_positive_int \
  agent_runtime_from_command \
  agent_instruction_filename \
  detect_agent_defaults \
  escape_sed \
  checksum_file \
  extract_current_task \
  e2b_state_files \
  e2b_sync_state_down \
  e2b_cleanup \
  compute_output_hash

test_hash_path_consistent() {
  local first second
  first="$(hash_path "/tmp/example/path")"
  second="$(hash_path "/tmp/example/path")"
  assert_eq "$first" "$second" "hash_path should be deterministic"
  [[ "$first" =~ ^[0-9a-f]{8}$ ]] || fail "hash_path should return 8 hex chars, got '$first'"
}

test_is_positive_int() {
  local valid invalid
  for valid in 1 10 999; do
    is_positive_int "$valid" || fail "expected valid positive int: $valid"
  done
  for invalid in 0 -1 abc "" 1.5; do
    if is_positive_int "$invalid"; then
      fail "expected invalid positive int: '$invalid'"
    fi
  done
}

test_escape_sed() {
  local escaped
  escaped="$(escape_sed 'a\b&c|d')"
  assert_eq 'a\\b\&c\|d' "$escaped" "escape_sed should escape backslash, ampersand, and pipe"
}

test_compute_output_hash_uses_last_20_lines() {
  local content_a content_b content_c hash_a hash_b hash_c
  content_a="$(printf 'head-a\nhead-b\nhead-c\nhead-d\nhead-e\n'; seq 1 20 | sed 's/^/line-/')"
  content_b="$(printf 'other-a\nother-b\nother-c\nother-d\nother-e\n'; seq 1 20 | sed 's/^/line-/')"
  content_c="$(printf 'head-a\nhead-b\nhead-c\nhead-d\nhead-e\n'; seq 1 20 | sed 's/^/changed-/')"
  hash_a="$(compute_output_hash "$content_a")"
  hash_b="$(compute_output_hash "$content_b")"
  hash_c="$(compute_output_hash "$content_c")"
  assert_eq "$hash_a" "$hash_b" "compute_output_hash should ignore content before the last 20 lines"
  assert_ne "$hash_a" "$hash_c" "compute_output_hash should change when the last 20 lines change"
  [[ "$hash_a" =~ ^[0-9a-f]{8}$ ]] || fail "compute_output_hash should return 8 hex chars, got '$hash_a'"
}

test_agent_runtime_from_command() {
  assert_eq "claude" "$(agent_runtime_from_command 'claude -p')" "claude runtime not detected"
  assert_eq "codex" "$(agent_runtime_from_command 'codex exec')" "codex runtime not detected"
  assert_eq "pi" "$(agent_runtime_from_command 'pi -p')" "pi runtime not detected"
  assert_eq "" "$(agent_runtime_from_command 'unknown')" "unknown runtime should be empty"
}

test_agent_instruction_filename() {
  assert_eq "CLAUDE.md" "$(agent_instruction_filename 'claude')" "claude instruction file mismatch"
  assert_eq "AGENTS.md" "$(agent_instruction_filename 'codex')" "codex instruction file mismatch"
  assert_eq "" "$(agent_instruction_filename 'pi')" "pi should not have an instruction file"
}

test_detect_agent_defaults() {
  local bin_dir output line_count
  bin_dir="$TEST_TMP_ROOT/mock-bin"
  mkdir -p "$bin_dir"
  cat > "$bin_dir/claude" <<'EOF'
#!/bin/bash
exit 0
EOF
  chmod +x "$bin_dir/claude"

  output="$(PATH="$bin_dir:$PATH" bash -lc "$(extract_bash_function detect_agent_defaults); detect_agent_defaults")"
  line_count="$(printf "%s\n" "$output" | wc -l | tr -d ' ')"
  assert_eq "3" "$line_count" "detect_agent_defaults should print 3 lines"
  assert_eq "claude -p" "$(printf "%s\n" "$output" | sed -n '1p')" "unexpected HTL default"
  assert_eq "claude -p --permission-mode auto" "$(printf "%s\n" "$output" | sed -n '2p')" "unexpected AFK default"
  assert_eq "claude" "$(printf "%s\n" "$output" | sed -n '3p')" "unexpected runtime name"
}

test_is_autoresearch_conditional() {
  local body
  body="$(extract_bash_function isAutoresearchShCommand || true)"
  if [ -z "$body" ]; then
    pass_line "isAutoresearchShCommand not present; skipped"
    return 0
  fi
  eval "$body"
  isAutoresearchShCommand "autoresearch.sh --topic test" || fail "expected autoresearch pattern to match"
}

test_e2b_sync_state_down_warns_and_continues() {
  local mock_bin_dir output state_file
  setup_ralph_env "unit-e2b-state-down"
  mkdir -p "$RALPH_STATE_DIR/$RALPH_STATE_KEY"
  export STATE_DIR="$RALPH_STATE_DIR/$RALPH_STATE_KEY"
  export E2B_SANDBOX_ID="sbx-test"
  export E2B_HOME="/home/user"
  mock_bin_dir="$TEST_TMP_ROOT/mock-e2b-sync"
  mkdir -p "$mock_bin_dir"
  cat > "$mock_bin_dir/ralph-e2b" <<'EOF'
#!/bin/bash
remote_path="$3"
local_path="$4"
if [[ "$remote_path" == *"progress.txt" ]]; then
  exit 1
fi
printf "downloaded\n" > "$local_path"
EOF
  chmod +x "$mock_bin_dir/ralph-e2b"
  export RALPH_E2B_BIN="$mock_bin_dir/ralph-e2b"

  output="$(e2b_sync_state_down 2>&1)"
  assert_contains "$output" "Warning: failed to download state file from sandbox: progress.txt"
  state_file="$STATE_DIR/AGENTS.md"
  assert_file_exists "$state_file"
}

test_e2b_cleanup_removes_lockfile() {
  local mock_bin_dir
  setup_ralph_env "unit-e2b-cleanup"
  mkdir -p "$RALPH_STATE_DIR/$RALPH_STATE_KEY"
  export STATE_DIR="$RALPH_STATE_DIR/$RALPH_STATE_KEY"
  export E2B_SANDBOX_LOCKFILE="$STATE_DIR/.e2b-sandbox-id"
  export E2B_SANDBOX_ID="sbx-cleanup"
  printf "%s\n" "$E2B_SANDBOX_ID" > "$E2B_SANDBOX_LOCKFILE"
  mock_bin_dir="$TEST_TMP_ROOT/mock-e2b-cleanup"
  mkdir -p "$mock_bin_dir"
  cat > "$mock_bin_dir/ralph-e2b" <<'EOF'
#!/bin/bash
exit 0
EOF
  chmod +x "$mock_bin_dir/ralph-e2b"
  export RALPH_E2B_BIN="$mock_bin_dir/ralph-e2b"

  e2b_cleanup
  assert_not_exists "$E2B_SANDBOX_LOCKFILE"
  assert_eq "" "${E2B_SANDBOX_ID:-}" "e2b_cleanup should clear sandbox id"
}

test_extract_current_task_preserves_v2_fields() {
  setup_ralph_env "unit-extract-current-task"
  mkdir -p "$RALPH_STATE_DIR/$RALPH_STATE_KEY"
  export STATE_DIR="$RALPH_STATE_DIR/$RALPH_STATE_KEY"

  cat > "$STATE_DIR/prd.json" <<'EOF'
{
  "branchName": "ralph/v2-fields",
  "userStories": [
    {
      "id": "US-001",
      "title": "Preserve v2 fields",
      "acceptanceCriteria": [
        {
          "id": "AC-001",
          "text": "Use structured acceptance criteria",
          "priority": "required",
          "verification": {
            "method": "automated-test",
            "hint": "Assert the extracted task keeps this hint"
          }
        }
      ],
      "priority": 1,
      "passes": false,
      "storyIntent": "Explain the why",
      "implementationHints": ["Reuse the current selector"],
      "testStrategy": ["Add a jq preservation regression test"],
      "risks": ["Dropping nested fields during extraction"],
      "notes": ""
    }
  ]
}
EOF

  extract_current_task

  assert_file_contains "$STATE_DIR/current-task.json" '"implementationHints"'
  assert_file_contains "$STATE_DIR/current-task.json" 'Reuse the current selector'
  assert_file_contains "$STATE_DIR/current-task.json" '"testStrategy"'
  assert_file_contains "$STATE_DIR/current-task.json" 'Add a jq preservation regression test'
}

test_validator_accepts_v2_prd() {
  local prd_file output
  prd_file="$TEST_TMP_ROOT/validator-valid.json"
  cat > "$prd_file" <<'EOF'
{
  "schemaVersion": "2.0",
  "branchName": "ralph/validator",
  "task": {
    "title": "Validator test",
    "source": {
      "type": "unit-test",
      "issueRef": null
    }
  },
  "repoContext": {
    "summary": "Validator fixture",
    "keyFiles": [],
    "constraints": []
  },
  "userStories": [
    {
      "id": "US-001",
      "title": "Valid story",
      "acceptanceCriteria": [
        {
          "id": "AC-001",
          "text": "accept structured criteria",
          "priority": "required",
          "verification": {
            "method": "automated-test",
            "hint": "validator should accept this"
          }
        }
      ],
      "priority": 1,
      "passes": false,
      "storyIntent": "Validate schema fixture",
      "implementationHints": [],
      "testStrategy": [],
      "risks": [],
      "notes": ""
    }
  ]
}
EOF

  output="$(python3 "$REPO_ROOT/scripts/validate_prd.py" "$prd_file")"
  assert_eq "1" "$output" "validator should print story count"
}

test_validator_rejects_invalid_passes() {
  local prd_file output status
  prd_file="$TEST_TMP_ROOT/validator-invalid.json"
  cat > "$prd_file" <<'EOF'
{
  "schemaVersion": "2.0",
  "branchName": "ralph/validator",
  "task": {
    "title": "Validator test",
    "source": {
      "type": "unit-test",
      "issueRef": null
    }
  },
  "repoContext": {
    "summary": "Validator fixture",
    "keyFiles": [],
    "constraints": []
  },
  "userStories": [
    {
      "id": "US-001",
      "title": "Invalid passes",
      "acceptanceCriteria": ["x"],
      "priority": 1,
      "passes": "maybe",
      "storyIntent": "Reject invalid passes",
      "implementationHints": [],
      "testStrategy": [],
      "risks": [],
      "notes": ""
    }
  ]
}
EOF

  set +e
  output="$(python3 "$REPO_ROOT/scripts/validate_prd.py" "$prd_file" 2>&1)"
  status=$?
  set -e
  [ "$status" -ne 0 ] || fail "validator should reject invalid passes"
  assert_contains "$output" "passes must be false|true|\"skip\""
}

run_test "hash_path" test_hash_path_consistent
run_test "is_positive_int" test_is_positive_int
run_test "escape_sed" test_escape_sed
run_test "compute_output_hash" test_compute_output_hash_uses_last_20_lines
run_test "agent_runtime_from_command" test_agent_runtime_from_command
run_test "agent_instruction_filename" test_agent_instruction_filename
run_test "detect_agent_defaults" test_detect_agent_defaults
run_test "isAutoresearchShCommand" test_is_autoresearch_conditional
run_test "extract_current_task" test_extract_current_task_preserves_v2_fields
run_test "e2b_sync_state_down" test_e2b_sync_state_down_warns_and_continues
run_test "e2b_cleanup" test_e2b_cleanup_removes_lockfile
run_test "validator valid" test_validator_accepts_v2_prd
run_test "validator invalid passes" test_validator_rejects_invalid_passes

finish_tests
