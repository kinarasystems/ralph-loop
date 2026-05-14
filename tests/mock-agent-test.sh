#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/helpers.sh"

setup_test_tmpdir "ralph-mock-agent"

test_mock_agent_loop_once() {
  local repo mock_agent state_dir output
  repo="$(create_temp_repo repo-mock main)"
  setup_ralph_env "mock-agent"

  cat > "$repo/app.txt" <<'EOF'
seed
EOF
  git -C "$repo" add app.txt
  git -C "$repo" commit -m "chore: seed repo" -q

  mock_agent="$TEST_TMP_ROOT/mock-agent.sh"
  cat > "$mock_agent" <<'EOF'
#!/bin/bash
set -euo pipefail
prompt="$(cat)"
printf "%s\n" "$prompt" > "$PWD/mock-agent-prompt.txt"
printf "mock agent touched repo\n" > "$PWD/project/mock-agent-output.txt"
echo "<promise>COMPLETE</promise>"
EOF
  chmod +x "$mock_agent"

  export RALPH_AGENT_CMD_HTL="$mock_agent"
  export RALPH_AGENT_CMD_AFK="$mock_agent"
  export RALPH_AGENT_CMD_INTERACTIVE="codex"

  "$RALPH_RUN" --setup-only --repo "$repo" --allow-main >/dev/null
  state_dir="$RALPH_STATE_DIR/$RALPH_STATE_KEY"
  cat > "$state_dir/prd.json" <<'EOF'
{
  "schemaVersion": "2.0",
  "branchName": "main",
  "task": {
    "title": "Mock agent validation",
    "source": {
      "type": "test",
      "issueRef": null
    }
  },
  "repoContext": {
    "summary": "Mock agent test repo",
    "keyFiles": [
      {
        "path": "app.txt",
        "whyItMatters": "Seed file proving the repo exists"
      }
    ],
    "constraints": [
      "Keep the test minimal and deterministic"
    ]
  },
  "userStories": [
    {
      "id": "US-MOCK-001",
      "title": "Mock task",
      "acceptanceCriteria": ["Write a file"],
      "priority": 1,
      "passes": false,
      "storyIntent": "Exercise one build iteration with a mock agent.",
      "implementationHints": ["Write one file into the repo overlay."],
      "testStrategy": ["Check that the expected file was written."],
      "risks": ["Prompt plumbing may not reach the mock agent."],
      "notes": ""
    }
  ]
}
EOF

  output="$("$RALPH_RUN" build --once --repo "$repo" --allow-main)"

  assert_contains "$output" "<promise>COMPLETE</promise>" "mock agent output should be surfaced"
  assert_file_exists "$repo/mock-agent-output.txt"
  assert_file_exists "$RALPH_OVERLAY_DIR/$RALPH_STATE_KEY/mock-agent-prompt.txt"
  assert_file_exists "$state_dir/last-run.log"
  assert_file_contains "$state_dir/last-run.log" "<promise>COMPLETE</promise>"
  assert_file_contains "$RALPH_OVERLAY_DIR/$RALPH_STATE_KEY/mock-agent-prompt.txt" "$state_dir/current-task.json"
}

run_test "mock agent build --once" test_mock_agent_loop_once

finish_tests
