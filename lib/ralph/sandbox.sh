e2b_repo_ignore_names() {
  cat <<'EOF'
.git
node_modules
.venv
venv
__pycache__
.pytest_cache
.mypy_cache
.ruff_cache
.tox
dist
build
coverage
.next
target
.turbo
.cache
.codex
.claude
EOF
}

e2b_repo_ignore_regex() {
  printf '(^|/)(%s)(/|$)' "$(e2b_repo_ignore_names | paste -sd'|' -)"
}

e2b_path_ignored() {
  local path="$1"
  local regex
  regex="$(e2b_repo_ignore_regex)"
  [[ "$path" =~ $regex ]]
}

docker_run_agent() {
  local prompt_file="$1"
  local agent_cmd="$2"
  local interactive="${3:-0}"
  shift 3
  local -a cmd_prefix=("$@")
  local container_home="/tmp"

  local -a docker_args=(
    run --rm
    --network host
    --user "$(id -u):$(id -g)"
    -e "HOME=$container_home"
    -w /workspace
    -v "$REPO_PATH:/workspace"
    -v "$STATE_DIR:/state"
    -v "$OVERLAY_DIR:/ralph/overlay:ro"
  )

  local key_var
  while IFS= read -r key_var; do
    if [ -n "${!key_var:-}" ]; then
      docker_args+=(-e "$key_var=${!key_var}")
    fi
  done < <(agent_env_vars)

  if [[ "$agent_cmd" == *claude* ]] && [ -d "$HOME/.claude" ]; then
    docker_args+=(-v "$HOME/.claude:$container_home/.claude:ro")
  fi
  if [[ "$agent_cmd" == *codex* ]] && [ -d "$HOME/.codex" ]; then
    docker_args+=(-v "$HOME/.codex:$container_home/.codex:ro")
  fi
  if [ -f "$HOME/.gitconfig" ]; then
    docker_args+=(-v "$HOME/.gitconfig:$container_home/.gitconfig:ro")
  fi
  if [ -d "$HOME/.ssh" ]; then
    docker_args+=(-v "$HOME/.ssh:$container_home/.ssh:ro")
  fi
  if [ -n "$RALPH_QUIET_BIN" ]; then
    docker_args+=(-v "$RALPH_QUIET_BIN:/usr/local/bin/ralph-quiet:ro")
  fi

  local git_file="$REPO_PATH/.git"
  if [ -f "$git_file" ]; then
    local gitdir
    gitdir="$(git -C "$REPO_PATH" rev-parse --git-dir 2>/dev/null || true)"
    if [ -n "$gitdir" ]; then
      if [[ "$gitdir" != /* ]]; then
        gitdir="$(cd "$REPO_PATH" && cd "$gitdir" && pwd)"
      fi
      local common_dir
      common_dir="$(git -C "$REPO_PATH" rev-parse --git-common-dir 2>/dev/null || true)"
      if [ -n "$common_dir" ]; then
        if [[ "$common_dir" != /* ]]; then
          common_dir="$(cd "$REPO_PATH" && cd "$common_dir" && pwd)"
        fi
        docker_args+=(-v "$common_dir:$common_dir:ro")
      fi
      docker_args+=(-v "$gitdir:$gitdir")
    fi
  fi

  docker_args+=("$SANDBOX_IMAGE")

  if [ "$interactive" -eq 1 ]; then
    docker_args=("${docker_args[@]:0:2}" -it "${docker_args[@]:2}")
    ${cmd_prefix[@]+"${cmd_prefix[@]}"} docker "${docker_args[@]}" bash -c "$agent_cmd \"\$(cat /ralph/overlay/$(basename "$prompt_file"))\""
  else
    ${cmd_prefix[@]+"${cmd_prefix[@]}"} docker "${docker_args[@]}" bash -c "$agent_cmd" < "$prompt_file"
  fi
}

e2b_ensure_sandbox() {
  if [ -n "$E2B_SANDBOX_ID" ]; then
    return 0
  fi

  echo "Creating E2B sandbox..." >&2
  E2B_SANDBOX_ID="$("$RALPH_E2B_BIN" create --timeout 300000)"
  if [ -z "$E2B_SANDBOX_ID" ]; then
    echo "Failed to create E2B sandbox" >&2
    return 1
  fi
  printf "%s\n" "$E2B_SANDBOX_ID" > "$E2B_SANDBOX_LOCKFILE"
  echo "E2B sandbox created: $E2B_SANDBOX_ID" >&2

  E2B_HOME="$("$RALPH_E2B_BIN" run "$E2B_SANDBOX_ID" 'echo $HOME' 2>/dev/null)"
  E2B_HOME="${E2B_HOME%%$'\n'*}"
  E2B_HOME="${E2B_HOME%%$'\r'*}"
  echo "E2B HOME: $E2B_HOME" >&2

  local agent_install_cmd=""
  if [[ "$AFK_CMD_STR" == *codex* ]] || [[ "$HTL_CMD_STR" == *codex* ]]; then
    agent_install_cmd="npm install -g @openai/codex 2>&1 | tail -1"
  elif [[ "$AFK_CMD_STR" == *claude* ]] || [[ "$HTL_CMD_STR" == *claude* ]]; then
    agent_install_cmd="npm install -g @anthropic-ai/claude-code 2>&1 | tail -1"
  elif [[ "$AFK_CMD_STR" == *pi* ]] || [[ "$HTL_CMD_STR" == *pi* ]]; then
    agent_install_cmd="npm install -g @mariozechner/pi-coding-agent 2>&1 | tail -1"
  fi
  if [ -n "$agent_install_cmd" ]; then
    echo "Installing agent CLI in sandbox..." >&2
    "$RALPH_E2B_BIN" run "$E2B_SANDBOX_ID" "$agent_install_cmd" --timeout 120000 >&2 2>&1 || true
  fi

  if [[ "$AFK_CMD_STR" == *codex* ]] || [[ "$HTL_CMD_STR" == *codex* ]]; then
    if [ -f "$HOME/.codex/auth.json" ]; then
      echo "Uploading Codex auth to sandbox..." >&2
      "$RALPH_E2B_BIN" run "$E2B_SANDBOX_ID" "mkdir -p $E2B_HOME/.codex" >/dev/null 2>&1
      "$RALPH_E2B_BIN" upload "$E2B_SANDBOX_ID" "$HOME/.codex/auth.json" "$E2B_HOME/.codex/auth.json" >/dev/null 2>&1
      if [ -n "${RALPH_CODEX_SANDBOX_CONFIG:-}" ] && [ -f "$RALPH_CODEX_SANDBOX_CONFIG" ]; then
        echo "Uploading Codex sandbox config (MCP)..." >&2
        "$RALPH_E2B_BIN" upload "$E2B_SANDBOX_ID" "$RALPH_CODEX_SANDBOX_CONFIG" "$E2B_HOME/.codex/config.toml" >/dev/null 2>&1
      fi
    else
      echo "Warning: ~/.codex/auth.json not found — codex may fail to auth in sandbox" >&2
    fi
  elif [[ "$AFK_CMD_STR" == *claude* ]] || [[ "$HTL_CMD_STR" == *claude* ]]; then
    if [ -z "${ANTHROPIC_API_KEY:-}" ]; then
      echo "Warning: ANTHROPIC_API_KEY not set — Claude Code in E2B requires an API key." >&2
      echo "  Claude's OAuth tokens live in the host keychain and can't be forwarded to E2B." >&2
      echo "  Set ANTHROPIC_API_KEY or use Codex/Pi for E2B sandboxes." >&2
    else
      echo "Claude E2B auth: using ANTHROPIC_API_KEY from environment with --bare mode." >&2
    fi
  elif [[ "$AFK_CMD_STR" == *pi* ]] || [[ "$HTL_CMD_STR" == *pi* ]]; then
    echo "Pi sandbox auth uses forwarded environment variables." >&2
  fi

  if [ -n "${RALPH_QUIET_BIN:-}" ] && [ -f "$RALPH_QUIET_BIN" ]; then
    "$RALPH_E2B_BIN" upload "$E2B_SANDBOX_ID" "$RALPH_QUIET_BIN" "$E2B_HOME/bin/ralph-quiet" >/dev/null 2>&1
    "$RALPH_E2B_BIN" run "$E2B_SANDBOX_ID" "chmod +x $E2B_HOME/bin/ralph-quiet && echo 'export PATH=$E2B_HOME/bin:\$PATH' >> $E2B_HOME/.bashrc" >/dev/null 2>&1
  fi

  echo "Uploading repo to sandbox..." >&2
  RALPH_E2B_EXCLUDE_NAMES="$(e2b_repo_ignore_names | paste -sd: -)"
  export RALPH_E2B_EXCLUDE_NAMES
  "$RALPH_E2B_BIN" upload "$E2B_SANDBOX_ID" "$REPO_PATH" "$E2B_HOME/workspace" >/dev/null 2>&1

  "$RALPH_E2B_BIN" run "$E2B_SANDBOX_ID" "cd $E2B_HOME/workspace && git init && git add -A && git commit -m 'ralph-baseline' --allow-empty 2>&1" >/dev/null 2>&1 || true
}

e2b_state_files() {
  printf '%s\n' AGENTS.md prd.json progress.txt guardrails.md current-task.json IMPLEMENTATION_PLAN.md backpressure.json planning.json
}

e2b_collect_repo_changes() {
  "$RALPH_E2B_BIN" run "$E2B_SANDBOX_ID" "cd $E2B_HOME/workspace && git diff --name-status --find-renames ralph-pre-iteration" 2>/dev/null | \
    awk '
      NF == 0 { next }
      {
        status = $1
        if ($2 ~ /^(AGENTS\.md|prd\.json|progress\.txt|guardrails\.md|current-task\.json|IMPLEMENTATION_PLAN\.md|backpressure\.json|planning\.json|CLAUDE\.md)$/) next
        if (status ~ /^R/ || status ~ /^C/) {
          if ($3 ~ /^(AGENTS\.md|prd\.json|progress\.txt|guardrails\.md|current-task\.json|IMPLEMENTATION_PLAN\.md|backpressure\.json|planning\.json|CLAUDE\.md)$/) next
        }
        print
      }
    ' | while IFS= read -r line; do
      local path_a path_b
      path_a="$(printf "%s" "$line" | awk '{print $2}')"
      path_b="$(printf "%s" "$line" | awk '{print $3}')"
      if { [ -n "$path_a" ] && e2b_path_ignored "$path_a"; } || { [ -n "$path_b" ] && e2b_path_ignored "$path_b"; }; then
        continue
      fi
      printf "%s\n" "$line"
    done
}

e2b_verify_file_sync() {
  local remote_path="$1"
  local local_path="$2"
  local label="$3"
  local tmp_file
  tmp_file="$(mktemp "/tmp/ralph-e2b-verify.XXXXXX")"
  if "$RALPH_E2B_BIN" download "$E2B_SANDBOX_ID" "$remote_path" "$tmp_file" >/dev/null 2>&1; then
    if [ ! -f "$local_path" ]; then
      echo "SYNC VERIFY WARN: missing local file for $label: $local_path" >&2
      rm -f "$tmp_file"
      return 0
    fi
    local remote_sum local_sum
    remote_sum="$(checksum_file "$tmp_file" || true)"
    local_sum="$(checksum_file "$local_path" || true)"
    if [ -n "$remote_sum" ] && [ -n "$local_sum" ] && [ "$remote_sum" != "$local_sum" ]; then
      echo "SYNC VERIFY WARN: checksum mismatch for $label: $local_path" >&2
    fi
  else
    if [ -e "$local_path" ]; then
      echo "SYNC VERIFY WARN: remote file missing but local exists for $label: $local_path" >&2
    fi
  fi
  rm -f "$tmp_file"
}

e2b_verify_synced_paths() {
  if [ "$SYNC_VERIFY" -ne 1 ]; then
    return 0
  fi
  echo "SYNC VERIFY: checking E2B state files and repo changes..." >&2

  local f
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    e2b_verify_file_sync "$E2B_HOME/workspace/$f" "$STATE_DIR/$f" "state:$f"
  done < <(e2b_state_files)

  local manifest="${1:-}"
  if [ -z "$manifest" ] || [ ! -f "$manifest" ]; then
    return 0
  fi

  local status old_path new_path
  while IFS=$'\t' read -r status old_path new_path; do
    [ -n "$status" ] || continue
    if [[ "$status" == D* ]]; then
      if [ -e "$OVERLAY_DIR/project/$old_path" ]; then
        echo "SYNC VERIFY WARN: deleted file still exists locally: $OVERLAY_DIR/project/$old_path" >&2
      fi
      continue
    fi
    if [[ "$status" == R* ]]; then
      if [ -e "$OVERLAY_DIR/project/$old_path" ]; then
        echo "SYNC VERIFY WARN: renamed-away path still exists locally: $OVERLAY_DIR/project/$old_path" >&2
      fi
      e2b_verify_file_sync "$E2B_HOME/workspace/$new_path" "$OVERLAY_DIR/project/$new_path" "repo:$new_path"
      continue
    fi
    e2b_verify_file_sync "$E2B_HOME/workspace/$old_path" "$OVERLAY_DIR/project/$old_path" "repo:$old_path"
  done < "$manifest"
}

e2b_sync_state_up() {
  local f
  while IFS= read -r f; do
    if [ -f "$STATE_DIR/$f" ]; then
      "$RALPH_E2B_BIN" upload "$E2B_SANDBOX_ID" "$STATE_DIR/$f" "$E2B_HOME/workspace/$f" >/dev/null 2>&1 || true
    fi
  done < <(e2b_state_files)
}

e2b_sync_state_down() {
  local f
  while IFS= read -r f; do
    if ! "$RALPH_E2B_BIN" download "$E2B_SANDBOX_ID" "$E2B_HOME/workspace/$f" "$STATE_DIR/$f" >/dev/null 2>&1; then
      echo "Warning: failed to download state file from sandbox: $f" >&2
    fi
  done < <(e2b_state_files)
}

e2b_apply_repo_changes_from_workspace() {
  local source_dir="$1"
  local manifest="$2"
  local target_dir="${OVERLAY_DIR}/project"
  local copy_list
  copy_list="$(mktemp "/tmp/ralph-e2b-copylist.XXXXXX")"
  : > "$copy_list"

  local status old_path new_path copy_target
  while IFS=$'\t' read -r status old_path new_path; do
    [ -n "$status" ] || continue
    if [[ "$status" == D* ]]; then
      rm -rf "$target_dir/$old_path"
      continue
    fi
    if [[ "$status" == R* ]]; then
      rm -rf "$target_dir/$old_path"
      copy_target="$new_path"
    else
      copy_target="$old_path"
    fi
    [ -n "$copy_target" ] || continue
    printf "%s\n" "$copy_target" >> "$copy_list"
  done < "$manifest"

  if [ -s "$copy_list" ]; then
    if command -v rsync >/dev/null 2>&1; then
      echo "Repo sync fallback: full workspace download + rsync changed paths." >&2
      rsync -a --files-from="$copy_list" "$source_dir"/ "$target_dir"/
    else
      local rel_path
      echo "Repo sync fallback: full workspace download + per-file copy (rsync unavailable)." >&2
      while IFS= read -r rel_path; do
        [ -n "$rel_path" ] || continue
        mkdir -p "$(dirname "$target_dir/$rel_path")"
        cp -R "$source_dir/$rel_path" "$target_dir/$rel_path"
      done < "$copy_list"
    fi
  fi

  rm -f "$copy_list"
}

e2b_download_repo_changes_individually() {
  local manifest="$1"
  local target_dir="${OVERLAY_DIR}/project"
  local status old_path new_path remote_path local_path

  echo "Repo sync fallback: individual E2B file downloads." >&2

  while IFS=$'\t' read -r status old_path new_path; do
    [ -n "$status" ] || continue
    if [[ "$status" == D* ]]; then
      rm -rf "$target_dir/$old_path"
      continue
    fi
    if [[ "$status" == R* ]]; then
      rm -rf "$target_dir/$old_path"
      remote_path="$new_path"
      local_path="$target_dir/$new_path"
    else
      remote_path="$old_path"
      local_path="$target_dir/$old_path"
    fi
    mkdir -p "$(dirname "$local_path")"
    if ! "$RALPH_E2B_BIN" download "$E2B_SANDBOX_ID" "$E2B_HOME/workspace/$remote_path" "$local_path" >/dev/null 2>&1; then
      echo "Warning: failed to download changed repo path from sandbox: $remote_path" >&2
    fi
  done < "$manifest"
}

e2b_sync_repo_down_fallback() {
  local manifest="$1"
  local workspace_tmp
  workspace_tmp="$(mktemp -d "/tmp/ralph-e2b-workspace.XXXXXX")"
  if "$RALPH_E2B_BIN" download "$E2B_SANDBOX_ID" "$E2B_HOME/workspace" "$workspace_tmp" >/dev/null 2>&1; then
    e2b_apply_repo_changes_from_workspace "$workspace_tmp" "$manifest"
  else
    echo "Warning: full workspace download failed during repo sync fallback." >&2
    e2b_download_repo_changes_individually "$manifest"
  fi
  rm -rf "$workspace_tmp"
}

e2b_sync_repo_down() {
  local patch_file="/tmp/ralph-e2b-patch-$$.diff"
  local target_dir="${OVERLAY_DIR}/project"
  local manifest_file
  manifest_file="$(mktemp "/tmp/ralph-e2b-manifest.XXXXXX")"

  "$RALPH_E2B_BIN" run "$E2B_SANDBOX_ID" "cd $E2B_HOME/workspace && git add -A 2>/dev/null" >/dev/null 2>&1 || true
  e2b_collect_repo_changes > "$manifest_file"

  local raw_diff
  raw_diff="$("$RALPH_E2B_BIN" run "$E2B_SANDBOX_ID" "cd $E2B_HOME/workspace && git diff ralph-pre-iteration" 2>/dev/null)" || true

  local patch_content=""
  if [ -n "$raw_diff" ]; then
    patch_content=$(echo "$raw_diff" | awk '
      /^diff --git/ {
        skip = 0
        if ($0 ~ /AGENTS\.md|prd\.json|progress\.txt|guardrails\.md|current-task\.json|IMPLEMENTATION_PLAN\.md|backpressure\.json|planning\.json|CLAUDE\.md/) skip = 1
      }
      !skip { print }
    ')
  fi

  if [ -s "$manifest_file" ] && [ -n "$patch_content" ]; then
    echo "$patch_content" > "$patch_file"
    echo "Applying $(echo "$patch_content" | grep -c '^diff ') file change(s) from sandbox..." >&2
    if ! (cd "$target_dir" && git apply --allow-empty "$patch_file" >/dev/null 2>&1); then
      echo "Warning: git apply failed; using robust repo sync fallback." >&2
      e2b_sync_repo_down_fallback "$manifest_file"
    fi
    rm -f "$patch_file"
  elif [ -s "$manifest_file" ]; then
    echo "Patch sync unavailable; using robust repo sync fallback." >&2
    e2b_sync_repo_down_fallback "$manifest_file"
  else
    echo "No repo changes from sandbox." >&2
  fi

  e2b_verify_synced_paths "$manifest_file"
  rm -f "$manifest_file"
}

e2b_run_agent() {
  local prompt_file="$1"
  local agent_cmd="$2"
  local interactive="${3:-0}"
  shift 3
  local -a cmd_prefix=("$@")

  e2b_ensure_sandbox
  e2b_sync_state_up

  local env_exports="export PATH=$E2B_HOME/bin:\$PATH"
  local key_var
  while IFS= read -r key_var; do
    if [ -n "${!key_var:-}" ]; then
      env_exports="$env_exports && export $key_var='${!key_var}'"
    fi
  done < <(agent_env_vars)

  local sandbox_prompt="/tmp/ralph-prompt-$$.md"
  sed \
    -e "s|/workspace|$E2B_HOME/workspace|g" \
    -e "s|/state/|$E2B_HOME/workspace/|g" \
    -e "s|/state|$E2B_HOME/workspace|g" \
    -e "s|$REPO_PATH|$E2B_HOME/workspace|g" \
    -e "s|$STATE_DIR|$E2B_HOME/workspace|g" \
    -e "s|$OVERLAY_DIR/project|$E2B_HOME/workspace|g" \
    -e "s|$OVERLAY_DIR|$E2B_HOME/workspace|g" \
    "$prompt_file" > "$sandbox_prompt"

  "$RALPH_E2B_BIN" upload "$E2B_SANDBOX_ID" "$sandbox_prompt" "/tmp/ralph-prompt.md" >/dev/null 2>&1
  "$RALPH_E2B_BIN" run "$E2B_SANDBOX_ID" "cd $E2B_HOME/workspace && git add -A && git commit -m 'pre-iteration' --allow-empty 2>&1 && git tag -f ralph-pre-iteration 2>&1" >/dev/null 2>&1 || true

  local timeout_ms="${RALPH_ITERATION_TIMEOUT:-600}"
  timeout_ms=$((timeout_ms * 1000))

  if [[ "$agent_cmd" == *claude* ]] && [[ "$agent_cmd" != *--bare* ]]; then
    agent_cmd="$agent_cmd --bare"
  fi

  local full_cmd="$env_exports && cd $E2B_HOME/workspace && $agent_cmd < /tmp/ralph-prompt.md"
  ${cmd_prefix[@]+"${cmd_prefix[@]}"} "$RALPH_E2B_BIN" run "$E2B_SANDBOX_ID" "$full_cmd" --timeout "$timeout_ms"
  local exit_code=$?

  e2b_sync_state_down
  e2b_sync_repo_down

  rm -f "$sandbox_prompt"
  return $exit_code
}

e2b_cleanup() {
  if [ -n "$E2B_SANDBOX_ID" ]; then
    echo "Cleaning up E2B sandbox: $E2B_SANDBOX_ID" >&2
    "$RALPH_E2B_BIN" kill "$E2B_SANDBOX_ID" >/dev/null 2>&1 || true
    E2B_SANDBOX_ID=""
  fi
  rm -f "$E2B_SANDBOX_LOCKFILE"
}

sandbox_run_agent() {
  if [ "$SANDBOX_BACKEND" = "e2b" ]; then
    e2b_run_agent "$@"
  else
    docker_run_agent "$@"
  fi
}
