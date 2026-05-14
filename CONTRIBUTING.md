# Contributing

`ralph-loop` is an experimental v0 project. Contributions are welcome, but the bar is straightforward: keep the overlay-harness scope tight, keep the CLI behavior coherent, and keep docs and tests aligned with reality.

## Setup
```bash
git clone https://github.com/kinarasystems/ralph-loop.git
cd ralph-loop
bin/ralph-install
```

Prerequisites:
- macOS or Linux
- `bash`
- `git`
- `python3`
- optional: `jq`, `docker`, `node`

## Local Verification
Run these before opening a PR:

```bash
bash tests/run-all.sh
bash scripts/smoke-test.sh
```

If you change shell logic, also run:

```bash
bash -n bin/ralph-run lib/ralph/*.sh scripts/*.sh tests/*.sh
```

## Scope Expectations
- Keep the project positioned as an overlay harness for Ralph-style loops.
- Treat BMAD as a discovery preset unless the repo explicitly grows a real runtime subsystem around it.
- Avoid expanding into a generic orchestration platform.

## Supported Surfaces
- Claude Code and Codex are the primary targets.
- Docker is supported.
- E2B is experimental and should be documented accordingly.
- For E2B, prefer designs where the sandbox does code/test work and Ralph performs git branch/commit locally after sync-back.
- When changing E2B behavior, document Codex and Claude differences explicitly rather than implying equal maturity.
- Pi is supported in the basic local flow, but changes that affect Pi should still call out any gaps versus Claude/Codex coverage.

## Change Guidelines
- Preserve CLI behavior unless the change is intentional and documented.
- Update README, SECURITY, TESTING, or examples when behavior changes.
- Add or update tests for regressions and new user-facing behavior.
- Keep scripts portable across macOS and Linux when practical.

## Pull Requests
Repository members with write access can create branches in the shared repository and open PRs from those branches. External contributors should fork the repository and open PRs from their fork.

Before sending a PR:
- explain the user-visible change
- list the tests you ran
- mention any agent/sandbox combinations you checked
- note any docs or examples updated

## Versioning
- `VERSION` is the release source of truth
- `package.json` and `ralph-run --version` must match it
- update `CHANGELOG.md` for user-visible changes
