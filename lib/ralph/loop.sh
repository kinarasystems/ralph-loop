run_init() {
  configure_backpressure || return 1
  if [ -f "$HOME/.ralph/notify-config" ]; then
    return 0
  fi
  printf "Set up notifications now? [y/N]: "
  local choice=""
  read -r choice
  case "$choice" in
    y|Y|yes|YES)
      setup_notifications
      ;;
    *)
      ;;
  esac
}

run_doctor() {
  local htl_bin="${HTL_CMD_STR%% *}"
  local afk_bin="${AFK_CMD_STR%% *}"
  local interactive_bin="${INTERACTIVE_CMD_STR%% *}"
  local has_issues=0

  echo "Doctor report"
  echo "Repo: $REPO_PATH"
  echo "State: $STATE_DIR"
  echo "Available agents: $(list_available_agents)"
  echo "HTL command: $HTL_CMD_STR"
  echo "AFK command: $AFK_CMD_STR"
  echo "Interactive command: $INTERACTIVE_CMD_STR"
  echo ""

  if [[ "$AFK_CMD_STR" == *"--permission-mode auto"* ]]; then
    echo "INFO: Claude auto mode requires a Team plan and Sonnet 4.6/Opus 4.6;"
    echo "      if unavailable, set RALPH_AGENT_CMD_AFK='claude -p --dangerously-skip-permissions'."
    echo ""
  fi

  if ! command -v "$htl_bin" >/dev/null 2>&1; then
    echo "WARN: HTL agent not found: $htl_bin"
    has_issues=1
  else
    echo "OK: HTL agent found: $htl_bin"
  fi
  if ! command -v "$afk_bin" >/dev/null 2>&1; then
    echo "WARN: AFK agent not found: $afk_bin"
    has_issues=1
  else
    echo "OK: AFK agent found: $afk_bin"
  fi
  if ! command -v "$interactive_bin" >/dev/null 2>&1; then
    echo "WARN: Interactive agent not found: $interactive_bin"
    has_issues=1
  else
    echo "OK: Interactive agent found: $interactive_bin"
  fi

  ensure_backpressure_state "$STATE_DIR/AGENTS.md"
  ensure_planning_state "$STATE_DIR/IMPLEMENTATION_PLAN.md"
  local backpressure_file backpressure_status
  backpressure_file="$(backpressure_state_file)"
  backpressure_status="$(backpressure_overall_status "$backpressure_file")"
  case "$backpressure_status" in
    configured)
      echo "OK: Backpressure configured"
      ;;
    disabled)
      echo "INFO: Backpressure explicitly marked not applicable"
      ;;
    partial)
      echo "WARN: Backpressure partially configured"
      echo "      $(backpressure_summary "$backpressure_file")"
      has_issues=1
      ;;
    *)
      echo "WARN: Backpressure not configured"
      echo "      $(backpressure_summary "$backpressure_file")"
      has_issues=1
      ;;
  esac

  if prd_is_placeholder "$STATE_DIR/prd.json"; then
    echo "WARN: PRD still placeholder (run discovery)"
    has_issues=1
  elif ! validate_prd_path_nonfatal "$STATE_DIR/prd.json"; then
    echo "WARN: PRD is invalid"
    has_issues=1
  else
    echo "OK: PRD looks configured"
    local remaining
    remaining="$(count_incomplete_stories "$STATE_DIR/prd.json" 2>/dev/null || true)"
    if [ -n "$remaining" ]; then
      if [ "$remaining" -eq 0 ]; then
        echo "OK: PRD is complete"
      else
        echo "INFO: PRD has $remaining incomplete stor$( [ "$remaining" -eq 1 ] && printf 'y' || printf 'ies' )"
      fi
    fi
  fi

  local planning_file planning_status
  planning_file="$(planning_state_file)"
  planning_status="$(planning_get_status "$planning_file")"
  case "$planning_status" in
    planned)
      echo "OK: Planning state recorded"
      ;;
    skipped)
      echo "INFO: Planning explicitly skipped"
      ;;
    *)
      if [ -d "$REPO_PATH/specs" ]; then
        echo "INFO: Planning not recorded yet"
      else
        echo "INFO: Planning not recorded (no specs/ detected)"
      fi
      ;;
  esac

  if [ -f "$HOME/.ralph/notify-config" ]; then
    if grep -q '^NTFY_TOPIC=""' "$HOME/.ralph/notify-config" 2>/dev/null; then
      echo "WARN: Notifications configured but NTFY_TOPIC is empty"
      has_issues=1
    else
      echo "OK: Notifications configured"
    fi
  else
    echo "INFO: Notifications not configured"
  fi

  if ! command -v jq >/dev/null 2>&1; then
    echo "INFO: jq not found (optional for --status)"
  fi

  if [ "$SANDBOX_MODE" -eq 1 ]; then
    echo ""
    echo "Sandbox:"
    if [ "$SANDBOX_BACKEND" = "e2b" ]; then
      if [ -z "${E2B_API_KEY:-}" ]; then
        echo "WARN: E2B_API_KEY not set"
        has_issues=1
      else
        echo "OK: E2B_API_KEY set"
      fi
      if [ -x "${RALPH_E2B_BIN:-}" ]; then
        echo "OK: E2B helper found: ${RALPH_E2B_BIN}"
      else
        echo "WARN: E2B helper not found"
        has_issues=1
      fi
      if ! command -v node >/dev/null 2>&1; then
        echo "WARN: node not found (required for E2B helper)"
        has_issues=1
      else
        echo "OK: node available"
      fi
    else
      if ! command -v docker >/dev/null 2>&1; then
        echo "WARN: Docker not found"
        has_issues=1
      elif ! docker info >/dev/null 2>&1; then
        echo "WARN: Docker daemon not running"
        has_issues=1
      else
        echo "OK: Docker available"
      fi
      if command -v docker >/dev/null 2>&1 && docker image inspect "$SANDBOX_IMAGE" >/dev/null 2>&1; then
        echo "OK: Sandbox image found: $SANDBOX_IMAGE"
      else
        echo "WARN: Sandbox image not found: $SANDBOX_IMAGE"
        has_issues=1
      fi
    fi
  fi

  if [ "$has_issues" -eq 1 ]; then
    echo ""
    echo "Action: run 'ralph-run --next' or 'ralph-run --init'."
  fi
}

classify_next_step() {
  local agents_file="$STATE_DIR/AGENTS.md"
  local backpressure_file
  backpressure_file="$(backpressure_state_file)"
  ensure_backpressure_state "$agents_file"
  ensure_planning_state "$STATE_DIR/IMPLEMENTATION_PLAN.md"

  local backpressure_status
  backpressure_status="$(backpressure_overall_status "$backpressure_file")"

  if [ ! -f "$STATE_DIR/prd.json" ]; then
    if [ "$backpressure_status" = "unset" ] || [ "$backpressure_status" = "partial" ]; then
      printf "needs_backpressure\n"
    else
      printf "needs_prd\n"
    fi
    return 0
  fi

  local prd_placeholder=0
  if prd_is_placeholder "$STATE_DIR/prd.json"; then
    prd_placeholder=1
  fi
  if [ "$prd_placeholder" -eq 0 ] && ! validate_prd_path_nonfatal "$STATE_DIR/prd.json"; then
    printf "blocked\n"
    return 0
  fi

  if [ "$prd_placeholder" -eq 0 ]; then
    local remaining
    remaining="$(count_incomplete_stories "$STATE_DIR/prd.json" 2>/dev/null || true)"
    if [ -n "$remaining" ] && [ "$remaining" -eq 0 ]; then
      printf "complete\n"
      return 0
    fi
  fi

  if [ "$backpressure_status" = "unset" ] || [ "$backpressure_status" = "partial" ]; then
    printf "needs_backpressure\n"
    return 0
  fi

  if [ "$prd_placeholder" -eq 1 ]; then
    printf "needs_prd\n"
    return 0
  fi

  local planning_status
  planning_status="$(planning_get_status "$(planning_state_file)")"
  if [ -d "$REPO_PATH/specs" ] && [ "$planning_status" = "unset" ]; then
    printf "needs_plan\n"
    return 0
  fi

  printf "ready_to_build\n"
}

prompt_afk_options() {
  AFK_ITER_CHOICE="10"
  printf "Iterations [10]: "
  local input=""
  read -r input
  AFK_ITER_CHOICE="${input:-10}"
  if ! is_positive_int "$AFK_ITER_CHOICE"; then
    echo "Invalid iteration count, using 10." >&2
    AFK_ITER_CHOICE="10"
  fi

  if [ "$MAX_DURATION" -eq 0 ] 2>/dev/null; then
    printf "Max duration in minutes? [0=unlimited]: "
    local dur=""
    read -r dur
    dur="${dur:-0}"
    case "$dur" in
      *[!0-9]*) echo "Invalid duration, using unlimited." >&2 ;;
      *) MAX_DURATION="$dur" ;;
    esac
  fi

  if [ "$SANDBOX_MODE" -eq 0 ] && command -v docker >/dev/null 2>&1; then
    printf "Run in Docker sandbox? [y/N]: "
    local sb=""
    read -r sb
    case "$sb" in
      y|Y|yes|YES)
        SANDBOX_MODE=1
        if ! docker info >/dev/null 2>&1; then
          echo "Docker daemon not running. Continuing without sandbox." >&2
          SANDBOX_MODE=0
        elif ! docker image inspect "$SANDBOX_IMAGE" >/dev/null 2>&1; then
          echo "Sandbox image not found: $SANDBOX_IMAGE" >&2
          echo "Build it: docker build -t $SANDBOX_IMAGE -f templates/Dockerfile.sandbox ." >&2
          SANDBOX_MODE=0
        fi
        if [ "$SANDBOX_MODE" -eq 1 ]; then
          PROMPT_PROJECT_DIR="/workspace"
          PROMPT_STATE_DIR="/state"
          render_prompt "$TEMPLATE_DIR/PROMPT_build.overlay.md" "$BUILD_PROMPT"
        fi
        ;;
      *) ;;
    esac
  fi
}

run_next() {
  echo "Next-step helper"
  echo "Repo: $REPO_PATH"
  echo "State: $STATE_DIR"
  if [ "$SANDBOX_MODE" -eq 1 ]; then
    if [ "$SANDBOX_BACKEND" = "e2b" ]; then
      echo "Sandbox: e2b"
    else
      echo "Sandbox: $SANDBOX_IMAGE"
    fi
  fi
  echo ""
  local next_state choice
  while true; do
    next_state="$(classify_next_step)"
    echo "State: $next_state"

    case "$next_state" in
      needs_backpressure)
        echo "Recommendation: configure backpressure commands."
        echo "1) Run init"
        echo "2) Show status"
        echo "3) Exit"
        printf "Choose an option: "
        read -r choice
        case "$choice" in
          1) run_init || return 0 ;;
          2) print_status; return 0 ;;
          *) return 0 ;;
        esac
        ;;
      needs_prd)
        echo "Recommendation: run discovery."
        echo "1) discover (lean)"
        echo "2) discover-bmad"
        echo "3) discover-bmad-extended"
        echo "4) Exit"
        printf "Choose an option: "
        read -r choice
        case "$choice" in
          1) run_agent_once "$DISCOVER_PROMPT" 1 ;;
          2) run_agent_once "$DISCOVER_BMAD_PROMPT" 1 ;;
          3) run_agent_once "$DISCOVER_BMAD_EXTENDED_PROMPT" 1 ;;
          *) return 0 ;;
        esac
        ;;
      needs_plan)
        echo "Recommendation: run plan."
        echo "1) plan"
        echo "2) build (HTL)"
        echo "3) build (AFK)"
        echo "4) Exit"
        printf "Choose an option: "
        read -r choice
        case "$choice" in
          1) run_agent_once "$PLAN_PROMPT" ;;
          2) run_agent_once "$BUILD_PROMPT" ;;
          3) prompt_afk_options; run_agent_loop "$BUILD_PROMPT" "$AFK_ITER_CHOICE" ;;
          *) return 0 ;;
        esac
        ;;
      ready_to_build)
        echo "Recommendation: run build."
        echo "1) build (HTL)"
        echo "2) build (AFK)"
        echo "3) status"
        echo "4) Exit"
        printf "Choose an option: "
        read -r choice
        case "$choice" in
          1) run_agent_once "$BUILD_PROMPT" ;;
          2) prompt_afk_options; run_agent_loop "$BUILD_PROMPT" "$AFK_ITER_CHOICE" ;;
          3) print_status; return 0 ;;
          *) return 0 ;;
        esac
        ;;
      complete)
        echo "Recommendation: work is complete."
        echo "1) status"
        echo "2) Exit"
        printf "Choose an option: "
        read -r choice
        case "$choice" in
          1) print_status ;;
          *) ;;
        esac
        return 0
        ;;
      blocked)
        echo "Recommendation: fix the PRD or repo state before continuing."
        print_status
        return 0
        ;;
      *)
        echo "Recommendation unavailable."
        return 0
        ;;
    esac
    echo ""
  done
}

e2b_has_repo_changes() {
  if ! git -C "$REPO_PATH" diff --quiet --ignore-submodules --; then
    return 0
  fi
  if [ -n "$(git -C "$REPO_PATH" ls-files --others --exclude-standard)" ]; then
    return 0
  fi
  return 1
}

e2b_expected_branch_name() {
  local prd_file="$STATE_DIR/prd.json"
  if ! command -v jq >/dev/null 2>&1 || [ ! -f "$prd_file" ]; then
    return 0
  fi
  jq -r '.branchName // empty' "$prd_file" 2>/dev/null || true
}

e2b_commit_message() {
  local task_file="$STATE_DIR/current-task.json"
  local task_id=""
  local task_title=""

  if command -v jq >/dev/null 2>&1 && [ -f "$task_file" ]; then
    task_id="$(jq -r '.id // empty' "$task_file" 2>/dev/null || true)"
    task_title="$(jq -r '.title // empty' "$task_file" 2>/dev/null || true)"
  fi

  if [ -n "$task_id" ] && [ -n "$task_title" ]; then
    printf 'feat: [%s] - [%s]\n' "$task_id" "$task_title"
  elif [ -n "$task_title" ]; then
    printf 'feat: %s\n' "$task_title"
  else
    printf 'feat: Ralph E2B sync\n'
  fi
}

e2b_finalize_local_git() {
  [ "$SANDBOX_MODE" -eq 1 ] || return 0
  [ "$SANDBOX_BACKEND" = "e2b" ] || return 0

  local expected_branch=""
  expected_branch="$(e2b_expected_branch_name)"
  if [ -n "$expected_branch" ]; then
    local current_branch=""
    current_branch="$(git -C "$REPO_PATH" branch --show-current 2>/dev/null || true)"
    if [ "$current_branch" != "$expected_branch" ]; then
      if git -C "$REPO_PATH" show-ref --verify --quiet "refs/heads/$expected_branch"; then
        if ! git -C "$REPO_PATH" checkout "$expected_branch" >/dev/null 2>&1; then
          echo "E2B host finalize failed: could not switch to branch $expected_branch" >&2
          return 1
        fi
      else
        if ! git -C "$REPO_PATH" checkout -b "$expected_branch" >/dev/null 2>&1; then
          echo "E2B host finalize failed: could not create branch $expected_branch" >&2
          return 1
        fi
      fi
    fi
  fi

  if ! e2b_has_repo_changes; then
    echo "No repo changes to commit after E2B sync." >&2
    return 0
  fi

  if ! git -C "$REPO_PATH" add -A; then
    echo "E2B host finalize failed: could not stage repo changes" >&2
    return 1
  fi
  if git -C "$REPO_PATH" diff --cached --quiet --ignore-submodules --; then
    echo "No staged repo changes to commit after E2B sync." >&2
    return 0
  fi

  local commit_msg=""
  commit_msg="$(e2b_commit_message)"
  if ! git -C "$REPO_PATH" commit -m "$commit_msg" >/dev/null 2>&1; then
    echo "E2B host finalize failed: could not commit repo changes locally" >&2
    return 1
  fi

  echo "Committed E2B repo changes locally: $commit_msg"
}

update_loop_state() {
  local iteration="$1"
  local status="$2"
  local output="${3:-}"
  local now
  now="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

  local prev_stuck_task_id=""
  local prev_stuck_count="0"
  local prev_output_hash=""
  local prev_output_repeat="0"
  if [ -f "$LOOP_STATE_FILE" ]; then
    prev_stuck_task_id="$(grep '^stuck_task_id=' "$LOOP_STATE_FILE" | tail -1 | cut -d= -f2- || true)"
    prev_stuck_count="$(grep '^stuck_count=' "$LOOP_STATE_FILE" | tail -1 | cut -d= -f2- || true)"
    prev_output_hash="$(grep '^last_output_hash=' "$LOOP_STATE_FILE" | tail -1 | cut -d= -f2- || true)"
    prev_output_repeat="$(grep '^output_repeat_count=' "$LOOP_STATE_FILE" | tail -1 | cut -d= -f2- || true)"
  fi
  prev_stuck_count="${prev_stuck_count:-0}"
  prev_output_repeat="${prev_output_repeat:-0}"

  local current_task_id
  current_task_id="$(get_current_task_id)"
  local new_stuck_count="0"
  if [ -n "$current_task_id" ] && [ "$current_task_id" = "$prev_stuck_task_id" ] && { [ "$status" = "error" ] || [ "$status" = "incomplete" ]; }; then
    new_stuck_count=$((prev_stuck_count + 1))
  elif [ -n "$current_task_id" ] && [ "$status" = "running" ] && [ "$current_task_id" = "$prev_stuck_task_id" ]; then
    new_stuck_count="$prev_stuck_count"
  else
    new_stuck_count="0"
  fi

  local current_output_hash=""
  local new_output_repeat="0"
  if [ "$status" != "running" ] && [ -n "$output" ]; then
    current_output_hash="$(compute_output_hash "$output")"
    if [ -n "$current_output_hash" ] && [ "$current_output_hash" = "$prev_output_hash" ]; then
      new_output_repeat=$((prev_output_repeat + 1))
    else
      new_output_repeat="0"
    fi
  else
    current_output_hash="$prev_output_hash"
    new_output_repeat="$prev_output_repeat"
  fi

  {
    echo "last_iteration=$iteration"
    echo "last_status=$status"
    echo "last_run_utc=$now"
    echo "stuck_task_id=$current_task_id"
    echo "stuck_count=$new_stuck_count"
    echo "last_output_hash=$current_output_hash"
    echo "output_repeat_count=$new_output_repeat"
  } > "$LOOP_STATE_FILE"
}

skip_stuck_task() {
  local task_id="$1"
  local prd_file="$STATE_DIR/prd.json"
  local guardrails_file="$STATE_DIR/guardrails.md"
  if ! command -v jq >/dev/null 2>&1; then
    return 0
  fi
  if [ ! -f "$prd_file" ]; then
    return 0
  fi
  local tmpfile
  tmpfile="$(mktemp "$STATE_DIR/prd.tmp.XXXXXX")"
  jq --arg tid "$task_id" '
    (.userStories // []) |= map(
      if .id == $tid then .passes = "skip" else . end
    )
  ' "$prd_file" > "$tmpfile" && mv "$tmpfile" "$prd_file"

  local skip_ts
  skip_ts="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  {
    echo ""
    echo "## Task $task_id skipped — $skip_ts"
    echo "Stuck for ${RALPH_STUCK_THRESHOLD:-3} iterations. Skipped to unblock progress."
    echo "---"
  } >> "$guardrails_file"

  send_notification "Task Skipped" "Ralph skipped stuck task $task_id after ${RALPH_STUCK_THRESHOLD:-3} attempts."
  echo "Skipped stuck task: $task_id"
}

check_stuck_threshold() {
  local threshold="${RALPH_STUCK_THRESHOLD:-3}"
  if [ ! -f "$LOOP_STATE_FILE" ]; then
    return 0
  fi
  local stuck_count
  stuck_count="$(grep '^stuck_count=' "$LOOP_STATE_FILE" | tail -1 | cut -d= -f2- || echo "0")"
  stuck_count="${stuck_count:-0}"
  if [ "$stuck_count" -ge "$threshold" ]; then
    local stuck_id
    stuck_id="$(grep '^stuck_task_id=' "$LOOP_STATE_FILE" | tail -1 | cut -d= -f2- || echo "")"
    if [ -n "$stuck_id" ]; then
      skip_stuck_task "$stuck_id"
      extract_current_task
    fi
  fi
}

run_agent_once() {
  local prompt_file="$1"
  local interactive="${2:-0}"
  local log_file="$STATE_DIR/last-run.log"
  : > "$log_file"
  if [ "$interactive" -ne 1 ]; then
    extract_current_task
  fi
  set +e
  if [ "$SANDBOX_MODE" -eq 1 ]; then
    if [ "$interactive" -eq 1 ]; then
      sandbox_run_agent "$prompt_file" "$INTERACTIVE_CMD_STR" 1 2>&1 | tee -a "$log_file"
      local status=${PIPESTATUS[0]}
    else
      sandbox_run_agent "$prompt_file" "$HTL_CMD_STR" 0 2>&1 | tee -a "$log_file"
      local status=${PIPESTATUS[0]}
    fi
  elif [ "$interactive" -eq 1 ]; then
    if echo "$INTERACTIVE_CMD_STR" | grep -Eq -- '(^|[[:space:]])-p($|[[:space:]])|--print'; then
      echo "Interactive agent command must not include -p/--print." >&2
      echo "Set RALPH_AGENT_CMD_INTERACTIVE to an interactive command." >&2
      return 1
    fi
    export RALPH_WORK_DIR="$OVERLAY_DIR"
    export RALPH_PROMPT_FILE="$prompt_file"
    export RALPH_CMD="$INTERACTIVE_CMD_STR"

    echo "Starting interactive discovery session..."
    echo "Log: $log_file"

    if command -v script >/dev/null 2>&1; then
      if script -q /dev/null echo test >/dev/null 2>&1; then
        script -q "$log_file" bash -c 'cd "$RALPH_WORK_DIR" && $RALPH_CMD "$(cat "$RALPH_PROMPT_FILE")"'
      else
        script -q -c 'cd "$RALPH_WORK_DIR" && $RALPH_CMD "$(cat "$RALPH_PROMPT_FILE")"' "$log_file"
      fi
      local status=$?
    else
      (cd "$OVERLAY_DIR" && $INTERACTIVE_CMD_STR "$(cat "$prompt_file")")
      local status=$?
    fi
    unset RALPH_WORK_DIR RALPH_PROMPT_FILE RALPH_CMD
  else
    (cd "$OVERLAY_DIR" && bash -c "$HTL_CMD_STR" < "$prompt_file" 2>&1 | tee -a "$log_file")
    local status=${PIPESTATUS[0]}
  fi
  set -e
  if [ "$status" -eq 0 ] && [ "$SANDBOX_MODE" -eq 1 ] && [ "$SANDBOX_BACKEND" = "e2b" ]; then
    if ! e2b_finalize_local_git; then
      echo "Local git finalize failed after E2B sync." >&2
      return 1
    fi
  fi
  if [ "$status" -ne 0 ]; then
    if grep -q "EPERM: operation not permitted, open '.*/\\.claude/debug/" "$log_file" 2>/dev/null; then
      echo "Agent failed: Claude could not write to ~/.claude/debug (permission denied)." >&2
      echo "Fix: ensure ~/.claude/debug exists and is writable." >&2
    fi
    echo "Agent exited with status $status" >&2
    echo "Last output (tail):" >&2
    tail -n 40 "$log_file" >&2
    echo "Full log: $log_file" >&2
    return "$status"
  fi
  if [ "$prompt_file" = "$PLAN_PROMPT" ]; then
    planning_set_status "$(planning_state_file)" "planned" "plan-ran"
  elif [ "$prompt_file" = "$DISCOVER_PROMPT" ] || [ "$prompt_file" = "$DISCOVER_BMAD_PROMPT" ] || [ "$prompt_file" = "$DISCOVER_BMAD_EXTENDED_PROMPT" ]; then
    planning_set_status "$(planning_state_file)" "unset" "discovery-ran"
  fi
}

print_loop_summary() {
  local base_ref="$1"
  if ! git -C "$REPO_PATH" rev-parse --verify "$base_ref" >/dev/null 2>&1; then
    return 0
  fi
  local commits
  commits="$(git -C "$REPO_PATH" log --oneline "$base_ref"..HEAD 2>/dev/null || true)"
  if [ -n "$commits" ]; then
    echo ""
    echo "=== Loop Summary ==="
    echo "$commits"
  fi
}

run_agent_loop() {
  local prompt_file="$1"
  local max_iter="$2"
  local log_file="$STATE_DIR/last-run.log"
  local loop_base_ref
  loop_base_ref="$(git -C "$REPO_PATH" rev-parse HEAD 2>/dev/null || echo "")"
  local -a timeout_prefix=()
  local timeout_secs="${RALPH_ITERATION_TIMEOUT:-}"
  local heartbeat_secs="${RALPH_HEARTBEAT_SECS:-30}"
  local loop_start_ts
  loop_start_ts="$(date +%s)"
  echo "AFK monitoring:"
  echo "  tail -f $log_file"
  echo "  ralph-run --status --repo $REPO_PATH"
  if [ -n "$timeout_secs" ]; then
    echo "  (iteration timeout: ${timeout_secs}s)"
  fi
  if [ "$MAX_DURATION" -gt 0 ] 2>/dev/null; then
    echo "  (duration limit: ${MAX_DURATION}m)"
  fi
  if [ -n "$timeout_secs" ]; then
    if command -v timeout >/dev/null 2>&1; then
      timeout_prefix=(timeout "$timeout_secs")
    elif command -v gtimeout >/dev/null 2>&1; then
      timeout_prefix=(gtimeout "$timeout_secs")
    fi
  fi
  local i
  for i in $(seq 1 "$max_iter"); do
    if [ "$MAX_DURATION" -gt 0 ] 2>/dev/null; then
      local now_ts
      now_ts="$(date +%s)"
      local elapsed_mins=$(( (now_ts - loop_start_ts) / 60 ))
      if [ "$elapsed_mins" -ge "$MAX_DURATION" ]; then
        echo "Duration limit reached (${MAX_DURATION}m)"
        print_loop_summary "$loop_base_ref"
        send_notification "Build Stopped" "Ralph reached duration limit (${MAX_DURATION}m)."
        exit 1
      fi
    fi
    echo "=== Iteration $i ==="
    extract_current_task
    update_loop_state "$i" "running"
    set +e
    printf "=== Iteration %s ===\n" "$i" >> "$log_file"
    local start_ts
    start_ts="$(date +%s)"
    local heartbeat_pid=""
    local iter_output_file
    iter_output_file="$(mktemp "$STATE_DIR/iteration-output.XXXXXX")"
    if is_positive_int "$heartbeat_secs" && [ "$heartbeat_secs" -gt 0 ]; then
      (
        while true; do
          sleep "$heartbeat_secs"
          local now
          now="$(date +%s)"
          local elapsed=$((now - start_ts))
          echo "Heartbeat: iteration $i running (${elapsed}s elapsed)"
        done
      ) &
      heartbeat_pid=$!
    fi
    if [ "$SANDBOX_MODE" -eq 1 ]; then
      if [ "${#timeout_prefix[@]}" -gt 0 ]; then
        sandbox_run_agent "$prompt_file" "$AFK_CMD_STR" 0 "${timeout_prefix[@]}" >"$iter_output_file" 2>&1
        STATUS=$?
        if [ "$STATUS" -eq 124 ]; then
          echo "Warning: iteration timed out after ${timeout_secs}s" >&2
        fi
      else
        sandbox_run_agent "$prompt_file" "$AFK_CMD_STR" 0 >"$iter_output_file" 2>&1
        STATUS=$?
      fi
    elif [ "${#timeout_prefix[@]}" -gt 0 ]; then
      (cd "$OVERLAY_DIR" && "${timeout_prefix[@]}" bash -c "$AFK_CMD_STR" < "$prompt_file") >"$iter_output_file" 2>&1
      STATUS=$?
      if [ "$STATUS" -eq 124 ]; then
        echo "Warning: iteration timed out after ${timeout_secs}s" >&2
      fi
    else
      (cd "$OVERLAY_DIR" && bash -c "$AFK_CMD_STR" < "$prompt_file") >"$iter_output_file" 2>&1
      STATUS=$?
    fi
    OUTPUT="$(cat "$iter_output_file")"
    if [ -n "$OUTPUT" ]; then
      printf "%s\n" "$OUTPUT" | tee -a "$log_file" >&2
    fi
    rm -f "$iter_output_file"
    if [ -n "$heartbeat_pid" ]; then
      kill "$heartbeat_pid" >/dev/null 2>&1 || true
    fi
    set -e
    if [ "$STATUS" -eq 0 ] && [ "$SANDBOX_MODE" -eq 1 ] && [ "$SANDBOX_BACKEND" = "e2b" ]; then
      if ! e2b_finalize_local_git; then
        OUTPUT="$OUTPUT"$'\n'"Local git finalize failed after E2B sync."
        STATUS=1
      fi
    fi
    local append_guardrails=0
    if [ "$STATUS" -eq 0 ] && echo "$OUTPUT" | grep -q "<promise>COMPLETE</promise>"; then
      if verify_completion; then
        update_loop_state "$i" "complete"
        echo "Done."
        print_loop_summary "$loop_base_ref"
        send_notification "Build Complete" "Ralph completed all tasks."
        exit 0
      else
        echo "Warning: agent claimed COMPLETE but prd.json has remaining tasks" >&2
        update_loop_state "$i" "incomplete" "$OUTPUT"
        local guardrails_file="$STATE_DIR/guardrails.md"
        local premature_ts
        premature_ts="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
        {
          echo ""
          echo "### Sign: Premature COMPLETE — $premature_ts"
          echo "- Trigger: Agent output <promise>COMPLETE</promise> but prd.json still has passes:false tasks"
          echo "- Avoidance: Verify all stories pass before claiming completion"
          echo "---"
        } >> "$guardrails_file"
      fi
    elif [ "$STATUS" -ne 0 ]; then
      update_loop_state "$i" "error" "$OUTPUT"
      echo "Warning: agent exited with status $STATUS" >&2
      send_notification "Build Needs Attention" "Ralph iteration $i exited with status $STATUS."
      append_guardrails=1
    else
      update_loop_state "$i" "incomplete" "$OUTPUT"
      append_guardrails=1
    fi
    if [ "$append_guardrails" -eq 1 ]; then
      local guardrails_file="$STATE_DIR/guardrails.md"
      local fail_ts
      fail_ts="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
      {
        echo ""
        echo "## Iteration $i — $fail_ts — exit status $STATUS"
        echo "Last 20 lines of output:"
        echo '```'
        tail -n 20 "$log_file" 2>/dev/null || echo "(no output)"
        echo '```'
        echo "---"
      } >> "$guardrails_file"
    fi
    local cb_threshold="${RALPH_CIRCUIT_BREAKER:-3}"
    local cb_repeat
    cb_repeat="$(grep '^output_repeat_count=' "$LOOP_STATE_FILE" | tail -1 | cut -d= -f2- || echo "0")"
    cb_repeat="${cb_repeat:-0}"
    if [ "$cb_repeat" -ge "$cb_threshold" ]; then
      echo "Circuit breaker: output unchanged for $cb_repeat iterations. Exiting." >&2
      print_loop_summary "$loop_base_ref"
      send_notification "Build Stopped" "Ralph circuit breaker: identical output for $cb_repeat iterations."
      exit 1
    fi
    check_stuck_threshold
    if [ -s "$log_file" ]; then
      echo "Last output (tail):"
      tail -n 10 "$log_file"
    fi
    sleep 2
  done
  echo "Warning: max iterations reached"
  print_loop_summary "$loop_base_ref"
  send_notification "Build Stopped" "Ralph reached max iterations ($max_iter)."
  exit 1
}
