#!/bin/bash
# ABOUTME: Smoke tests for ralph-run: verifies setup, state files, flags, rendering, and cleanup.
# ABOUTME: Creates a temp git repo and exercises --setup-only, --status, --doctor, --version, --clean, and AFK log.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
TOOL_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
RALPH_RUN="$TOOL_ROOT/bin/ralph-run"

RALPH_QUIET="$TOOL_ROOT/bin/ralph-quiet"

if [ ! -x "$RALPH_RUN" ]; then
  echo "Missing executable: $RALPH_RUN" >&2
  exit 1
fi

if [ ! -x "$RALPH_QUIET" ]; then
  echo "Missing executable: $RALPH_QUIET" >&2
  exit 1
fi

TMP_ROOT="$(mktemp -d /tmp/ralph-smoke.XXXXXX)"
REPO_DIR="$TMP_ROOT/repo"
STATE_DIR="$TMP_ROOT/state"
OVERLAY_DIR="$TMP_ROOT/overlay"

cleanup() {
  rm -rf "$TMP_ROOT"
}
trap cleanup EXIT

mkdir -p "$REPO_DIR"
git -C "$REPO_DIR" init -q
git -C "$REPO_DIR" config user.name "Ralph Smoke"
git -C "$REPO_DIR" config user.email "ralph-smoke@example.com"
git -C "$REPO_DIR" checkout -b ralph/smoke -q
cat <<'EOF' > "$REPO_DIR/README.md"
# Ralph Smoke Test Repo
EOF
git -C "$REPO_DIR" add README.md
git -C "$REPO_DIR" commit -m "chore: init smoke repo" -q

export RALPH_STATE_DIR="$STATE_DIR"
export RALPH_OVERLAY_DIR="$OVERLAY_DIR"
export RALPH_AGENT_CMD_HTL="true"
export RALPH_AGENT_CMD_AFK="true"
export RALPH_AGENT_CMD_INTERACTIVE="true"
export RALPH_STATE_KEY="smoke-test"

echo "Running setup..."
"$RALPH_RUN" --setup-only --repo "$REPO_DIR" >/dev/null

echo "Verifying state files..."
test -f "$STATE_DIR/smoke-test/AGENTS.md"
test -f "$STATE_DIR/smoke-test/prd.json"
test -f "$STATE_DIR/smoke-test/progress.txt"
test -f "$STATE_DIR/smoke-test/IMPLEMENTATION_PLAN.md"
test -f "$STATE_DIR/smoke-test/guardrails.md" || { echo "FAIL: guardrails.md not created" >&2; exit 1; }

echo "Verifying overlay symlink..."
test -L "$OVERLAY_DIR/smoke-test/project"

echo "Running status..."
"$RALPH_RUN" --status --repo "$REPO_DIR" >/dev/null

echo "Running doctor..."
"$RALPH_RUN" --doctor --repo "$REPO_DIR" >/dev/null

echo "Testing --version..."
version_output=$("$RALPH_RUN" --version)
echo "$version_output" | grep -q "ralph-run" || { echo "FAIL: --version missing ralph-run" >&2; exit 1; }
expected_version="$(cat "$TOOL_ROOT/VERSION")"
echo "$version_output" | grep -q "ralph-run $expected_version" || { echo "FAIL: version output mismatch" >&2; exit 1; }

echo "Testing --tui-snippet..."
snippet_output=$("$RALPH_RUN" --tui-snippet --repo "$REPO_DIR")
test -n "$snippet_output" || { echo "FAIL: --tui-snippet is empty" >&2; exit 1; }
echo "$snippet_output" | grep -q "prd.json" || { echo "FAIL: --tui-snippet missing prd.json" >&2; exit 1; }
echo "$snippet_output" | grep -q "progress.txt" || { echo "FAIL: --tui-snippet missing progress.txt" >&2; exit 1; }

echo "Testing rendered templates have no raw placeholders..."
for f in "$OVERLAY_DIR/smoke-test/"*.runtime.md; do
  if grep -q '__STATE_DIR__\|__PROJECT_DIR__' "$f"; then
    echo "FAIL: raw placeholder in $f" >&2
    exit 1
  fi
done

echo "Testing TUI runtime files exist..."
test -f "$OVERLAY_DIR/smoke-test/ralph-tui-build.runtime.md" || { echo "FAIL: missing ralph-tui-build.runtime.md" >&2; exit 1; }
test -f "$OVERLAY_DIR/smoke-test/ralph-tui-plan.runtime.md" || { echo "FAIL: missing ralph-tui-plan.runtime.md" >&2; exit 1; }

echo "Testing --clean..."
test -d "$STATE_DIR/smoke-test"
echo "y" | "$RALPH_RUN" --clean --repo "$REPO_DIR" >/dev/null
test ! -d "$STATE_DIR/smoke-test" || { echo "FAIL: state dir not cleaned" >&2; exit 1; }
test ! -d "$OVERLAY_DIR/smoke-test" || { echo "FAIL: overlay dir not cleaned" >&2; exit 1; }

echo "Testing AFK log append..."
# Re-create state for the AFK test
"$RALPH_RUN" --setup-only --repo "$REPO_DIR" >/dev/null
export RALPH_AGENT_CMD_AFK="echo iteration-marker"
"$RALPH_RUN" build --iterations 2 --repo "$REPO_DIR" >/dev/null 2>&1 || true
log_file="$STATE_DIR/smoke-test/last-run.log"
if [ -f "$log_file" ]; then
  iter1_count=$(grep -c "=== Iteration 1 ===" "$log_file" || true)
  iter2_count=$(grep -c "=== Iteration 2 ===" "$log_file" || true)
  if [ "$iter1_count" -lt 1 ] || [ "$iter2_count" -lt 1 ]; then
    echo "FAIL: AFK log missing iteration headers (got iter1=$iter1_count, iter2=$iter2_count)" >&2
    exit 1
  fi
else
  echo "FAIL: AFK log file not created" >&2
  exit 1
fi

echo "Testing current-task.json created by AFK loop..."
task_file="$STATE_DIR/smoke-test/current-task.json"
test -f "$task_file" || { echo "FAIL: current-task.json not created" >&2; exit 1; }
if command -v jq >/dev/null 2>&1; then
  task_id=$(jq -r '.id // empty' "$task_file" 2>/dev/null || true)
  test -n "$task_id" || { echo "FAIL: current-task.json has no .id field" >&2; exit 1; }
fi

echo "Testing current-task.json created by --setup-only + build --once..."
echo "y" | "$RALPH_RUN" --clean --repo "$REPO_DIR" >/dev/null 2>&1 || true
"$RALPH_RUN" --setup-only --repo "$REPO_DIR" >/dev/null
export RALPH_AGENT_CMD_HTL="true"
"$RALPH_RUN" build --once --repo "$REPO_DIR" >/dev/null 2>&1 || true
task_file="$STATE_DIR/smoke-test/current-task.json"
test -f "$task_file" || { echo "FAIL: current-task.json not created by build --once" >&2; exit 1; }

echo "Restoring state for remaining tests..."
echo "y" | "$RALPH_RUN" --clean --repo "$REPO_DIR" >/dev/null 2>&1 || true
"$RALPH_RUN" --setup-only --repo "$REPO_DIR" >/dev/null
export RALPH_AGENT_CMD_AFK="echo iteration-marker"
"$RALPH_RUN" build --iterations 2 --repo "$REPO_DIR" >/dev/null 2>&1 || true

echo "Testing ralph-quiet (pass)..."
quiet_pass=$("$RALPH_QUIET" echo hello)
echo "$quiet_pass" | grep -q "✓ echo" || { echo "FAIL: ralph-quiet pass output missing checkmark" >&2; exit 1; }
line_count=$(echo "$quiet_pass" | wc -l | tr -d ' ')
if [ "$line_count" -ne 1 ]; then
  echo "FAIL: ralph-quiet pass output should be 1 line, got $line_count" >&2
  exit 1
fi

echo "Testing ralph-quiet (fail)..."
set +e
quiet_fail=$("$RALPH_QUIET" false 2>&1)
quiet_status=$?
set -e
if [ "$quiet_status" -eq 0 ]; then
  echo "FAIL: ralph-quiet should exit non-zero on failure" >&2
  exit 1
fi
echo "$quiet_fail" | grep -q "✗ false" || { echo "FAIL: ralph-quiet fail output missing cross mark" >&2; exit 1; }

echo "Testing guardrails.md append after failed AFK iteration..."
guardrails_file="$STATE_DIR/smoke-test/guardrails.md"
if ! grep -q "## Iteration" "$guardrails_file" 2>/dev/null; then
  echo "FAIL: guardrails.md has no iteration entries after AFK run" >&2
  exit 1
fi

echo "Testing --max-duration flag accepted..."
help_output=$("$RALPH_RUN" --help)
echo "$help_output" | grep -q "max-duration" || { echo "FAIL: --help missing --max-duration" >&2; exit 1; }

echo "Testing --max-duration 0 (no limit)..."
echo "y" | "$RALPH_RUN" --clean --repo "$REPO_DIR" >/dev/null 2>&1 || true
"$RALPH_RUN" --setup-only --repo "$REPO_DIR" >/dev/null
export RALPH_AGENT_CMD_AFK="echo duration-test"
"$RALPH_RUN" build --iterations 1 --max-duration 0 --repo "$REPO_DIR" >/dev/null 2>&1 || true

echo "Testing stuck task detection and skip..."
echo "y" | "$RALPH_RUN" --clean --repo "$REPO_DIR" >/dev/null 2>&1 || true
"$RALPH_RUN" --setup-only --repo "$REPO_DIR" >/dev/null
# Write a real PRD with a single failing story
cat <<'PRDJSON' > "$STATE_DIR/smoke-test/prd.json"
{
  "schemaVersion": "2.0",
  "branchName": "ralph/smoke",
  "task": {
    "title": "Stuck task handling",
    "source": {
      "type": "test",
      "issueRef": null
    }
  },
  "repoContext": {
    "summary": "Smoke test repo for stuck-task behavior",
    "keyFiles": [
      {
        "path": "README.md",
        "whyItMatters": "Only tracked file in the smoke repo"
      }
    ],
    "constraints": [
      "Keep the repo tiny",
      "Exercise loop behavior rather than real implementation"
    ]
  },
  "userStories": [
    {"id": "STUCK-1", "title": "Stuck task", "acceptanceCriteria": ["x"], "priority": 1, "passes": false, "storyIntent": "Exercise skip logic.", "implementationHints": [], "testStrategy": ["Verify passes becomes skip."], "risks": [], "notes": ""},
    {"id": "OK-2", "title": "OK task", "acceptanceCriteria": ["y"], "priority": 2, "passes": false, "storyIntent": "Provide a lower-priority follow-up item.", "implementationHints": [], "testStrategy": ["Verify it remains after the first task is skipped."], "risks": [], "notes": ""}
  ]
}
PRDJSON
export RALPH_AGENT_CMD_AFK="echo not-complete"
export RALPH_STUCK_THRESHOLD=3
export RALPH_CIRCUIT_BREAKER=999
"$RALPH_RUN" build --iterations 4 --repo "$REPO_DIR" >/dev/null 2>&1 || true
unset RALPH_CIRCUIT_BREAKER
# After 3 stuck iterations on STUCK-1, it should be skipped
if command -v jq >/dev/null 2>&1; then
  stuck_passes=$(jq -r '(.userStories // [])[] | select(.id == "STUCK-1") | .passes' "$STATE_DIR/smoke-test/prd.json")
  if [ "$stuck_passes" != "skip" ]; then
    echo "FAIL: STUCK-1 should have passes=skip, got: $stuck_passes" >&2
    exit 1
  fi
fi
guardrails_file="$STATE_DIR/smoke-test/guardrails.md"
if ! grep -q "STUCK-1 skipped" "$guardrails_file" 2>/dev/null; then
  echo "FAIL: guardrails.md missing skip entry for STUCK-1" >&2
  exit 1
fi

echo "Testing circuit breaker..."
echo "y" | "$RALPH_RUN" --clean --repo "$REPO_DIR" >/dev/null 2>&1 || true
"$RALPH_RUN" --setup-only --repo "$REPO_DIR" >/dev/null
export RALPH_AGENT_CMD_AFK="echo identical-output-every-time"
export RALPH_CIRCUIT_BREAKER=3
set +e
cb_output=$("$RALPH_RUN" build --iterations 5 --repo "$REPO_DIR" 2>&1)
cb_status=$?
set -e
if [ "$cb_status" -eq 0 ]; then
  echo "FAIL: circuit breaker should exit non-zero" >&2
  exit 1
fi
echo "$cb_output" | grep -q "Circuit breaker" || { echo "FAIL: circuit breaker message not found" >&2; exit 1; }

echo "Testing completion verification (false COMPLETE)..."
echo "y" | "$RALPH_RUN" --clean --repo "$REPO_DIR" >/dev/null 2>&1 || true
"$RALPH_RUN" --setup-only --repo "$REPO_DIR" >/dev/null
# PRD has a failing story — agent claims COMPLETE but it's premature
cat <<'PRDJSON' > "$STATE_DIR/smoke-test/prd.json"
{
  "schemaVersion": "2.0",
  "branchName": "ralph/smoke",
  "task": {
    "title": "Premature completion rejection",
    "source": {
      "type": "test",
      "issueRef": null
    }
  },
  "repoContext": {
    "summary": "Smoke test repo for false COMPLETE behavior",
    "keyFiles": [
      {
        "path": "README.md",
        "whyItMatters": "Only tracked file in the smoke repo"
      }
    ],
    "constraints": [
      "Keep the repo tiny"
    ]
  },
  "userStories": [
    {"id": "US-001", "title": "Not done yet", "acceptanceCriteria": ["x"], "priority": 1, "passes": false, "storyIntent": "Force verification to reject premature COMPLETE.", "implementationHints": [], "testStrategy": ["Verify loop does not exit 0."], "risks": [], "notes": ""}
  ]
}
PRDJSON
export RALPH_AGENT_CMD_AFK='echo "<promise>COMPLETE</promise>"'
export RALPH_CIRCUIT_BREAKER=999
set +e
cv_output=$("$RALPH_RUN" build --iterations 2 --repo "$REPO_DIR" 2>&1)
cv_status=$?
set -e
# Should NOT exit 0 (premature COMPLETE rejected, loop continues to max iterations)
if [ "$cv_status" -eq 0 ]; then
  echo "FAIL: premature COMPLETE should not exit 0" >&2
  exit 1
fi
guardrails_file="$STATE_DIR/smoke-test/guardrails.md"
if ! grep -q "Premature COMPLETE" "$guardrails_file" 2>/dev/null; then
  echo "FAIL: guardrails.md missing premature COMPLETE entry" >&2
  exit 1
fi

echo "Testing completion verification (real COMPLETE)..."
echo "y" | "$RALPH_RUN" --clean --repo "$REPO_DIR" >/dev/null 2>&1 || true
"$RALPH_RUN" --setup-only --repo "$REPO_DIR" >/dev/null
# All stories pass — COMPLETE should be accepted
cat <<'PRDJSON' > "$STATE_DIR/smoke-test/prd.json"
{
  "schemaVersion": "2.0",
  "branchName": "ralph/smoke",
  "task": {
    "title": "Real completion acceptance",
    "source": {
      "type": "test",
      "issueRef": null
    }
  },
  "repoContext": {
    "summary": "Smoke test repo for accepted COMPLETE behavior",
    "keyFiles": [
      {
        "path": "README.md",
        "whyItMatters": "Only tracked file in the smoke repo"
      }
    ],
    "constraints": [
      "Keep the repo tiny"
    ]
  },
  "userStories": [
    {"id": "US-001", "title": "Done", "acceptanceCriteria": ["x"], "priority": 1, "passes": true, "storyIntent": "Allow verification to accept COMPLETE.", "implementationHints": [], "testStrategy": ["Verify loop exits cleanly."], "risks": [], "notes": ""}
  ]
}
PRDJSON
export RALPH_AGENT_CMD_AFK='echo "<promise>COMPLETE</promise>"'
set +e
cv_output2=$("$RALPH_RUN" build --iterations 2 --repo "$REPO_DIR" 2>&1)
cv_status2=$?
set -e
if [ "$cv_status2" -ne 0 ]; then
  echo "FAIL: real COMPLETE should exit 0, got status $cv_status2" >&2
  exit 1
fi
unset RALPH_CIRCUIT_BREAKER

echo "Testing --sandbox flag in --help..."
help_output=$("$RALPH_RUN" --help)
echo "$help_output" | grep -q "\-\-sandbox" || { echo "FAIL: --help missing --sandbox" >&2; exit 1; }
echo "$help_output" | grep -q "RALPH_SANDBOX" || { echo "FAIL: --help missing RALPH_SANDBOX env var" >&2; exit 1; }

echo "Testing --sandbox with missing image fails gracefully..."
echo "y" | "$RALPH_RUN" --clean --repo "$REPO_DIR" >/dev/null 2>&1 || true
set +e
sandbox_err=$("$RALPH_RUN" --setup-only --sandbox --sandbox-image ralph-sandbox-nonexistent --repo "$REPO_DIR" 2>&1)
sandbox_status=$?
set -e
if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
  if [ "$sandbox_status" -eq 0 ]; then
    echo "FAIL: --sandbox with missing image should fail" >&2
    exit 1
  fi
  echo "$sandbox_err" | grep -q "image not found\|not found" || { echo "FAIL: missing image error message unclear" >&2; exit 1; }
else
  # Docker not available — validation should fail with docker-related message
  if [ "$sandbox_status" -eq 0 ]; then
    echo "FAIL: --sandbox without docker should fail" >&2
    exit 1
  fi
fi

echo "Testing sandbox prompt rendering uses container paths..."
echo "y" | "$RALPH_RUN" --clean --repo "$REPO_DIR" >/dev/null 2>&1 || true
# Skip Docker validation for this test by not using --sandbox flag directly;
# instead set RALPH_SANDBOX=1 and mock docker commands
export RALPH_SANDBOX=1
# Create a wrapper that pretends docker is available
MOCK_BIN="$TMP_ROOT/mock-bin"
mkdir -p "$MOCK_BIN"
cat <<'MOCKDOCKER' > "$MOCK_BIN/docker"
#!/bin/bash
# Mock docker for setup-only tests
case "$1" in
  info) exit 0 ;;
  image) exit 0 ;;
  *) exit 0 ;;
esac
MOCKDOCKER
chmod +x "$MOCK_BIN/docker"
PATH="$MOCK_BIN:$PATH" "$RALPH_RUN" --setup-only --repo "$REPO_DIR" >/dev/null
for f in "$OVERLAY_DIR/smoke-test/"*.runtime.md; do
  if grep -q "$REPO_DIR" "$f" 2>/dev/null; then
    echo "FAIL: sandbox prompt contains host repo path in $f" >&2
    exit 1
  fi
  if grep -q "$STATE_DIR" "$f" 2>/dev/null; then
    echo "FAIL: sandbox prompt contains host state path in $f" >&2
    exit 1
  fi
done
# Verify container paths are present
build_prompt="$OVERLAY_DIR/smoke-test/PROMPT_build.runtime.md"
if [ -f "$build_prompt" ]; then
  grep -q "/workspace" "$build_prompt" || { echo "FAIL: sandbox build prompt missing /workspace" >&2; exit 1; }
  grep -q "/state" "$build_prompt" || { echo "FAIL: sandbox build prompt missing /state" >&2; exit 1; }
fi
unset RALPH_SANDBOX
rm -rf "$MOCK_BIN"

echo "Smoke test: OK"
