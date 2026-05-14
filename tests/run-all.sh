#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
VERBOSE=0

if [ "${1:-}" = "--verbose" ]; then
  VERBOSE=1
  shift
fi

if [ "$#" -ne 0 ]; then
  echo "Usage: $0 [--verbose]" >&2
  exit 1
fi

tests=(
  "$SCRIPT_DIR/unit-tests.sh"
  "$SCRIPT_DIR/integration-tests.sh"
  "$SCRIPT_DIR/mock-agent-test.sh"
)

pass_count=0
fail_count=0

for test_script in "${tests[@]}"; do
  output_file="$(mktemp "/tmp/ralph-test-output.XXXXXX")"
  if bash "$test_script" >"$output_file" 2>&1; then
    pass_count=$((pass_count + 1))
    echo "PASS: $(basename "$test_script")"
    if [ "$VERBOSE" -eq 1 ]; then
      cat "$output_file"
    fi
  else
    fail_count=$((fail_count + 1))
    echo "FAIL: $(basename "$test_script")"
    cat "$output_file"
  fi
  rm -f "$output_file"
done

echo "Test files: ${pass_count} passed, ${fail_count} failed"
[ "$fail_count" -eq 0 ]
