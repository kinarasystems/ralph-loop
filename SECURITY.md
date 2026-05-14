# Security Notes

`ralph-loop` runs coding agents against local repositories. It is not a hardened multi-tenant platform. Treat it as a power tool for trusted developer environments.

## Local Mode
- `ralph-run` orchestrates from the host and points the agent at your repo plus Ralph state files.
- In local mode the selected agent CLI runs with the permissions and host access that CLI normally has.
- Codex `--full-auto` keeps Codex's own OS-level sandbox enabled. Claude `--permission-mode auto` is a prompt-level safety layer, not OS-level isolation.

## Docker Mode
- The container mounts your repo at `/workspace` read-write.
- Ralph state mounts at `/state` read-write.
- Overlay prompt files mount at `/ralph/overlay` read-only.
- Agent config directories such as `~/.claude` or `~/.codex` are mounted read-only when relevant.
- `~/.gitconfig` and `~/.ssh` are mounted read-only to support git operations.
- For git worktrees, Ralph also resolves and mounts the worktree git dir and common git dir so tools inside the container can still operate on git metadata when `.git` is a file.
- The container runs with `--network host`, so Docker mode is not a network isolation feature by itself.
- Recommended macOS Docker runtime: OrbStack.
- Colima may show bind-mount or path-sharing problems for some repo paths, especially temporary worktree paths.
- Ralph uses a coherent container home directory when running as the host UID, which avoids `HOME` mismatches inside the container.

## E2B Mode
- The repo is uploaded into the remote sandbox, excluding common heavy/generated directories such as `.git`, `node_modules`, `.venv`, `dist`, `build`, `.next`, `target`, and similar caches.
- Ralph state files are synced into the sandbox workspace each iteration and synced back after execution.
- In E2B mode, Ralph treats git operations as host-side work: the remote sandbox edits files and updates Ralph state, then the host repo handles branch and commit locally after sync-back.
- Codex auth can be uploaded from `~/.codex/auth.json`.
- Claude OAuth/keychain auth is not forwarded. Claude in E2B requires `ANTHROPIC_API_KEY` and uses `--bare`.
- Direct Claude Code execution in E2B works with `ANTHROPIC_API_KEY`, but the full Ralph-managed Claude E2B flow is less stable than the Codex path.
- Use E2B only if you are comfortable sending repo contents and selected credentials to a third-party sandbox provider.

## Secrets and Credentials
- Environment variables for supported agent/providers are forwarded into Docker/E2B runs when present.
- For Codex, Ralph may add extra `--add-dir` arguments pointing at git metadata directories outside the repo root when the target repo is a git worktree.
- Do not run this tool against untrusted prompts or untrusted repos with credentials you would not want exposed to the selected agent or sandbox environment.
- Never point `ralph-loop` at production secrets stores as part of normal loop execution.

## Reporting Vulnerabilities
- Do not open public issues for vulnerabilities.
- Use GitHub private vulnerability reporting when it is enabled for the repository.
- If private vulnerability reporting is not enabled, contact a maintainer out of band and include a minimal reproduction, affected version or commit, and impact summary.

## Recommended Practice
- Use a dedicated git work branch for loop execution.
- If you use git worktrees, check `ralph-run --doctor` once and confirm the printed Codex command reflects the resolved git metadata paths.
- Prefer the agent's native sandboxing first when it already fits your workflow.
- If an external container backend is needed on macOS, prefer OrbStack over Colima.
- Review `AGENTS.md`, PRD inputs, and sandbox settings before long AFK runs.
- If you need stronger isolation guarantees, treat this repo as a starting point and tighten mounts, env forwarding, and network policy for your environment.
