#!/bin/bash
set -euo pipefail

THRESHOLD_MINUTES="${RALPH_E2B_REAPER_THRESHOLD_MINUTES:-15}"
STATE_ROOT="${RALPH_STATE_DIR:-$HOME/.ralph/state}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RALPH_E2B_BIN="${RALPH_E2B_BIN:-$SCRIPT_DIR/../bin/ralph-e2b}"

usage() {
  cat <<'EOF'
Usage:
  e2b-reaper.sh [--threshold-minutes N] [--state-root PATH]

Options:
  --threshold-minutes N  Kill running sandboxes older than N minutes (default: 15)
  --state-root PATH      Ralph state root containing .e2b-sandbox-id lockfiles
  -h, --help             Show help
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --threshold-minutes)
      THRESHOLD_MINUTES="${2:-}"
      shift 2
      ;;
    --state-root)
      STATE_ROOT="${2:-}"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown arg: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

case "$THRESHOLD_MINUTES" in
  ''|*[!0-9]*)
    echo "Invalid --threshold-minutes value: $THRESHOLD_MINUTES" >&2
    exit 1
    ;;
esac

if [ ! -x "$RALPH_E2B_BIN" ]; then
  echo "ralph-e2b helper not found at $RALPH_E2B_BIN" >&2
  exit 1
fi

if [ -z "${E2B_API_KEY:-}" ]; then
  echo "E2B_API_KEY not set" >&2
  exit 1
fi

if ! command -v node >/dev/null 2>&1; then
  echo "node not found; required for sandbox list parsing" >&2
  exit 1
fi

now_epoch="$(date +%s)"
threshold_secs=$((THRESHOLD_MINUTES * 60))
list_json_file="$(mktemp "/tmp/ralph-e2b-list.XXXXXX")"
manifest_file="$(mktemp "/tmp/ralph-e2b-manifest.XXXXXX")"
lock_ids_file="$(mktemp "/tmp/ralph-e2b-lockids.XXXXXX")"
trap 'rm -f "$list_json_file" "$manifest_file" "$lock_ids_file"' EXIT

"$RALPH_E2B_BIN" list > "$list_json_file"

node - "$list_json_file" > "$manifest_file" <<'EOF'
const fs = require("fs");
const inputPath = process.argv[2];
const items = JSON.parse(fs.readFileSync(inputPath, "utf8"));
for (const item of items) {
  const startedAt = item.startedAt ? Math.floor(new Date(item.startedAt).getTime() / 1000) : 0;
  process.stdout.write(`${item.sandboxId}\t${startedAt}\t${item.state || ""}\n`);
}
EOF

if [ -d "$STATE_ROOT" ]; then
  while IFS= read -r lockfile; do
    [ -n "$lockfile" ] || continue
    sandbox_id="$(tr -d '[:space:]' < "$lockfile")"
    [ -n "$sandbox_id" ] || continue
    printf "%s\n" "$sandbox_id" >> "$lock_ids_file"
  done < <(find "$STATE_ROOT" -type f -name .e2b-sandbox-id 2>/dev/null)
fi

should_reap() {
  local started_epoch="$1"
  [ "$started_epoch" -gt 0 ] || return 1
  [ $((now_epoch - started_epoch)) -ge "$threshold_secs" ]
}

kill_sandbox() {
  local sandbox_id="$1"
  echo "Reaping stale E2B sandbox: $sandbox_id" >&2
  "$RALPH_E2B_BIN" kill "$sandbox_id" >/dev/null
}

while IFS=$'\t' read -r sandbox_id started_epoch state; do
  [ -n "$sandbox_id" ] || continue
  [ "$state" = "running" ] || continue
  if grep -Fxq "$sandbox_id" "$lock_ids_file" 2>/dev/null; then
    if should_reap "$started_epoch"; then
      kill_sandbox "$sandbox_id"
    fi
    continue
  fi
  if should_reap "$started_epoch"; then
    kill_sandbox "$sandbox_id"
  fi
done < "$manifest_file"
