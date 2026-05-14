# Support

Use GitHub issues for bugs, regressions, and concrete feature requests.

## Before Opening an Issue
- read [README.md](README.md)
- read [SECURITY.md](SECURITY.md) if your question involves Docker, E2B, or credentials
- run `ralph-run --doctor` for the affected repo
- rerun with the exact command you used and capture the output

## Include in Bug Reports
- OS and shell
- agent runtime: Claude Code, Codex, or Pi
- sandbox mode: local, Docker, or E2B
- Docker runtime if relevant: OrbStack, Colima, Docker Desktop, or other
- whether the target repo is a normal checkout or a git worktree
- exact command run
- `ralph-run --doctor` output
- expected behavior
- actual behavior
- minimal reproduction if possible

## Install / PATH Issues
If `ralph-run` is not found after install:
- confirm `bin/ralph-install` completed successfully
- confirm `~/bin` is on your `PATH`
- confirm `~/bin/ralph-run` exists and is executable

## Security Questions
For questions about auth forwarding, mounts, or sandbox trust boundaries, include the relevant section from `SECURITY.md` that seems unclear so the discussion stays concrete.
