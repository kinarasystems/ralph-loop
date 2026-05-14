# Local Build Loop Example

Minimal local loop using Codex or Claude Code.

```bash
bin/ralph-install

cd /path/to/your/repo
git checkout -b ralph/work

ralph-run --setup-only --auto-backpressure
ralph-run --load-prd /path/to/ralph-loop/examples/prd/minimal-prd.json
ralph-run build --once
ralph-run build --iterations 5
ralph-run --status
```

Notes:
- local mode is the fastest path
- Ralph state stays outside the repo by default
- use `ralph-run --doctor` before long unattended loops
