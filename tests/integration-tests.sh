#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/helpers.sh"

setup_test_tmpdir "ralph-integration"

test_setup_only_directory_structure() {
  local repo state_dir overlay_dir output
  repo="$(create_temp_repo repo-setup ralph/setup)"
  setup_ralph_env "integration-setup"
  export RALPH_AGENT_CMD_HTL="codex exec"
  export RALPH_AGENT_CMD_AFK="codex exec"
  export RALPH_AGENT_CMD_INTERACTIVE="codex"

  output="$("$RALPH_RUN" --setup-only --repo "$repo")"
  state_dir="$RALPH_STATE_DIR/$RALPH_STATE_KEY"
  overlay_dir="$RALPH_OVERLAY_DIR/$RALPH_STATE_KEY"

  assert_contains "$output" "Overlay: $overlay_dir"
  assert_contains "$output" "Project: $overlay_dir/project"
  assert_contains "$output" "State: $state_dir"
  assert_dir_exists "$state_dir"
  assert_dir_exists "$overlay_dir"
  assert_symlink_exists "$overlay_dir/project"
  assert_eq "$repo" "$(readlink "$overlay_dir/project")" "project symlink should point at repo"
  assert_file_exists "$state_dir/backpressure.json"
  assert_file_exists "$state_dir/planning.json"
}

test_instruction_files_by_agent() {
  local repo_claude repo_codex repo_pi

  repo_claude="$(create_temp_repo repo-claude ralph/claude)"
  setup_ralph_env "integration-claude"
  export RALPH_AGENT_CMD_HTL="claude -p"
  export RALPH_AGENT_CMD_AFK="claude -p --permission-mode auto"
  export RALPH_AGENT_CMD_INTERACTIVE="claude"
  "$RALPH_RUN" --setup-only --repo "$repo_claude" >/dev/null
  assert_file_exists "$repo_claude/CLAUDE.md"
  assert_not_exists "$repo_claude/AGENTS.md"

  repo_codex="$(create_temp_repo repo-codex ralph/codex)"
  setup_ralph_env "integration-codex"
  export RALPH_AGENT_CMD_HTL="codex exec"
  export RALPH_AGENT_CMD_AFK="codex exec --full-auto"
  export RALPH_AGENT_CMD_INTERACTIVE="codex"
  "$RALPH_RUN" --setup-only --repo "$repo_codex" >/dev/null
  assert_file_exists "$repo_codex/AGENTS.md"
  assert_not_exists "$repo_codex/CLAUDE.md"

  repo_pi="$(create_temp_repo repo-pi ralph/pi)"
  setup_ralph_env "integration-pi"
  export RALPH_AGENT_CMD_HTL="pi -p"
  export RALPH_AGENT_CMD_AFK="pi -p"
  export RALPH_AGENT_CMD_INTERACTIVE="pi"
  "$RALPH_RUN" --setup-only --repo "$repo_pi" >/dev/null
  assert_not_exists "$repo_pi/AGENTS.md"
  assert_not_exists "$repo_pi/CLAUDE.md"
}

test_status_outputs_prd_and_loop_state() {
  local repo output
  repo="$(create_temp_repo repo-status ralph/status)"
  setup_ralph_env "integration-status"
  export RALPH_AGENT_CMD_HTL="codex exec"
  export RALPH_AGENT_CMD_AFK="codex exec"
  export RALPH_AGENT_CMD_INTERACTIVE="codex"
  "$RALPH_RUN" --setup-only --repo "$repo" >/dev/null

  output="$("$RALPH_RUN" --status --repo "$repo")"
  assert_contains "$output" "State: $RALPH_STATE_DIR/$RALPH_STATE_KEY"
  assert_contains "$output" "Loop:"
  assert_contains "$output" "last_iteration=0"
  assert_contains "$output" "last_status=never"
  assert_contains "$output" "PRD:"
  assert_contains "$output" "US-001"
}

test_doctor_reports_agent_and_config() {
  local repo bin_dir output
  repo="$(create_temp_repo repo-doctor ralph/doctor)"
  setup_ralph_env "integration-doctor"
  bin_dir="$TEST_TMP_ROOT/doctor-bin"
  mkdir -p "$bin_dir"
  cat > "$bin_dir/codex" <<'EOF'
#!/bin/bash
exit 0
EOF
  chmod +x "$bin_dir/codex"
  export PATH="$bin_dir:$PATH"
  export RALPH_AGENT_CMD_HTL="codex exec"
  export RALPH_AGENT_CMD_AFK="codex exec"
  export RALPH_AGENT_CMD_INTERACTIVE="codex"
  "$RALPH_RUN" --setup-only --repo "$repo" >/dev/null

  output="$("$RALPH_RUN" --doctor --repo "$repo")"
  assert_contains "$output" "Doctor report"
  assert_contains "$output" "Available agents:"
  assert_contains "$output" "OK: HTL agent found: codex"
  assert_contains "$output" "WARN: Backpressure not configured"
  assert_contains "$output" "WARN: PRD still placeholder (run discovery)"
}

test_version_and_help() {
  local version_output help_output expected_version
  version_output="$("$RALPH_RUN" --version)"
  help_output="$("$RALPH_RUN" --help)"
  expected_version="$(cat "$REPO_ROOT/VERSION")"
  assert_contains "$version_output" "ralph-run $expected_version"
  assert_contains "$help_output" "Usage:"
  assert_contains "$help_output" "--setup-only"
  assert_contains "$help_output" "--doctor"
  assert_contains "$help_output" "--sync-verify"
}

test_clean_removes_state_overlay_and_generated_files() {
  local repo state_dir overlay_dir output
  repo="$(create_temp_repo repo-clean ralph/clean)"
  setup_ralph_env "integration-clean"
  export RALPH_AGENT_CMD_HTL="codex exec"
  export RALPH_AGENT_CMD_AFK="codex exec"
  export RALPH_AGENT_CMD_INTERACTIVE="codex"
  "$RALPH_RUN" --setup-only --repo "$repo" >/dev/null

  state_dir="$RALPH_STATE_DIR/$RALPH_STATE_KEY"
  overlay_dir="$RALPH_OVERLAY_DIR/$RALPH_STATE_KEY"
  assert_file_exists "$repo/AGENTS.md"

  output="$(printf 'y\n' | "$RALPH_RUN" --clean --repo "$repo")"
  assert_contains "$output" "Clean complete."
  assert_not_exists "$state_dir"
  assert_not_exists "$overlay_dir"
  assert_not_exists "$repo/AGENTS.md"
}

test_state_files_initialized_and_template_rendering() {
  local repo state_dir overlay_dir
  repo="$(create_temp_repo repo-state ralph/state)"
  setup_ralph_env "integration-state"
  export RALPH_AGENT_CMD_HTL="codex exec"
  export RALPH_AGENT_CMD_AFK="codex exec"
  export RALPH_AGENT_CMD_INTERACTIVE="codex"
  "$RALPH_RUN" --setup-only --repo "$repo" >/dev/null

  state_dir="$RALPH_STATE_DIR/$RALPH_STATE_KEY"
  overlay_dir="$RALPH_OVERLAY_DIR/$RALPH_STATE_KEY"

  assert_file_exists "$state_dir/prd.json"
  assert_file_exists "$state_dir/progress.txt"
  assert_file_exists "$state_dir/guardrails.md"
  assert_file_exists "$state_dir/AGENTS.md"
  assert_file_exists "$state_dir/IMPLEMENTATION_PLAN.md"
  assert_file_exists "$overlay_dir/PROMPT_build.runtime.md"
  assert_file_exists "$overlay_dir/ralph-tui-build.runtime.md"
  assert_file_not_contains "$overlay_dir/PROMPT_build.runtime.md" "__PROJECT_DIR__"
  assert_file_not_contains "$overlay_dir/PROMPT_build.runtime.md" "__STATE_DIR__"
  assert_file_contains "$overlay_dir/PROMPT_build.runtime.md" "Project path: $overlay_dir/project"
  assert_file_contains "$overlay_dir/PROMPT_build.runtime.md" "State path: $state_dir"
  assert_file_contains "$state_dir/prd.json" "Replace this placeholder story"
  assert_file_contains "$state_dir/guardrails.md" "# Failure Memory"
}

test_ensure_git_exclude_adds_entries_once() {
  local repo exclude_file count
  repo="$(create_temp_repo repo-exclude ralph/exclude)"
  setup_ralph_env "integration-exclude"
  export RALPH_AGENT_CMD_HTL="codex exec"
  export RALPH_AGENT_CMD_AFK="codex exec"
  export RALPH_AGENT_CMD_INTERACTIVE="codex"
  "$RALPH_RUN" --setup-only --repo "$repo" >/dev/null
  "$RALPH_RUN" --setup-only --repo "$repo" >/dev/null

  exclude_file="$repo/.git/info/exclude"
  assert_file_exists "$exclude_file"
  assert_file_contains "$exclude_file" "AGENTS.md"
  count="$(line_count_for "$exclude_file" "AGENTS.md")"
  assert_eq "1" "$count" ".git/info/exclude should only contain one AGENTS.md entry"
}

test_sync_verify_flag_accepted_in_setup_only() {
  local repo output
  repo="$(create_temp_repo repo-sync-verify ralph/sync-verify)"
  setup_ralph_env "integration-sync-verify"
  export RALPH_AGENT_CMD_HTL="codex exec"
  export RALPH_AGENT_CMD_AFK="codex exec"
  export RALPH_AGENT_CMD_INTERACTIVE="codex"

  output="$("$RALPH_RUN" --setup-only --sync-verify --repo "$repo")"
  assert_contains "$output" "State: $RALPH_STATE_DIR/$RALPH_STATE_KEY"
}

test_codex_worktree_adds_git_metadata_dirs() {
  local base_repo worktree output gitdir common_dir
  base_repo="$TEST_TMP_ROOT/repo-worktree-base"
  worktree="$TEST_TMP_ROOT/repo-worktree"
  mkdir -p "$base_repo"
  git -C "$base_repo" init -q
  git -C "$base_repo" config user.name "Ralph Tests"
  git -C "$base_repo" config user.email "ralph-tests@example.com"
  git -C "$base_repo" checkout -b "ralph/base" -q
  printf "# worktree\n" > "$base_repo/README.md"
  git -C "$base_repo" add README.md
  git -C "$base_repo" commit -m "chore: init worktree repo" -q
  git -C "$base_repo" worktree add -b "ralph/worktree" "$worktree" HEAD -q

  setup_ralph_env "integration-worktree"
  export RALPH_AGENT_CMD_HTL="codex exec"
  export RALPH_AGENT_CMD_AFK="codex exec --full-auto"
  export RALPH_AGENT_CMD_INTERACTIVE="codex"

  gitdir="$(git -C "$worktree" rev-parse --git-dir)"
  common_dir="$(git -C "$worktree" rev-parse --git-common-dir)"

  output="$("$RALPH_RUN" --doctor --repo "$worktree")"
  assert_contains "$output" "HTL command: codex exec --add-dir $RALPH_STATE_DIR/$RALPH_STATE_KEY --add-dir $gitdir --add-dir $common_dir --skip-git-repo-check"
  assert_contains "$output" "AFK command: codex exec --full-auto --add-dir $RALPH_STATE_DIR/$RALPH_STATE_KEY --add-dir $gitdir --add-dir $common_dir --skip-git-repo-check"
}

test_e2b_reaper_kills_stale_running_sandbox() {
  local state_root helper_dir output
  state_root="$TEST_TMP_ROOT/e2b-reaper-state"
  helper_dir="$TEST_TMP_ROOT/e2b-reaper-bin"
  mkdir -p "$state_root/repo-a" "$helper_dir"
  printf "sbx-stale\n" > "$state_root/repo-a/.e2b-sandbox-id"

  cat > "$helper_dir/ralph-e2b" <<'EOF'
#!/bin/bash
set -euo pipefail
case "$1" in
  list)
    cat <<'JSON'
[
  {"sandboxId":"sbx-stale","startedAt":"2020-01-01T00:00:00.000Z","state":"running","metadata":{}},
  {"sandboxId":"sbx-fresh","startedAt":"2999-01-01T00:00:00.000Z","state":"running","metadata":{}}
]
JSON
    ;;
  kill)
    printf "%s\n" "$2" >> "${REAPER_KILL_LOG:?}"
    ;;
  *)
    exit 1
    ;;
esac
EOF
  chmod +x "$helper_dir/ralph-e2b"

  output="$({
    PATH="$helper_dir:$PATH" \
    E2B_API_KEY="test-key" \
    RALPH_E2B_BIN="$helper_dir/ralph-e2b" \
    RALPH_STATE_DIR="$state_root" \
    REAPER_KILL_LOG="$TEST_TMP_ROOT/reaper-kills.log" \
    "$REPO_ROOT/scripts/e2b-reaper.sh" --state-root "$state_root" --threshold-minutes 15
  } 2>&1)"

  assert_contains "$output" "Reaping stale E2B sandbox: sbx-stale"
  assert_file_exists "$TEST_TMP_ROOT/reaper-kills.log"
  assert_file_contains "$TEST_TMP_ROOT/reaper-kills.log" "sbx-stale"
  assert_file_not_contains "$TEST_TMP_ROOT/reaper-kills.log" "sbx-fresh"
}


test_load_prd_copies_valid_file() {
  local repo state_dir prd_file output
  repo="$(create_temp_repo repo-load-prd ralph/load-prd)"
  setup_ralph_env "integration-load-prd"
  export RALPH_AGENT_CMD_HTL="codex exec"
  export RALPH_AGENT_CMD_AFK="codex exec"
  export RALPH_AGENT_CMD_INTERACTIVE="codex"

  prd_file="$TEST_TMP_ROOT/custom-prd.json"
  cat > "$prd_file" <<'EOF'
{
  "schemaVersion": "2.0",
  "branchName": "ralph/load-prd",
  "task": {
    "title": "Loaded stories",
    "source": {
      "type": "test",
      "issueRef": null
    }
  },
  "repoContext": {
    "summary": "Integration test PRD",
    "keyFiles": [
      {
        "path": "README.md",
        "whyItMatters": "Fixture repo file"
      }
    ],
    "constraints": [
      "Keep the fixture simple"
    ]
  },
  "userStories": [
    {
      "id": "US-101",
      "title": "Loaded story",
      "acceptanceCriteria": [
        {
          "id": "AC-101",
          "text": "Have at least one story",
          "priority": "required",
          "verification": {
            "method": "automated-test",
            "hint": "Validator accepts structured criteria"
          }
        }
      ],
      "priority": 1,
      "passes": false,
      "storyIntent": "Verify valid PRD load",
      "implementationHints": ["Keep validation strict"],
      "testStrategy": ["Run integration load-prd test"],
      "risks": ["Schema drift"],
      "notes": ""
    },
    {
      "id": "US-102",
      "title": "Second story",
      "acceptanceCriteria": ["Stay valid"],
      "priority": 2,
      "passes": false,
      "storyIntent": "Verify multiple stories supported",
      "implementationHints": [],
      "testStrategy": [],
      "risks": [],
      "notes": ""
    }
  ]
}
EOF

  output="$("$RALPH_RUN" --load-prd "$prd_file" --repo "$repo")"
  state_dir="$RALPH_STATE_DIR/$RALPH_STATE_KEY"

  assert_contains "$output" "Loaded PRD: 2 stories from $prd_file"
  assert_file_contains "$state_dir/prd.json" '"US-101"'
  assert_file_not_contains "$state_dir/prd.json" 'Replace this placeholder story'
}

test_load_prd_rejects_invalid_json() {
  local repo prd_file output status
  repo="$(create_temp_repo repo-load-prd-invalid ralph/load-prd-invalid)"
  setup_ralph_env "integration-load-prd-invalid"
  export RALPH_AGENT_CMD_HTL="codex exec"
  export RALPH_AGENT_CMD_AFK="codex exec"
  export RALPH_AGENT_CMD_INTERACTIVE="codex"

  prd_file="$TEST_TMP_ROOT/invalid-prd.json"
  printf '{invalid json
' > "$prd_file"

  set +e
  output="$("$RALPH_RUN" --load-prd "$prd_file" --repo "$repo" 2>&1)"
  status=$?
  set -e

  [ "$status" -ne 0 ] || fail "expected invalid JSON PRD load to fail"
  assert_contains "$output" "Invalid PRD JSON:"
}

test_load_prd_rejects_missing_user_stories() {
  local repo prd_file output status
  repo="$(create_temp_repo repo-load-prd-missing ralph/load-prd-missing)"
  setup_ralph_env "integration-load-prd-missing"
  export RALPH_AGENT_CMD_HTL="codex exec"
  export RALPH_AGENT_CMD_AFK="codex exec"
  export RALPH_AGENT_CMD_INTERACTIVE="codex"

  prd_file="$TEST_TMP_ROOT/missing-userstories-prd.json"
  cat > "$prd_file" <<'EOF'
{
  "schemaVersion": "2.0",
  "branchName": "ralph/load-prd-missing",
  "task": {
    "title": "Missing stories",
    "source": {
      "type": "test",
      "issueRef": null
    }
  },
  "repoContext": {
    "summary": "Missing stories fixture",
    "keyFiles": [],
    "constraints": []
  },
  "userStories": []
}
EOF

  set +e
  output="$("$RALPH_RUN" --load-prd "$prd_file" --repo "$repo" 2>&1)"
  status=$?
  set -e

  [ "$status" -ne 0 ] || fail "expected missing userStories PRD load to fail"
  assert_contains "$output" "Invalid PRD: userStories must be a non-empty array"
}

test_load_prd_with_setup_only() {
  local repo state_dir prd_file output
  repo="$(create_temp_repo repo-load-prd-setup ralph/load-prd-setup)"
  setup_ralph_env "integration-load-prd-setup"
  export RALPH_AGENT_CMD_HTL="codex exec"
  export RALPH_AGENT_CMD_AFK="codex exec"
  export RALPH_AGENT_CMD_INTERACTIVE="codex"

  prd_file="$TEST_TMP_ROOT/setup-prd.json"
  cat > "$prd_file" <<'EOF'
{
  "schemaVersion": "2.0",
  "branchName": "ralph/load-prd-setup",
  "task": {
    "title": "Setup-only PRD load",
    "source": {
      "type": "test",
      "issueRef": null
    }
  },
  "repoContext": {
    "summary": "Setup-only fixture",
    "keyFiles": [],
    "constraints": []
  },
  "userStories": [
    {
      "id": "US-201",
      "title": "Setup-loaded story",
      "acceptanceCriteria": ["Load during setup"],
      "priority": 1,
      "passes": false,
      "storyIntent": "Exercise setup-only load",
      "implementationHints": [],
      "testStrategy": [],
      "risks": [],
      "notes": ""
    }
  ]
}
EOF

  output="$("$RALPH_RUN" --setup-only --load-prd "$prd_file" --repo "$repo")"
  state_dir="$RALPH_STATE_DIR/$RALPH_STATE_KEY"

  assert_contains "$output" "Loaded PRD: 1 stories from $prd_file"
  assert_contains "$output" "State: $state_dir"
  assert_file_contains "$state_dir/prd.json" '"US-201"'
}

test_auto_backpressure_applies_defaults_non_interactively() {
  local repo state_dir output
  repo="$(create_temp_repo repo-auto-backpressure ralph/auto-backpressure)"
  cat > "$repo/package.json" <<'EOF'
{
  "name": "repo-auto-backpressure",
  "scripts": {
    "typecheck": "tsc --noEmit",
    "test": "vitest run",
    "build": "vite build"
  }
}
EOF
  git -C "$repo" add package.json
  git -C "$repo" commit -m "chore: add package manifest" -q

  setup_ralph_env "integration-auto-backpressure"
  export RALPH_AGENT_CMD_HTL="codex exec"
  export RALPH_AGENT_CMD_AFK="codex exec"
  export RALPH_AGENT_CMD_INTERACTIVE="codex"

  output="$("$RALPH_RUN" --setup-only --auto-backpressure --repo "$repo")"
  state_dir="$RALPH_STATE_DIR/$RALPH_STATE_KEY"

  assert_contains "$output" "Backpressure: typecheck=npm run typecheck, tests=npm test, lint=unset, build=npm run build"
  assert_file_contains "$state_dir/AGENTS.md" 'Lint: <set>'
  assert_file_contains "$state_dir/AGENTS.md" 'Typecheck: npm run typecheck'
  assert_file_contains "$state_dir/AGENTS.md" 'Tests: npm test'
  assert_file_contains "$state_dir/AGENTS.md" 'Lint: <set>'
  assert_file_contains "$state_dir/AGENTS.md" 'Build: npm run build'
  assert_file_contains "$state_dir/backpressure.json" '"typecheck": {'
  assert_file_contains "$state_dir/backpressure.json" '"command": "npm run typecheck"'
  assert_file_contains "$state_dir/backpressure.json" '"lint": {'
  assert_file_contains "$state_dir/backpressure.json" '"mode": "unset"'
}

test_auto_backpressure_uses_detected_package_manager_for_build() {
  local repo output
  repo="$(create_temp_repo repo-auto-backpressure-pnpm ralph/auto-backpressure-pnpm)"
  cat > "$repo/package.json" <<'EOF'
{
  "name": "repo-auto-backpressure-pnpm",
  "scripts": {
    "build": "vite build"
  }
}
EOF
  : > "$repo/pnpm-lock.yaml"
  git -C "$repo" add package.json pnpm-lock.yaml
  git -C "$repo" commit -m "chore: add pnpm manifest" -q

  setup_ralph_env "integration-auto-backpressure-pnpm"
  export RALPH_AGENT_CMD_HTL="codex exec"
  export RALPH_AGENT_CMD_AFK="codex exec"
  export RALPH_AGENT_CMD_INTERACTIVE="codex"

  output="$("$RALPH_RUN" --setup-only --auto-backpressure --repo "$repo")"

  assert_contains "$output" "build=pnpm run build"
  assert_file_contains "$RALPH_STATE_DIR/$RALPH_STATE_KEY/AGENTS.md" 'Build: pnpm run build'
}

test_next_recommends_discovery_for_placeholder_prd() {
  local repo output
  repo="$(create_temp_repo repo-next-placeholder ralph/next-placeholder)"
  setup_ralph_env "integration-next-placeholder"
  export RALPH_AGENT_CMD_HTL="codex exec"
  export RALPH_AGENT_CMD_AFK="codex exec"
  export RALPH_AGENT_CMD_INTERACTIVE="codex"
  "$RALPH_RUN" --setup-only --repo "$repo" >/dev/null

  output="$(printf '3\n4\n' | "$RALPH_RUN" --next --repo "$repo")"
  assert_contains "$output" "State: needs_backpressure"
  assert_contains "$output" "Recommendation: configure backpressure commands."
}

test_next_shows_complete_instead_of_build() {
  local repo state_dir output
  repo="$(create_temp_repo repo-next-complete ralph/next-complete)"
  setup_ralph_env "integration-next-complete"
  export RALPH_AGENT_CMD_HTL="codex exec"
  export RALPH_AGENT_CMD_AFK="codex exec"
  export RALPH_AGENT_CMD_INTERACTIVE="codex"
  "$RALPH_RUN" --setup-only --auto-backpressure --repo "$repo" >/dev/null
  state_dir="$RALPH_STATE_DIR/$RALPH_STATE_KEY"
  cat > "$state_dir/prd.json" <<'EOF'
{
  "schemaVersion": "2.0",
  "branchName": "ralph/next-complete",
  "task": {
    "title": "Complete PRD",
    "source": { "type": "test", "issueRef": null }
  },
  "repoContext": {
    "summary": "Completion test repo",
    "keyFiles": [{ "path": "README.md", "whyItMatters": "Seed file" }],
    "constraints": ["Keep deterministic"]
  },
  "userStories": [
    {
      "id": "US-001",
      "title": "Already done",
      "acceptanceCriteria": ["Nothing left"],
      "priority": 1,
      "passes": true,
      "storyIntent": "Exercise completion detection",
      "implementationHints": [],
      "testStrategy": [],
      "risks": [],
      "notes": ""
    }
  ]
}
EOF

  output="$(printf '2\n' | "$RALPH_RUN" --next --repo "$repo")"
  assert_contains "$output" "State: complete"
  assert_contains "$output" "Recommendation: work is complete."
  assert_not_contains "$output" "Recommendation: run build."
}

test_next_reevaluates_after_init() {
  local repo output
  repo="$(create_temp_repo repo-next-reeval ralph/next-reeval)"
  cat > "$repo/package.json" <<'EOF'
{
  "name": "repo-next-reeval",
  "scripts": {
    "typecheck": "tsc --noEmit",
    "test": "vitest run",
    "lint": "eslint .",
    "build": "vite build"
  }
}
EOF
  git -C "$repo" add package.json
  git -C "$repo" commit -m "chore: add package manifest" -q

  setup_ralph_env "integration-next-reeval"
  export HOME="$TEST_TMP_ROOT/home-next-reeval"
  mkdir -p "$HOME/.ralph"
  cat > "$HOME/.ralph/notify-config" <<'EOF'
NTFY_TOPIC=""
NTFY_URL="https://ntfy.sh"
EOF
  export RALPH_AGENT_CMD_HTL="codex exec"
  export RALPH_AGENT_CMD_AFK="codex exec"
  export RALPH_AGENT_CMD_INTERACTIVE="codex"
  "$RALPH_RUN" --setup-only --repo "$repo" >/dev/null

  output="$(printf '1\n\n\n\n\n4\n4\n' | "$RALPH_RUN" --next --repo "$repo")"
  assert_contains "$output" "State: needs_backpressure"
  assert_contains "$output" "Backpressure configured."
  assert_contains "$output" "State: needs_prd"
  assert_contains "$output" "Recommendation: run discovery."
}

test_next_blocks_invalid_prd() {
  local repo state_dir output
  repo="$(create_temp_repo repo-next-blocked ralph/next-blocked)"
  setup_ralph_env "integration-next-blocked"
  export RALPH_AGENT_CMD_HTL="codex exec"
  export RALPH_AGENT_CMD_AFK="codex exec"
  export RALPH_AGENT_CMD_INTERACTIVE="codex"
  "$RALPH_RUN" --setup-only --auto-backpressure --repo "$repo" >/dev/null
  state_dir="$RALPH_STATE_DIR/$RALPH_STATE_KEY"
  printf '{ "schemaVersion": "2.0", "userStories": "bad" }\n' > "$state_dir/prd.json"

  output="$("$RALPH_RUN" --next --repo "$repo")"
  assert_contains "$output" "State: blocked"
  assert_contains "$output" "Recommendation: fix the PRD or repo state before continuing."
}

test_next_uses_structured_planning_state() {
  local repo state_dir output mock_agent
  repo="$(create_temp_repo repo-next-plan ralph/next-plan)"
  cat > "$repo/package.json" <<'EOF'
{
  "name": "repo-next-plan",
  "scripts": {
    "typecheck": "tsc --noEmit",
    "test": "vitest run",
    "lint": "eslint .",
    "build": "vite build"
  }
}
EOF
  mkdir -p "$repo/specs"
  printf "spec\n" > "$repo/specs/feature.md"
  git -C "$repo" add package.json specs/feature.md
  git -C "$repo" commit -m "chore: add specs and scripts" -q

  setup_ralph_env "integration-next-plan"
  export HOME="$TEST_TMP_ROOT/home-next-plan"
  mkdir -p "$HOME/.ralph"
  cat > "$HOME/.ralph/notify-config" <<'EOF'
NTFY_TOPIC=""
NTFY_URL="https://ntfy.sh"
EOF

  mock_agent="$TEST_TMP_ROOT/mock-plan-agent.sh"
  cat > "$mock_agent" <<'EOF'
#!/bin/bash
set -euo pipefail
prompt="$(cat)"
printf "%s\n" "$prompt" > "$PWD/plan-agent-prompt.txt"
cat > "$PWD/IMPLEMENTATION_PLAN.md" <<'PLAN'
# Implementation Plan

- [ ] First real step
- [ ] Second real step
PLAN
EOF
  chmod +x "$mock_agent"
  export RALPH_AGENT_CMD_HTL="$mock_agent"
  export RALPH_AGENT_CMD_AFK="$mock_agent"
  export RALPH_AGENT_CMD_INTERACTIVE="codex"

  "$RALPH_RUN" --setup-only --auto-backpressure --repo "$repo" >/dev/null
  state_dir="$RALPH_STATE_DIR/$RALPH_STATE_KEY"
  cat > "$state_dir/prd.json" <<'EOF'
{
  "schemaVersion": "2.0",
  "branchName": "ralph/next-plan",
  "task": {
    "title": "Needs planning",
    "source": { "type": "test", "issueRef": null }
  },
  "repoContext": {
    "summary": "Plan-state test repo",
    "keyFiles": [{ "path": "README.md", "whyItMatters": "Seed file" }],
    "constraints": ["Keep deterministic"]
  },
  "userStories": [
    {
      "id": "US-001",
      "title": "Plan this",
      "acceptanceCriteria": ["Need a plan first"],
      "priority": 1,
      "passes": false,
      "storyIntent": "Exercise planning state",
      "implementationHints": [],
      "testStrategy": [],
      "risks": [],
      "notes": ""
    }
  ]
}
EOF

  output="$(printf '4\n' | "$RALPH_RUN" --next --repo "$repo")"
  assert_contains "$output" "State: needs_plan"
  assert_contains "$output" "Recommendation: run plan."

  "$RALPH_RUN" plan --repo "$repo" >/dev/null
  assert_file_contains "$state_dir/planning.json" '"status": "planned"'

  output="$(printf '4\n' | "$RALPH_RUN" --next --repo "$repo")"
  assert_contains "$output" "State: ready_to_build"
}

test_clean_force_skips_prompt() {
  local repo state_dir overlay_dir output
  repo="$(create_temp_repo repo-clean-force ralph/clean-force)"
  setup_ralph_env "integration-clean-force"
  export RALPH_AGENT_CMD_HTL="codex exec"
  export RALPH_AGENT_CMD_AFK="codex exec"
  export RALPH_AGENT_CMD_INTERACTIVE="codex"
  "$RALPH_RUN" --setup-only --repo "$repo" >/dev/null

  state_dir="$RALPH_STATE_DIR/$RALPH_STATE_KEY"
  overlay_dir="$RALPH_OVERLAY_DIR/$RALPH_STATE_KEY"

  output="$("$RALPH_RUN" --clean --force --repo "$repo")"
  assert_not_contains "$output" "Proceed? [y/N]:"
  assert_contains "$output" "Removed $state_dir"
  assert_contains "$output" "Removed $overlay_dir"
  assert_contains "$output" "Clean complete."
  assert_not_exists "$state_dir"
  assert_not_exists "$overlay_dir"
  assert_not_exists "$repo/AGENTS.md"
}

run_test "setup-only directory structure" test_setup_only_directory_structure
run_test "instruction files by agent" test_instruction_files_by_agent
run_test "status output" test_status_outputs_prd_and_loop_state
run_test "doctor output" test_doctor_reports_agent_and_config
run_test "version and help" test_version_and_help
run_test "clean removes generated state" test_clean_removes_state_overlay_and_generated_files
run_test "state files and template rendering" test_state_files_initialized_and_template_rendering
run_test "ensure_git_exclude" test_ensure_git_exclude_adds_entries_once
run_test "load-prd valid" test_load_prd_copies_valid_file
run_test "load-prd invalid json" test_load_prd_rejects_invalid_json
run_test "load-prd missing userStories" test_load_prd_rejects_missing_user_stories
run_test "load-prd with setup-only" test_load_prd_with_setup_only
run_test "auto-backpressure" test_auto_backpressure_applies_defaults_non_interactively
run_test "auto-backpressure package manager build" test_auto_backpressure_uses_detected_package_manager_for_build
run_test "next placeholder flow" test_next_recommends_discovery_for_placeholder_prd
run_test "next completion flow" test_next_shows_complete_instead_of_build
run_test "next reevaluates after init" test_next_reevaluates_after_init
run_test "next blocked invalid prd" test_next_blocks_invalid_prd
run_test "next structured planning state" test_next_uses_structured_planning_state
run_test "clean force" test_clean_force_skips_prompt
run_test "sync-verify flag" test_sync_verify_flag_accepted_in_setup_only
run_test "codex worktree git access" test_codex_worktree_adds_git_metadata_dirs
run_test "e2b reaper" test_e2b_reaper_kills_stale_running_sandbox

finish_tests
