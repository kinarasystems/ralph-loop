# Ralph Loop Overlay Harness

[![License: MIT](https://img.shields.io/badge/license-MIT-green.svg)](LICENSE)
[![Version](https://img.shields.io/badge/version-v0.1.0-blue.svg)](CHANGELOG.md)
[![CI](https://github.com/kinarasystems/ralph-loop/actions/workflows/ci.yml/badge.svg)](https://github.com/kinarasystems/ralph-loop/actions/workflows/ci.yml)

`ralph-loop` is an opinionated **overlay harness for Ralph-style coding loops**. It runs Claude Code or Codex against a git repo while keeping Ralph state outside that repo by default.

Release posture: **experimental v0**. The core loop is usable, and the scope is intentionally narrow and opinionated.

## Quick Start
Install from this repo:

```bash
git clone https://github.com/kinarasystems/ralph-loop.git
cd ralph-loop
bin/ralph-install
```

Then in the target repo:

```bash
# work from a dedicated branch
git checkout -b ralph/work

# create Ralph state + overlay
ralph-run --setup-only

# optional: load a PRD and detected backpressure defaults
ralph-run --setup-only --auto-backpressure --load-prd ./prd.json

# guided entrypoint
ralph-run --next
```

Common direct commands:

```bash
ralph-run discover --once
ralph-run plan
ralph-run build --once
ralph-run build --iterations 10
```

Example files and walkthroughs live in [examples/](examples/).

## What This Version Does Differently
The point of this implementation is not “more orchestration.” It makes a narrower tradeoff:
- keep Ralph state in `~/.ralph/state/<repo-key>/`
- keep overlay execution in `/tmp/ralph/<repo-key>/`
- keep the target repo focused on product code instead of loop artifacts
- keep Claude Code and Codex as the primary execution targets

This is the main opinionated choice in `ralph-loop`: the harness owns loop state and prompt surfaces, while the target repo stays as close as possible to normal development.

Example for a repo at `~/src/acme-api`:
- source repo: `~/src/acme-api`
- Ralph state: `~/.ralph/state/acme-api/`
- overlay workspace: `/tmp/ralph/acme-api/project/`

## Overlay vs Native Sandbox
- The overlay model answers: where do Ralph artifacts live and how does the loop stay out of the repo by default?
- Native Claude Code or Codex sandboxing answers: what is the agent process allowed to read, write, or execute on the local machine?
- They complement each other. Ralph arranges repo, state, and instruction files; the agent sandbox constrains what the agent can actually touch.

```text
Native agent sandbox
  target repo --------------------> normal working tree
  ~/.ralph/state/<repo-key>/ -----> Ralph loop state
  agent sandbox ------------------> local execution with restricted access to approved paths

Docker sandbox
  target repo --------------------> bind-mounted to /workspace
  ~/.ralph/state/<repo-key>/ -----> bind-mounted to /state
  Docker container ---------------> separate runtime with mounted paths
```

## Detailed Notes

### Guided and Direct Modes
- `ralph-run --next` is the guided HTL entrypoint. It inspects Ralph state, recommends the next step, and can launch discovery, planning, or build commands from that menu.
- `ralph-run build --once` is the direct HTL build path.
- `ralph-run build --iterations N` is the AFK loop path.
- Discovery presets are:
  - `discover`
  - `discover-bmad`
  - `discover-bmad-extended`

### Supported Agents
- Claude Code
- Codex
- Pi Coding Agent

Auto-detection priority:
1. `RALPH_AGENT_CMD_HTL`, `RALPH_AGENT_CMD_AFK`, `RALPH_AGENT_CMD_INTERACTIVE`
2. `claude`
3. `codex`
4. `pi`

Feature maturity:

| Surface | Status | Notes |
| --- | --- | --- |
| Claude Code | Supported | Primary target |
| Codex | Supported | Primary target |
| Docker sandbox | Supported | Verified on macOS with OrbStack; behavior may vary by Docker runtime |
| E2B sandbox | Experimental | Codex supports host-side git finalize after sync-back; Claude requires `ANTHROPIC_API_KEY` and the full Ralph flow is less stable |
| Pi Coding Agent | Supported | Verified in the basic local flow; secondary target with lighter coverage than Claude/Codex |
| BMAD discovery presets | Supported preset | Prompt preset only, not a runtime subsystem |

### Sandboxes
- Local mode: fastest path, depends on the selected agent's own safety model. Prefer this when Claude Code or Codex native sandboxing already fits the workflow.
- Docker mode: bind-mount based isolation for repo, state, and config. Verified on macOS with OrbStack.
- E2B mode: uploads repo + state into a remote sandbox, syncs changes back, and performs git branch/commit locally on the host after sync-back.

Docker caveat:
- OrbStack is the recommended Docker runtime on macOS. Colima may fail on some worktree paths because of bind-mount permission and path-sharing issues.

E2B caveats:
- Codex in E2B supports remote edits plus host-side branch and commit after sync-back.
- Claude in E2B requires `ANTHROPIC_API_KEY`; host OAuth/keychain auth is not forwarded.
- Direct Claude Code execution in E2B works with `ANTHROPIC_API_KEY`, but the full `ralph-run` Claude E2B flow is less stable than the Codex path.
- E2B stays experimental because behavior depends more on agent-specific runtime details than local or Docker modes.

See [SECURITY.md](SECURITY.md) for the trust model, forwarded credentials, mounts, and auth-upload behavior.

### State Model
- Repo worktree stays in the target repo.
- Overlay workspace lives at `/tmp/ralph/<repo-key>/project`.
- Ralph state lives at `~/.ralph/state/<repo-key>/`.
- Claude gets generated `CLAUDE.md`; Codex gets generated `AGENTS.md`; both are ignored via `.git/info/exclude` when Ralph created them.
- Git worktrees are supported. When Codex runs through `codex exec`, `ralph-run` grants access to the repo's resolved git metadata paths so worktree-backed repos can still use git status and diff operations inside the agent sandbox.

State files:
- `prd.json`
- `current-task.json`
- `progress.txt`
- `guardrails.md`
- `AGENTS.md`
- `IMPLEMENTATION_PLAN.md`
- `backpressure.json`
- `planning.json`
- `loop.txt`
- `last-run.log`

### PRD Contract
- `--load-prd` validates against the v2 contract exposed in [schema/prd.v2.schema.json](schema/prd.v2.schema.json).
- Validation is strict and expects the v2 shape: `schemaVersion`, `branchName`, `task`, `repoContext`, and `userStories`.
- BMAD discovery presets write PRDs intended to match that same contract.

See:
- [examples/prd/minimal-prd.json](examples/prd/minimal-prd.json)
- [examples/prd/bmad-style-prd.json](examples/prd/bmad-style-prd.json)

### Loop Safety
- Stuck task detection via `RALPH_STUCK_THRESHOLD`
- Circuit breaker via `RALPH_CIRCUIT_BREAKER`
- Completion verification against `prd.json`
- Iteration timeout via `RALPH_ITERATION_TIMEOUT`
- Wall-clock cap via `--max-duration`
- Failure memory appended to `guardrails.md`

### Install and Requirements
- Primary install path: git clone + `bin/ralph-install`
- This installs:
  - `~/bin/ralph-run`
  - `~/bin/ralph-quiet`
  - `~/bin/ralph-e2b`
  - `~/.ralph/tool/templates`
  - `~/.ralph/tool/lib`
  - `~/.ralph/tool/scripts`
- Ensure `~/bin` is on your `PATH`.
- Package-manager distribution is intentionally out of scope for `v0.x`.

Requirements:
- macOS or Linux
- `bash`
- `git`, `ln`, `sed`, `awk`, `grep`, `mktemp`, `curl`
- `python3` for strict PRD validation
- one hash tool: `shasum`, `md5sum`, or `md5`

Optional:
- `jq` for richer status output and PRD normalization
- `docker` for `--sandbox`
- `node` for the E2B backend and helper scripts

### Git Notes
- Run Ralph from a dedicated branch, not `main` or `master`, unless explicitly allowed.
- Git worktrees are first-class supported for local and Docker-backed Codex runs.
- If Codex needs git metadata outside the repo root, Ralph augments the `codex exec` command with the needed `--add-dir` paths for the resolved git dir and common dir.
- Generated `AGENTS.md` or `CLAUDE.md` files are excluded through the repo's real git dir, which matters for worktree layouts where `.git` is a file rather than a directory.

### Troubleshooting
- Install and PATH issues: see [SUPPORT.md](SUPPORT.md) for what to include in a report.
- Git/worktree issues: ensure `--repo` points at the real repo or worktree root and confirm `ralph-run --doctor` shows the expected `--add-dir` entries.
- Generated instruction file shows up in `git status`: rerun `ralph-run --setup-only` or `ralph-run --doctor` so Ralph can refresh the real `info/exclude` entry.
- PRD validation failures: compare your file against [schema/prd.v2.schema.json](schema/prd.v2.schema.json) and the example PRDs in [examples/prd/](examples/prd).
- Sandbox behavior questions: check [SECURITY.md](SECURITY.md) first, especially for Docker/E2B credential forwarding and mounts.
- Docker on macOS: prefer OrbStack. If Colima shows bind-mount permission issues under `/workspace`, treat that runtime as unverified and include the Docker runtime in the bug report.

### Common Commands
```bash
ralph-run --setup-only
ralph-run --setup-only --auto-backpressure --load-prd ./prd.json
ralph-run discover --once
ralph-run discover-bmad --once
ralph-run discover-bmad-extended --once
ralph-run plan
ralph-run build --once
ralph-run build --iterations 10
ralph-run build --iterations 10 --sandbox
ralph-run build --iterations 5 --sandbox --sandbox-backend e2b
ralph-run --status
ralph-run --doctor
ralph-run --next
ralph-run --tui-snippet
ralph-run --clean --force
```

### Tests
```bash
bash tests/run-all.sh
```

See [TESTING.md](TESTING.md) for local verification and CI expectations.

## Project Notes
- Version: `v0.1.0`
- Release stage: experimental but usable
- Maintained focus: local overlay harness for Claude/Codex loops
- Out of scope for this release: multi-repo orchestration, dashboards, npm/Homebrew distribution, BMAD as a standalone subsystem

What it is:
- A loop runner for `discover`, `plan`, and `build` flows
- A way to keep PRDs, progress logs, guardrails, and loop metadata out of the target repo
- A practical harness for local mode, Docker mode, or E2B-backed runs

What it is not:
- A generic multi-agent orchestration framework
- A polished BMAD product in its own right
- A hardened multi-tenant execution environment

Who it is for:
- Developers already comfortable running Claude Code or Codex from a terminal
- Repos where Ralph loop state should stay outside the target repo by default
- Users who prefer a scriptable overlay harness over a larger framework

Who it is not for:
- Teams expecting hosted orchestration, dashboards, or multi-tenant isolation
- Users who want a package-manager-first install story
- People looking for a BMAD platform rather than a Ralph loop runner

## Contributing
- Start with [CONTRIBUTING.md](CONTRIBUTING.md).
- For bug reports and usage questions, see [SUPPORT.md](SUPPORT.md).
- Community participation follows [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md).

## Acknowledgements
`ralph-loop` was inspired by, and generously borrows from, open source agent-harness work, public writeups, implementation notes, and practical tips shared by developers across X, blogs, Reddit, and related communities. Thank you to the people who published their experiments, caveats, and workflows in the open.
