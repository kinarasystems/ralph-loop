# Worktree Setup Example

Use this when you want Ralph loop state outside the repo while still working from a git worktree.

```bash
git clone git@github.com:OWNER/REPO.git
cd your-repo
git checkout -b ralph/base

git worktree add ../your-repo-ralph -b ralph/feature HEAD
cd ../your-repo-ralph

ralph-run --setup-only --repo "$(pwd)"
ralph-run --doctor --repo "$(pwd)"
ralph-run build --once --repo "$(pwd)"
```

What to check:
- `ralph-run --doctor` should show the expected state path
- for Codex, the printed command should include `--add-dir` entries for resolved git metadata when needed
- generated `AGENTS.md` should not remain visible in `git status`
