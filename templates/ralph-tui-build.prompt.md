# Ralph TUI Build Prompt (external state)

State path: __STATE_DIR__

1. Read `__STATE_DIR__/prd.json` (if using PRD) and/or `__STATE_DIR__/IMPLEMENTATION_PLAN.md` (if using plan).
2. Read `__STATE_DIR__/progress.txt` (check codebase patterns first).
3. Check you're on the correct branch.
4. Pick the highest priority task where `passes: false` (PRD) or the top incomplete plan item.
5. Implement that ONE task.
6. Run typecheck, tests, and lint.
7. Update `__STATE_DIR__/AGENTS.md` with reusable learnings only.
8. Commit: `feat: [ID] - [Title]` (for PRD) or `feat: [plan] - [short title]`.
9. Update `__STATE_DIR__/prd.json` to `passes: true` OR mark the plan item complete.
10. Append learnings to `__STATE_DIR__/progress.txt`.

If ALL stories pass (PRD) or all plan items are complete, reply:
<promise>COMPLETE</promise>
