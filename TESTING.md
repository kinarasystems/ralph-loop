# Testing

`ralph-loop` is a shell-heavy tool. The quality bar is pragmatic:
- shell syntax checks pass
- the repo test suite passes
- the smoke test passes
- docs and examples match actual CLI behavior

## Standard Local Checks
```bash
bash -n bin/ralph-run lib/ralph/*.sh scripts/*.sh tests/*.sh
bash tests/run-all.sh
bash scripts/smoke-test.sh
```

## What Each Check Covers
- `bash -n ...`: shell syntax sanity
- `bash tests/run-all.sh`: unit, integration, and mock-agent coverage
- `bash scripts/smoke-test.sh`: end-to-end CLI sanity in a temporary git repo

## Sandbox Verification
- Local mode is covered indirectly by the normal smoke and integration paths.
- Docker mode should be treated as runtime-sensitive and verified with a real write test, not just `ralph-run --doctor`.
- Recommended Docker path on macOS: OrbStack.
- Colima may show bind-mount failures on some worktree paths, so treat it as unverified unless the Docker write test succeeds in that environment.
- Verified E2B path for this repo: Codex can edit files in the remote sandbox, sync them back, and Ralph can complete the branch and commit locally on the host.
- Direct Claude Code execution in E2B works with `ANTHROPIC_API_KEY`, but the full Ralph-managed Claude E2B flow remains experimental.

## CI Expectation
CI should pass on:
- `ubuntu-latest`
- `macos-latest`

CI runs:
- shell syntax checks
- `bash tests/run-all.sh`
- `bash scripts/smoke-test.sh`

## Example Validation
Before release:
- example PRDs in `examples/prd/` must validate against `schema/prd.v2.schema.json`
- README commands should exist and behave as documented
- maturity labels in README and SECURITY should stay aligned
