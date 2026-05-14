usage() {
  cat <<'USAGE'
Usage:
  ralph-run [discover|discover-bmad|discover-bmad-extended|plan|build] [options]

Supported agents:
  Claude Code, Codex, Pi Coding Agent

Options:
  --repo PATH         Target repo path (default: cwd)
  --once              Run a single iteration (HTL)
  --iterations N      Run N iterations (AFK)
  --setup-only        Only set up overlay + state, do not run agent
  --load-prd FILE     Validate and copy a PRD JSON file into state/prd.json
  --tui-snippet       Print ralph-tui prompt snippet for this repo
  --plan-only         Run plan mode only if specs/ exists
  --status            Print loop metadata and PRD status
  --setup-notifications  Configure ntfy notifications
  --notify-test       Send a test notification
  --init              Configure backpressure and notifications (interactive)
  --auto-backpressure  Apply detected backpressure defaults non-interactively
  --next              Recommend and run the next step (interactive)
  --doctor            Check repo + state readiness
  --tdd               Enable TDD mode (default)
  --no-tdd            Disable TDD mode
  --allow-main        Allow running on main/master
  --max-duration MIN  Wall-clock time limit for AFK loops (minutes, 0=unlimited)
  --sandbox           Run agent inside a Docker container
  --sandbox-image IMG Docker image to use (default: ralph-sandbox)
  --sandbox-backend B Sandbox backend: docker|e2b (default: docker)
  --sync-verify       Verify E2B post-sync checksums (debugging aid)
  --version           Print version and exit
  --clean             Remove state, overlay, and auto-generated agent instruction files for repo
  --force             Skip confirmation prompt for --clean
  -h, --help          Show help

Examples:
  ralph-run discover --once
  ralph-run discover-bmad --once
  ralph-run discover-bmad-extended --once
  ralph-run --setup-only
  ralph-run --setup-only --auto-backpressure --load-prd ./prd.json
  ralph-run --setup-notifications
  ralph-run --notify-test
  ralph-run --init
  ralph-run --next
  ralph-run --status --repo /path/to/repo
  ralph-run build --once
  ralph-run build --iterations 10
  ralph-run build --iterations 10 --max-duration 60
  ralph-run build --iterations 10 --sandbox --repo ~/myproject

Environment:
  RALPH_HOME            Path to ralph tool repo (optional)
  RALPH_TOOL_DIR        Alternate tool directory containing templates (optional)
  RALPH_STATE_KEY       Override state directory key (optional)
  RALPH_STATE_DIR       State root (default: ~/.ralph/state)
  RALPH_OVERLAY_DIR     Overlay root (default: /tmp/ralph)
  RALPH_AGENT_CMD_HTL   Agent command for HTL (env override wins; auto-detects claude, codex, or pi)
  RALPH_AGENT_CMD_AFK   Agent command for AFK (env override wins; auto-detects claude, codex, or pi)
  RALPH_AGENT_CMD_INTERACTIVE  Agent command for discovery/plan interviews (env override wins; auto-detects claude, codex, or pi)
  RALPH_ITERATION_TIMEOUT  Max seconds per AFK iteration (optional)
  RALPH_HEARTBEAT_SECS  Seconds between AFK heartbeat updates (default: 30)
  RALPH_TDD             Enable TDD mode (default: true)
  RALPH_BACKPRESSURE_PRESET  Backpressure preset: auto|python|ts|rust (default: auto)
  RALPH_BMAD_WRITE_TASKS  Write BMAD artifacts into repo tasks/ (default: false)
  RALPH_STUCK_THRESHOLD   Skip stuck task after N consecutive failures (default: 3)
  RALPH_CIRCUIT_BREAKER   Exit after N iterations with identical output (default: 3)
  RALPH_MAX_DURATION    Wall-clock time limit for AFK loops in minutes (optional)
  RALPH_SANDBOX         Enable sandbox mode (default: 0)
  RALPH_SANDBOX_IMAGE   Docker image for sandbox (default: ralph-sandbox)
  RALPH_SANDBOX_BACKEND Sandbox backend: docker|e2b (default: docker)
  RALPH_CODEX_SANDBOX_CONFIG  Optional Codex config.toml uploaded into E2B sandboxes
  ANTHROPIC_API_KEY     Required for Claude Code in E2B (--bare API-key auth)
  E2B_API_KEY           E2B API key (required for --sandbox-backend e2b)
USAGE
}

resolve_path() {
  local path="$1"
  while [ -L "$path" ]; do
    local target
    target=$(readlink "$path")
    if [[ "$target" != /* ]]; then
      path="$(cd "$(dirname "$path")" && pwd)/$target"
    else
      path="$target"
    fi
  done
  echo "$path"
}

normalize_dir_path() {
  local path="$1"
  if [[ -z "$path" ]]; then
    return 1
  fi
  if [[ "$path" != /* ]]; then
    path="$(cd "$REPO_PATH" && cd "$path" && pwd)"
  else
    path="$(cd "$path" && pwd)"
  fi
  printf "%s\n" "$path"
}

path_within_dir() {
  local path="$1"
  local dir="$2"
  case "$path" in
    "$dir"|"$dir"/*) return 0 ;;
    *) return 1 ;;
  esac
}

git_metadata_dirs() {
  local gitdir=""
  local common_dir=""
  local path=""
  local seen=""

  gitdir="$(git -C "$REPO_PATH" rev-parse --git-dir 2>/dev/null || true)"
  common_dir="$(git -C "$REPO_PATH" rev-parse --git-common-dir 2>/dev/null || true)"

  for path in "$gitdir" "$common_dir"; do
    [ -n "$path" ] || continue
    path="$(normalize_dir_path "$path")" || continue
    case ":$seen:" in
      *":$path:"*) continue ;;
    esac
    seen="${seen}:$path"
    printf "%s\n" "$path"
  done
}

augment_codex_exec_command() {
  local cmd="$1"
  local dir=""

  [[ "$cmd" == *"codex exec"* ]] || {
    printf "%s\n" "$cmd"
    return 0
  }

  case " $cmd " in
    *" --add-dir $STATE_DIR "*) ;;
    *) cmd="$cmd --add-dir $STATE_DIR" ;;
  esac

  while IFS= read -r dir; do
    [ -n "$dir" ] || continue
    if path_within_dir "$dir" "$REPO_PATH" || path_within_dir "$dir" "$STATE_DIR"; then
      continue
    fi
    case " $cmd " in
      *" --add-dir $dir "*) ;;
      *) cmd="$cmd --add-dir $dir" ;;
    esac
  done < <(git_metadata_dirs)

  printf "%s\n" "$cmd"
}

hash_path() {
  local input="$1"
  if command -v shasum >/dev/null 2>&1; then
    printf "%s" "$input" | shasum -a 256 | awk '{print $1}' | cut -c1-8
    return 0
  fi
  if command -v md5sum >/dev/null 2>&1; then
    printf "%s" "$input" | md5sum | awk '{print $1}' | cut -c1-8
    return 0
  fi
  if command -v md5 >/dev/null 2>&1; then
    if printf "" | md5 -q >/dev/null 2>&1; then
      printf "%s" "$input" | md5 -q | cut -c1-8
    else
      printf "%s" "$input" | md5 | awk '{print $NF}' | cut -c1-8
    fi
    return 0
  fi
  echo "missing_hash_tool"
  return 1
}

is_positive_int() {
  case "$1" in
    ''|*[!0-9]*)
      return 1
      ;;
    *)
      [ "$1" -gt 0 ]
      ;;
  esac
}

validate_prd_file() {
  local prd_path="$1"
  local validator="$RALPH_TOOL_ROOT/scripts/validate_prd.py"
  if [ ! -f "$prd_path" ]; then
    echo "PRD file not found: $prd_path" >&2
    exit 1
  fi
  if ! command -v python3 >/dev/null 2>&1; then
    echo "Strict PRD validation requires python3" >&2
    exit 1
  fi
  if [ ! -f "$validator" ]; then
    echo "PRD validator not found: $validator" >&2
    exit 1
  fi
  if ! PRD_STORY_COUNT="$(python3 "$validator" "$prd_path")"; then
    exit 1
  fi
}

validate_prd_path_nonfatal() {
  local prd_path="$1"
  local validator="$RALPH_TOOL_ROOT/scripts/validate_prd.py"
  if [ ! -f "$prd_path" ] || [ ! -f "$validator" ]; then
    return 1
  fi
  if ! command -v python3 >/dev/null 2>&1; then
    return 1
  fi
  python3 "$validator" "$prd_path" >/dev/null 2>&1
}

find_templates_dir() {
  local candidates=()
  if [ -n "${RALPH_HOME:-}" ]; then
    candidates+=("$(cd "$RALPH_HOME" && pwd)")
  fi
  if [ -n "${RALPH_TOOL_DIR:-}" ]; then
    candidates+=("$(cd "$RALPH_TOOL_DIR" && pwd)")
  fi
  candidates+=("$(cd "$SCRIPT_DIR/.." && pwd)")
  candidates+=("$HOME/.ralph/tool")

  local base
  for base in "${candidates[@]}"; do
    if [ -d "$base/templates" ]; then
      echo "$base"
      return 0
    fi
  done
  return 1
}

copy_if_missing() {
  local src="$1"
  local dest="$2"
  if [ ! -f "$dest" ]; then
    cp "$src" "$dest"
  fi
}

load_prd_into_state() {
  local source_path="$1"
  local dest_path="$STATE_DIR/prd.json"
  cp "$source_path" "$dest_path"
  echo "Loaded PRD: ${PRD_STORY_COUNT} stories from $source_path"
}

prd_is_placeholder() {
  local prd_file="${1:-$STATE_DIR/prd.json}"
  [ -f "$prd_file" ] && grep -q "Replace this placeholder story" "$prd_file"
}

count_incomplete_stories() {
  local prd_file="${1:-$STATE_DIR/prd.json}"
  if [ ! -f "$prd_file" ] || ! command -v python3 >/dev/null 2>&1; then
    echo ""
    return 1
  fi
  python3 - "$prd_file" <<'PY'
import json, sys
path = sys.argv[1]
try:
    with open(path, "r", encoding="utf-8") as fh:
        data = json.load(fh)
except Exception:
    print("")
    raise SystemExit(1)
stories = data.get("userStories") or []
remaining = 0
for story in stories:
    if not story.get("passes", False):
        remaining += 1
print(remaining)
PY
}

implementation_plan_is_placeholder() {
  local plan_file="${1:-$STATE_DIR/IMPLEMENTATION_PLAN.md}"
  local template_file="${2:-$TEMPLATE_DIR/IMPLEMENTATION_PLAN.md}"
  [ -f "$plan_file" ] || return 0
  [ -f "$template_file" ] || return 1
  cmp -s "$plan_file" "$template_file"
}

planning_state_file() {
  printf "%s\n" "$STATE_DIR/planning.json"
}

write_default_planning_state() {
  local file="$1"
  cat > "$file" <<'EOF'
{
  "status": "unset",
  "reason": "",
  "updatedAt": ""
}
EOF
}

planning_set_status() {
  local file="$1"
  local status="$2"
  local reason="${3:-}"
  python3 - "$file" "$status" "$reason" <<'PY'
import json, sys, datetime
path, status, reason = sys.argv[1:4]
with open(path, "r", encoding="utf-8") as fh:
    data = json.load(fh)
data["status"] = status
data["reason"] = reason
data["updatedAt"] = datetime.datetime.now(datetime.timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")
with open(path, "w", encoding="utf-8") as fh:
    json.dump(data, fh, indent=2)
    fh.write("\n")
PY
}

planning_get_status() {
  local file="$1"
  python3 - "$file" <<'PY'
import json, sys
path = sys.argv[1]
with open(path, "r", encoding="utf-8") as fh:
    data = json.load(fh)
print((data.get("status") or "unset"))
PY
}

planning_summary() {
  local file="$1"
  python3 - "$file" <<'PY'
import json, sys
path = sys.argv[1]
with open(path, "r", encoding="utf-8") as fh:
    data = json.load(fh)
status = data.get("status") or "unset"
reason = data.get("reason") or ""
if reason:
    print(f"{status} ({reason})")
else:
    print(status)
PY
}

migrate_planning_state_from_plan() {
  local plan_file="$1"
  local state_file="$2"
  write_default_planning_state "$state_file"
  if [ -f "$plan_file" ] && ! implementation_plan_is_placeholder "$plan_file" "$TEMPLATE_DIR/IMPLEMENTATION_PLAN.md"; then
    planning_set_status "$state_file" "planned" "migrated-from-plan"
  fi
}

ensure_planning_state() {
  local plan_file="${1:-$STATE_DIR/IMPLEMENTATION_PLAN.md}"
  local state_file
  state_file="$(planning_state_file)"
  if [ ! -f "$state_file" ]; then
    migrate_planning_state_from_plan "$plan_file" "$state_file"
  fi
}

ensure_git_exclude() {
  local repo="$1"
  local entry="$2"
  local git_dir="$repo/.git"
  local exclude_file=""
  git_dir="$(git -C "$repo" rev-parse --git-dir 2>/dev/null || printf "%s\n" "$git_dir")"
  git_dir="$(normalize_dir_path "$git_dir" 2>/dev/null || printf "%s\n" "$git_dir")"
  exclude_file="$git_dir/info/exclude"
  mkdir -p "$(dirname "$exclude_file")"
  touch "$exclude_file"
  if ! grep -qx "$entry" "$exclude_file"; then
    echo "$entry" >> "$exclude_file"
  fi
}

agent_runtime_from_command() {
  local cmd="${1:-}"
  local bin="${cmd%% *}"
  bin="$(basename "$bin")"
  if [[ "$bin" == *claude* ]]; then
    echo "claude"
  elif [[ "$bin" == *codex* ]]; then
    echo "codex"
  elif [[ "$bin" == "pi" ]]; then
    echo "pi"
  else
    echo ""
  fi
}

agent_instruction_filename() {
  local runtime="$1"
  case "$runtime" in
    claude) echo "CLAUDE.md" ;;
    codex) echo "AGENTS.md" ;;
    *) echo "" ;;
  esac
}

ensure_instruction_file() {
  local repo="$1"
  local runtime="$2"
  local agents_file="$STATE_DIR/AGENTS.md"
  local instruction_name
  instruction_name="$(agent_instruction_filename "$runtime")"
  if [ -z "$instruction_name" ]; then
    return 0
  fi
  local instruction_file="$repo/$instruction_name"
  local marker="Generated by ralph-run from $agents_file"

  local should_write="false"
  if [ -f "$instruction_file" ]; then
    if grep -q "$marker" "$instruction_file"; then
      should_write="true"
    else
      if git -C "$repo" ls-files --error-unmatch "$instruction_name" >/dev/null 2>&1; then
        echo "$instruction_name is tracked; leaving it unchanged." >&2
        return 0
      fi
      echo "$instruction_name exists; leaving it unchanged." >&2
      return 0
    fi
  else
    should_write="true"
  fi

  if [ "$should_write" = "true" ]; then
    {
      echo "<!-- $marker -->"
      echo ""
      cat "$agents_file"
    } > "$instruction_file"
    ensure_git_exclude "$repo" "$instruction_name"
  fi
}

ensure_agent_instructions() {
  local repo="$1"
  local runtime=""
  for runtime in \
    "$(agent_runtime_from_command "$HTL_CMD_STR")" \
    "$(agent_runtime_from_command "$AFK_CMD_STR")" \
    "$(agent_runtime_from_command "$INTERACTIVE_CMD_STR")"; do
    ensure_instruction_file "$repo" "$runtime"
  done
}

detect_agent_defaults() {
  if command -v claude >/dev/null 2>&1; then
    printf '%s\n%s\n%s\n' "claude -p" "claude -p --permission-mode auto" "claude"
    return 0
  fi
  if command -v codex >/dev/null 2>&1; then
    printf '%s\n%s\n%s\n' "codex exec" "codex exec --full-auto" "codex"
    return 0
  fi
  if command -v pi >/dev/null 2>&1; then
    printf '%s\n%s\n%s\n' "pi -p" "pi -p" "pi"
    return 0
  fi
  return 1
}

list_available_agents() {
  local found=0
  local runtime=""
  for runtime in claude codex pi; do
    if command -v "$runtime" >/dev/null 2>&1; then
      if [ "$found" -eq 1 ]; then
        printf ', '
      fi
      printf '%s' "$runtime"
      found=1
    fi
  done
  if [ "$found" -eq 0 ]; then
    printf 'none'
  fi
}

agent_env_vars() {
  cat <<'EOF'
ANTHROPIC_API_KEY
ANTHROPIC_OAUTH_TOKEN
OPENAI_API_KEY
CLAUDE_API_KEY
GOOGLE_API_KEY
GEMINI_API_KEY
AZURE_OPENAI_API_KEY
AZURE_OPENAI_BASE_URL
AZURE_OPENAI_RESOURCE_NAME
AZURE_OPENAI_API_VERSION
AZURE_OPENAI_DEPLOYMENT_NAME_MAP
GROQ_API_KEY
CEREBRAS_API_KEY
XAI_API_KEY
OPENROUTER_API_KEY
AI_GATEWAY_API_KEY
ZAI_API_KEY
MISTRAL_API_KEY
MINIMAX_API_KEY
OPENCODE_API_KEY
KIMI_API_KEY
AWS_PROFILE
AWS_ACCESS_KEY_ID
AWS_SECRET_ACCESS_KEY
AWS_BEARER_TOKEN_BEDROCK
AWS_REGION
GITHUB_PAT_TOKEN
PI_CODING_AGENT_DIR
PI_PACKAGE_DIR
PI_OFFLINE
PI_AI_ANTIGRAVITY_VERSION
PI_SHARE_VIEWER_URL
EOF
}

extract_current_task() {
  local prd_file="$STATE_DIR/prd.json"
  local task_file="$STATE_DIR/current-task.json"
  if ! command -v jq >/dev/null 2>&1; then
    echo "{}" > "$task_file"
    return 0
  fi
  if [ ! -f "$prd_file" ]; then
    echo "{}" > "$task_file"
    return 0
  fi
  local task
  task="$(jq '[(.userStories // [])[] | select(.passes == false)] | sort_by(.priority) | .[0] // {}' "$prd_file" 2>/dev/null || echo "{}")"
  printf "%s\n" "$task" > "$task_file"
}

escape_sed() {
  printf "%s" "$1" | sed -e 's/[\\&|]/\\&/g'
}

shell_quote() {
  printf "%q" "$1"
}

checksum_file() {
  local path="$1"
  if [ ! -f "$path" ]; then
    echo ""
    return 1
  fi
  if command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$path" | awk '{print $1}'
    return 0
  fi
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$path" | awk '{print $1}'
    return 0
  fi
  if command -v md5sum >/dev/null 2>&1; then
    md5sum "$path" | awk '{print $1}'
    return 0
  fi
  if command -v md5 >/dev/null 2>&1; then
    if md5 -q "$path" >/dev/null 2>&1; then
      md5 -q "$path"
    else
      md5 "$path" | awk '{print $NF}'
    fi
    return 0
  fi
  echo ""
  return 1
}

render_prompt() {
  local template="$1"
  local output="$2"
  local bmad_write_tasks="${RALPH_BMAD_WRITE_TASKS:-false}"
  local tdd_mode="$TDD_MODE"
  local escaped_project_dir
  local escaped_state_dir
  local escaped_bmad
  local escaped_tdd
  escaped_project_dir="$(escape_sed "$PROMPT_PROJECT_DIR")"
  escaped_state_dir="$(escape_sed "$PROMPT_STATE_DIR")"
  escaped_bmad="$(escape_sed "$bmad_write_tasks")"
  escaped_tdd="$(escape_sed "$tdd_mode")"
  sed \
    -e "s|__PROJECT_DIR__|$escaped_project_dir|g" \
    -e "s|__STATE_DIR__|$escaped_state_dir|g" \
    -e "s|__BMAD_WRITE_TASKS__|$escaped_bmad|g" \
    -e "s|__TDD_MODE__|$escaped_tdd|g" \
    "$template" > "$output"
}

setup_notifications() {
  local notify_file="$HOME/.ralph/notify-config"
  mkdir -p "$(dirname "$notify_file")"
  if [ -f "$notify_file" ]; then
    echo "Notification config already exists: $notify_file"
    return 0
  fi
  cat <<'EOF' > "$notify_file"
# NTFY notifications for ralph-run
# Fill in a topic or full URL.
NTFY_TOPIC=""
NTFY_URL="https://ntfy.sh"
EOF
  echo "Created $notify_file"
}

print_status() {
  echo "State: $STATE_DIR"
  if [ -f "$(backpressure_state_file)" ]; then
    echo "Backpressure: $(backpressure_summary "$(backpressure_state_file)")"
  fi
  if [ -f "$(planning_state_file)" ]; then
    echo "Planning: $(planning_summary "$(planning_state_file)")"
  fi
  if [ -f "$LOOP_STATE_FILE" ]; then
    echo "Loop:"
    cat "$LOOP_STATE_FILE"
  else
    echo "Loop: missing loop.txt"
  fi
  echo ""
  if [ -f "$STATE_DIR/prd.json" ]; then
    echo "PRD:"
    if command -v jq >/dev/null 2>&1; then
      if ! jq '(.userStories // [])[] | {id, passes, priority, title}' "$STATE_DIR/prd.json" 2>/dev/null; then
        cat "$STATE_DIR/prd.json"
      fi
    else
      cat "$STATE_DIR/prd.json"
    fi
  else
    echo "PRD: missing prd.json"
  fi
}

send_notification() {
  local title="$1"
  local message="$2"
  local notify_file="$HOME/.ralph/notify-config"
  if [ ! -f "$notify_file" ]; then
    return 0
  fi
  local topic_line=""
  local url_line=""
  local topic=""
  local url=""
  topic_line="$(grep -E '^NTFY_TOPIC=' "$notify_file" | tail -n1 || true)"
  url_line="$(grep -E '^NTFY_URL=' "$notify_file" | tail -n1 || true)"
  topic="${topic_line#NTFY_TOPIC=}"
  url="${url_line#NTFY_URL=}"
  topic="${topic%\"}"
  topic="${topic#\"}"
  url="${url%\"}"
  url="${url#\"}"
  if [ -n "$topic" ]; then
    if [ -z "$url" ]; then
      url="https://ntfy.sh"
    fi
    curl -s -d "$message" "$url/$topic" >/dev/null 2>&1 || true
  fi
}

compute_output_hash() {
  local content="$1"
  if [ -z "$content" ]; then
    echo ""
    return 0
  fi
  local trimmed
  trimmed="$(printf "%s" "$content" | tail -n 20)"
  hash_path "$trimmed"
}

get_current_task_id() {
  local task_file="$STATE_DIR/current-task.json"
  if ! command -v jq >/dev/null 2>&1; then
    echo ""
    return 0
  fi
  if [ ! -f "$task_file" ]; then
    echo ""
    return 0
  fi
  jq -r '.id // empty' "$task_file" 2>/dev/null || echo ""
}

verify_completion() {
  local prd_file="$STATE_DIR/prd.json"
  if ! command -v jq >/dev/null 2>&1; then
    return 0
  fi
  if [ ! -f "$prd_file" ]; then
    return 0
  fi
  local remaining
  remaining="$(jq '[(.userStories // [])[] | select(.passes == false)] | length' "$prd_file" 2>/dev/null || echo "0")"
  [ "$remaining" -eq 0 ]
}
