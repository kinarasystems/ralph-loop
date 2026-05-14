replace_backpressure_line() {
  local file="$1"
  local label="$2"
  local value="$3"
  awk -v label="$label" -v repl="$value" '
    {
      if ($0 ~ "^- " label ": ") { sub("^- " label ": .*", "- " label ": " repl) }
      print
    }
  ' "$file" > "$file.tmp" && mv "$file.tmp" "$file"
}

clear_backpressure_placeholder() {
  local file="$1"
  local label="$2"
  awk -v label="$label" '
    {
      if ($0 ~ "^- " label ": ") { sub("^- " label ": .*", "- " label ": # n/a") }
      print
    }
  ' "$file" > "$file.tmp" && mv "$file.tmp" "$file"
}

backpressure_state_file() {
  printf "%s\n" "$STATE_DIR/backpressure.json"
}

backpressure_categories() {
  printf '%s\n' typecheck tests lint build
}

backpressure_label_for_key() {
  case "$1" in
    typecheck) echo "Typecheck" ;;
    tests) echo "Tests" ;;
    lint) echo "Lint" ;;
    build) echo "Build" ;;
    *) echo "$1" ;;
  esac
}

write_default_backpressure_state() {
  local file="$1"
  cat > "$file" <<'EOF'
{
  "typecheck": {
    "mode": "unset",
    "command": ""
  },
  "tests": {
    "mode": "unset",
    "command": ""
  },
  "lint": {
    "mode": "unset",
    "command": ""
  },
  "build": {
    "mode": "unset",
    "command": ""
  }
}
EOF
}

backpressure_set_entry() {
  local file="$1"
  local key="$2"
  local mode="$3"
  local command="${4:-}"
  python3 - "$file" "$key" "$mode" "$command" <<'PY'
import json, sys
path, key, mode, command = sys.argv[1:5]
with open(path, "r", encoding="utf-8") as fh:
    data = json.load(fh)
data.setdefault(key, {})
data[key]["mode"] = mode
data[key]["command"] = command if mode == "configured" else ""
with open(path, "w", encoding="utf-8") as fh:
    json.dump(data, fh, indent=2)
    fh.write("\n")
PY
}

backpressure_get_entry() {
  local file="$1"
  local key="$2"
  python3 - "$file" "$key" <<'PY'
import json, sys
path, key = sys.argv[1:3]
with open(path, "r", encoding="utf-8") as fh:
    data = json.load(fh)
entry = data.get(key) or {}
mode = entry.get("mode", "unset")
command = entry.get("command", "")
print(f"{mode}\t{command}")
PY
}

backpressure_overall_status() {
  local file="$1"
  python3 - "$file" <<'PY'
import json, sys
path = sys.argv[1]
with open(path, "r", encoding="utf-8") as fh:
    data = json.load(fh)
modes = [((data.get(k) or {}).get("mode") or "unset") for k in ("typecheck", "tests", "lint", "build")]
configured = modes.count("configured")
disabled = modes.count("disabled")
unset = modes.count("unset")
if configured == 0 and disabled == 0:
    print("unset")
elif unset == 0 and configured > 0:
    print("configured")
elif unset == 0 and configured == 0 and disabled > 0:
    print("disabled")
else:
    print("partial")
PY
}

backpressure_summary() {
  local file="$1"
  python3 - "$file" <<'PY'
import json, sys
path = sys.argv[1]
with open(path, "r", encoding="utf-8") as fh:
    data = json.load(fh)
parts = []
for key in ("typecheck", "tests", "lint", "build"):
    entry = data.get(key) or {}
    mode = entry.get("mode", "unset")
    command = entry.get("command", "")
    if mode == "configured" and command:
        value = command
    elif mode == "disabled":
        value = "n/a"
    else:
        value = "unset"
    parts.append(f"{key}={value}")
print(", ".join(parts))
PY
}

render_backpressure_into_agents() {
  local agents_file="$1"
  local state_file="$2"
  local key label mode command
  while IFS= read -r key; do
    label="$(backpressure_label_for_key "$key")"
    IFS=$'\t' read -r mode command <<<"$(backpressure_get_entry "$state_file" "$key")"
    case "$mode" in
      configured)
        replace_backpressure_line "$agents_file" "$label" "$command"
        ;;
      disabled)
        clear_backpressure_placeholder "$agents_file" "$label"
        ;;
      *)
        replace_backpressure_line "$agents_file" "$label" "<set>"
        ;;
    esac
  done < <(backpressure_categories)
}

migrate_backpressure_state_from_agents() {
  local agents_file="$1"
  local state_file="$2"
  write_default_backpressure_state "$state_file"
  local key label line value trimmed
  while IFS= read -r key; do
    label="$(backpressure_label_for_key "$key")"
    line="$(grep -E "^- ${label}:" "$agents_file" 2>/dev/null | head -n 1 || true)"
    if [[ "$line" == *"<set>"* ]] || [ -z "$line" ]; then
      backpressure_set_entry "$state_file" "$key" "unset"
      continue
    fi
    value="${line#*- ${label}: }"
    trimmed="${value#"${value%%[![:space:]]*}"}"
    if [[ "$trimmed" == \#*n/a* ]] || [[ "$trimmed" == \#*N/A* ]]; then
      backpressure_set_entry "$state_file" "$key" "disabled"
    else
      backpressure_set_entry "$state_file" "$key" "configured" "$value"
    fi
  done < <(backpressure_categories)
}

ensure_backpressure_state() {
  local agents_file="${1:-$STATE_DIR/AGENTS.md}"
  local state_file
  state_file="$(backpressure_state_file)"
  if [ ! -f "$state_file" ]; then
    if [ -f "$agents_file" ]; then
      migrate_backpressure_state_from_agents "$agents_file" "$state_file"
    else
      write_default_backpressure_state "$state_file"
    fi
  fi
  if [ -f "$agents_file" ]; then
    render_backpressure_into_agents "$agents_file" "$state_file"
  fi
}

detect_pkg_manager() {
  if [ -f "$REPO_PATH/pnpm-lock.yaml" ]; then
    echo "pnpm"
  elif [ -f "$REPO_PATH/yarn.lock" ]; then
    echo "yarn"
  elif [ -f "$REPO_PATH/bun.lockb" ]; then
    echo "bun"
  elif [ -f "$REPO_PATH/package.json" ]; then
    echo "npm"
  else
    echo ""
  fi
}

suggest_command() {
  local pkg="$1"
  local kind="$2"
  case "$pkg:$kind" in
    npm:typecheck) echo "npm run typecheck" ;;
    npm:test) echo "npm test" ;;
    npm:lint) echo "npm run lint" ;;
    npm:build) echo "npm run build" ;;
    pnpm:typecheck) echo "pnpm run typecheck" ;;
    pnpm:test) echo "pnpm test" ;;
    pnpm:lint) echo "pnpm run lint" ;;
    pnpm:build) echo "pnpm run build" ;;
    yarn:typecheck) echo "yarn run typecheck" ;;
    yarn:test) echo "yarn test" ;;
    yarn:lint) echo "yarn run lint" ;;
    yarn:build) echo "yarn run build" ;;
    bun:typecheck) echo "bun run typecheck" ;;
    bun:test) echo "bun test" ;;
    bun:lint) echo "bun run lint" ;;
    bun:build) echo "bun run build" ;;
    *)
      echo ""
      ;;
  esac
}

set_default_if_empty() {
  local var_name="$1"
  local value="$2"
  if [ -z "$value" ]; then
    return 0
  fi
  if [ -z "${!var_name}" ]; then
    printf -v "$var_name" "%s" "$value"
  fi
}

package_json_has_script() {
  local script="$1"
  if [ ! -f "$REPO_PATH/package.json" ]; then
    return 1
  fi
  if command -v node >/dev/null 2>&1; then
    node -e "const p=require('$REPO_PATH/package.json'); process.exit(p.scripts && p.scripts['$script'] ? 0 : 1)" >/dev/null 2>&1
    return $?
  fi
  if command -v python3 >/dev/null 2>&1; then
    python3 - "$REPO_PATH/package.json" "$script" <<'PY' >/dev/null 2>&1
import json, sys
path = sys.argv[1]
script = sys.argv[2]
with open(path, "r", encoding="utf-8") as f:
    data = json.load(f)
sys.exit(0 if data.get("scripts", {}).get(script) else 1)
PY
    return $?
  fi
  grep -q "\"$script\"" "$REPO_PATH/package.json"
}

file_contains_any() {
  local pattern="$1"
  shift
  if command -v rg >/dev/null 2>&1; then
    rg -q "$pattern" "$@" 2>/dev/null
    return $?
  fi
  grep -q "$pattern" "$@" 2>/dev/null
}

detect_backpressure_defaults() {
  TYPECHECK_DEFAULT=""
  TEST_DEFAULT=""
  LINT_DEFAULT=""
  BUILD_DEFAULT=""

  local preset="${RALPH_BACKPRESSURE_PRESET:-auto}"
  local detected="auto"

  if [ "$preset" = "auto" ]; then
    if [ -f "$REPO_PATH/package.json" ]; then
      detected="ts"
    elif [ -f "$REPO_PATH/Cargo.toml" ]; then
      detected="rust"
    elif [ -f "$REPO_PATH/pyproject.toml" ] || [ -f "$REPO_PATH/requirements.txt" ]; then
      detected="python"
    fi
  else
    detected="$preset"
  fi

  if [ "$detected" = "ts" ] || [ -f "$REPO_PATH/package.json" ]; then
    local pkg
    pkg="$(detect_pkg_manager)"
    if package_json_has_script "typecheck"; then
      set_default_if_empty TYPECHECK_DEFAULT "$(suggest_command "$pkg" "typecheck")"
    fi
    if package_json_has_script "test"; then
      set_default_if_empty TEST_DEFAULT "$(suggest_command "$pkg" "test")"
    fi
    if package_json_has_script "lint"; then
      set_default_if_empty LINT_DEFAULT "$(suggest_command "$pkg" "lint")"
    fi
    if package_json_has_script "build"; then
      set_default_if_empty BUILD_DEFAULT "$(suggest_command "$pkg" "build")"
    fi

    if [ -z "$TYPECHECK_DEFAULT" ] && [ -f "$REPO_PATH/tsconfig.json" ]; then
      set_default_if_empty TYPECHECK_DEFAULT "npx tsc --noEmit"
    fi
    if [ -z "$TEST_DEFAULT" ] && ( [ -f "$REPO_PATH/vitest.config.ts" ] || [ -f "$REPO_PATH/vitest.config.js" ] ); then
      set_default_if_empty TEST_DEFAULT "npx vitest --coverage"
    fi
    if [ -z "$LINT_DEFAULT" ] && ( [ -f "$REPO_PATH/.eslintrc" ] || [ -f "$REPO_PATH/.eslintrc.json" ] || [ -f "$REPO_PATH/.eslintrc.cjs" ] ); then
      set_default_if_empty LINT_DEFAULT "npx eslint . --max-warnings=0"
    fi
    if [ -z "$BUILD_DEFAULT" ] && [ -f "$REPO_PATH/package.json" ]; then
      set_default_if_empty BUILD_DEFAULT "npm run build"
    fi
  fi

  if [ "$detected" = "rust" ] || [ -f "$REPO_PATH/Cargo.toml" ]; then
    set_default_if_empty TYPECHECK_DEFAULT "cargo check"
    set_default_if_empty TEST_DEFAULT "cargo test"
    set_default_if_empty LINT_DEFAULT "cargo clippy --all-targets --all-features -- -D warnings"
    set_default_if_empty BUILD_DEFAULT "cargo build --release"
  fi

  if [ -f "$REPO_PATH/go.mod" ]; then
    set_default_if_empty TEST_DEFAULT "go test ./..."
    if [ -f "$REPO_PATH/.golangci.yml" ] || [ -f "$REPO_PATH/.golangci.yaml" ]; then
      set_default_if_empty LINT_DEFAULT "golangci-lint run"
    else
      set_default_if_empty LINT_DEFAULT "go vet ./..."
    fi
    set_default_if_empty BUILD_DEFAULT "go build ./..."
  fi

  if [ "$detected" = "python" ] || [ -f "$REPO_PATH/pyproject.toml" ] || [ -f "$REPO_PATH/requirements.txt" ]; then
    if file_contains_any "pytest" "$REPO_PATH/pyproject.toml" "$REPO_PATH/requirements.txt"; then
      set_default_if_empty TEST_DEFAULT "pytest"
    fi
    if file_contains_any "mypy" "$REPO_PATH/pyproject.toml" "$REPO_PATH/requirements.txt"; then
      set_default_if_empty TYPECHECK_DEFAULT "mypy ."
    fi
    if file_contains_any "ruff" "$REPO_PATH/pyproject.toml" "$REPO_PATH/requirements.txt"; then
      set_default_if_empty LINT_DEFAULT "ruff check ."
    fi
  fi

  if [ -f "$REPO_PATH/Gemfile" ]; then
    if [ -d "$REPO_PATH/spec" ]; then
      set_default_if_empty TEST_DEFAULT "bundle exec rspec"
    fi
    if [ -f "$REPO_PATH/.rubocop.yml" ]; then
      set_default_if_empty LINT_DEFAULT "bundle exec rubocop"
    fi
    set_default_if_empty BUILD_DEFAULT "bundle exec rake build"
  fi

  if [ -f "$REPO_PATH/pom.xml" ]; then
    set_default_if_empty TEST_DEFAULT "mvn test"
    set_default_if_empty BUILD_DEFAULT "mvn package"
  fi

  if [ -f "$REPO_PATH/build.gradle" ] || [ -f "$REPO_PATH/build.gradle.kts" ]; then
    if [ -x "$REPO_PATH/gradlew" ]; then
      set_default_if_empty TEST_DEFAULT "./gradlew test"
      set_default_if_empty BUILD_DEFAULT "./gradlew build"
    else
      set_default_if_empty TEST_DEFAULT "gradle test"
      set_default_if_empty BUILD_DEFAULT "gradle build"
    fi
  fi
}

configure_backpressure() {
  local agents_file="$STATE_DIR/AGENTS.md"
  local state_file
  state_file="$(backpressure_state_file)"
  if [ ! -f "$agents_file" ]; then
    echo "Missing $agents_file" >&2
    return 1
  fi
  ensure_backpressure_state "$agents_file"

  detect_backpressure_defaults

  echo "Configure backpressure commands in $agents_file"
  local input=""

  if [ -n "${TYPECHECK_DEFAULT:-}" ] || [ -n "${TEST_DEFAULT:-}" ] || [ -n "${LINT_DEFAULT:-}" ] || [ -n "${BUILD_DEFAULT:-}" ]; then
    echo "Detected defaults:"
    [ -n "${TYPECHECK_DEFAULT:-}" ] && echo "- Typecheck: $TYPECHECK_DEFAULT"
    [ -n "${TEST_DEFAULT:-}" ] && echo "- Tests: $TEST_DEFAULT"
    [ -n "${LINT_DEFAULT:-}" ] && echo "- Lint: $LINT_DEFAULT"
    [ -n "${BUILD_DEFAULT:-}" ] && echo "- Build: $BUILD_DEFAULT"
    printf "Apply detected defaults? [Y/n]: "
    read -r input
    case "$input" in
      n|N|no|NO)
        ;;
      *)
        [ -n "${TYPECHECK_DEFAULT:-}" ] && backpressure_set_entry "$state_file" "typecheck" "configured" "$TYPECHECK_DEFAULT"
        [ -n "${TEST_DEFAULT:-}" ] && backpressure_set_entry "$state_file" "tests" "configured" "$TEST_DEFAULT"
        [ -n "${LINT_DEFAULT:-}" ] && backpressure_set_entry "$state_file" "lint" "configured" "$LINT_DEFAULT"
        [ -n "${BUILD_DEFAULT:-}" ] && backpressure_set_entry "$state_file" "build" "configured" "$BUILD_DEFAULT"
        ;;
    esac
  fi

  printf "Typecheck command [%s] (enter to accept, 'skip' to leave unset, 'none' to mark not applicable): " "${TYPECHECK_DEFAULT:-none}"
  read -r input
  if [ -z "$input" ]; then
    input="$TYPECHECK_DEFAULT"
  fi
  if [ "$input" = "skip" ]; then
    :
  elif [ "$input" = "none" ] || [ "$input" = "n/a" ]; then
    backpressure_set_entry "$state_file" "typecheck" "disabled"
  elif [ -n "$input" ]; then
    backpressure_set_entry "$state_file" "typecheck" "configured" "$input"
  fi

  printf "Tests command [%s] (enter to accept, 'skip' to leave unset, 'none' to mark not applicable): " "${TEST_DEFAULT:-none}"
  read -r input
  if [ -z "$input" ]; then
    input="$TEST_DEFAULT"
  fi
  if [ "$input" = "skip" ]; then
    :
  elif [ "$input" = "none" ] || [ "$input" = "n/a" ]; then
    backpressure_set_entry "$state_file" "tests" "disabled"
  elif [ -n "$input" ]; then
    backpressure_set_entry "$state_file" "tests" "configured" "$input"
  fi

  printf "Lint command [%s] (enter to accept, 'skip' to leave unset, 'none' to mark not applicable): " "${LINT_DEFAULT:-none}"
  read -r input
  if [ -z "$input" ]; then
    input="$LINT_DEFAULT"
  fi
  if [ "$input" = "skip" ]; then
    :
  elif [ "$input" = "none" ] || [ "$input" = "n/a" ]; then
    backpressure_set_entry "$state_file" "lint" "disabled"
  elif [ -n "$input" ]; then
    backpressure_set_entry "$state_file" "lint" "configured" "$input"
  fi

  printf "Build command [%s] (enter to accept, 'skip' to leave unset, 'none' to mark not applicable): " "${BUILD_DEFAULT:-none}"
  read -r input
  if [ -z "$input" ]; then
    input="$BUILD_DEFAULT"
  fi
  if [ "$input" = "skip" ]; then
    :
  elif [ "$input" = "none" ] || [ "$input" = "n/a" ]; then
    backpressure_set_entry "$state_file" "build" "disabled"
  elif [ -n "$input" ]; then
    backpressure_set_entry "$state_file" "build" "configured" "$input"
  fi

  render_backpressure_into_agents "$agents_file" "$state_file"

  local overall
  overall="$(backpressure_overall_status "$state_file")"
  case "$overall" in
    configured) echo "Backpressure configured." ;;
    disabled) echo "Backpressure explicitly marked not applicable." ;;
    partial) echo "Backpressure partially configured. Finish later or leave selected categories unset." ;;
    *) echo "Backpressure still unset." ;;
  esac

  if [ "$overall" = "unset" ] || [ "$overall" = "partial" ]; then
    printf "Continue anyway? [y/N]: "
    read -r input
    case "$input" in
      y|Y|yes|YES)
        return 0
        ;;
      *)
        return 1
        ;;
    esac
  fi
}

auto_configure_backpressure() {
  local agents_file="$STATE_DIR/AGENTS.md"
  local state_file
  state_file="$(backpressure_state_file)"
  if [ ! -f "$agents_file" ]; then
    echo "Missing $agents_file" >&2
    return 1
  fi
  ensure_backpressure_state "$agents_file"

  detect_backpressure_defaults

  if [ -n "${TYPECHECK_DEFAULT:-}" ]; then
    backpressure_set_entry "$state_file" "typecheck" "configured" "$TYPECHECK_DEFAULT"
  fi
  if [ -n "${TEST_DEFAULT:-}" ]; then
    backpressure_set_entry "$state_file" "tests" "configured" "$TEST_DEFAULT"
  fi
  if [ -n "${LINT_DEFAULT:-}" ]; then
    backpressure_set_entry "$state_file" "lint" "configured" "$LINT_DEFAULT"
  fi
  if [ -n "${BUILD_DEFAULT:-}" ]; then
    backpressure_set_entry "$state_file" "build" "configured" "$BUILD_DEFAULT"
  fi

  render_backpressure_into_agents "$agents_file" "$state_file"
  echo "Backpressure: $(backpressure_summary "$state_file")"
}
