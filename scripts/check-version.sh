#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
TOOL_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
EXPECTED_VERSION="$(cat "$TOOL_ROOT/VERSION")"
PACKAGE_VERSION="$(node -p "require('$TOOL_ROOT/package.json').version")"
CLI_VERSION="$("$TOOL_ROOT/bin/ralph-run" --version | awk '{print $2}')"

if [ "$PACKAGE_VERSION" != "$EXPECTED_VERSION" ]; then
  echo "package.json version mismatch: expected $EXPECTED_VERSION got $PACKAGE_VERSION" >&2
  exit 1
fi

if [ "$CLI_VERSION" != "$EXPECTED_VERSION" ]; then
  echo "ralph-run version mismatch: expected $EXPECTED_VERSION got $CLI_VERSION" >&2
  exit 1
fi

echo "Version check passed: $EXPECTED_VERSION"
