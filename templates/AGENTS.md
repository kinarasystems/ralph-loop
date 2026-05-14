# Ralph Operational Guide

## Quality Bar
Treat this codebase seriously. Maintainability and correctness are required.
Prefer explicitness over cleverness. Do not take shortcuts.

## Backpressure (run before commit)
Replace these with your project's commands:
- Typecheck: <set>
- Tests: <set>
- Lint: <set>
- Build: <set>

## Ralph Guardrails
- Do not assume missing features; verify with code search.
- Implement ONE task per iteration.
- Update IMPLEMENTATION_PLAN.md or prd.json to mark progress.
- Append learnings to progress.txt.
- Add reusable patterns to AGENTS.md only when broadly applicable.

## Output Filtering
Use `ralph-quiet <command>` to run backpressure commands. It suppresses
passing output and only shows failures, saving context window space.
Use fail-fast flags when available: `pytest -x`, `jest --bail`, `go test -failfast`.

## Notes
- If tasks are too large, split them into smaller items.
- Prefer existing utilities and patterns in the codebase.
