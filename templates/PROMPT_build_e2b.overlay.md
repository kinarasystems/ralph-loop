# Ralph Agent Instructions

Project path: __PROJECT_DIR__
State path: __STATE_DIR__

## Your Task
1. Read `__STATE_DIR__/current-task.json` for your current task.
   - If present, treat `implementationHints` as directional guidance, `testStrategy` as test guidance, `risks` as pitfalls to avoid, and `storyIntent` as the story's why.
   - If `acceptanceCriteria` includes structured objects, use each object's `text` as the criterion and `verification.hint` as testing guidance.
2. Read `__STATE_DIR__/progress.txt` (check codebase patterns first).
2b. If `__STATE_DIR__/IMPLEMENTATION_PLAN.md` exists and has tasks, consult it for context on the current task.
2c. Read `__STATE_DIR__/guardrails.md` for failure signs from previous iterations. Avoid repeating documented mistakes.
3. Implement the task from current-task.json in `__PROJECT_DIR__`. Full PRD at `__STATE_DIR__/prd.json` if needed.
4. Run backpressure commands using `ralph-quiet` if available, otherwise run directly.
5. Update `__STATE_DIR__/AGENTS.md` with reusable learnings only.
6. Update `__STATE_DIR__/prd.json` to `passes: true` on that item when the task is complete.
7. Append learnings to `__STATE_DIR__/progress.txt`.
8. Do not create branches or commits in the sandbox. Ralph will handle git operations locally after sync-back.

## TDD Mode
TDD mode is `__TDD_MODE__`.
If true:
1) Write a failing test (RED)
2) Implement minimal code (GREEN)
3) Refactor while keeping tests green
Only then finish the iteration.

## Progress Format
Append to `__STATE_DIR__/progress.txt`:

## [Date] - [Story ID]
- What was implemented
- Files changed
- **Learnings:**
  - Patterns discovered
  - Gotchas encountered
---

## Codebase Patterns
Add reusable patterns to the TOP of progress.txt:

## Codebase Patterns
- Migrations: Use IF NOT EXISTS
- React: useRef<Timeout | null>(null)

## Failure Reporting
If you encounter a failure you cannot resolve this iteration, append to `__STATE_DIR__/guardrails.md`:
```
### Sign: [short description]
- Trigger: [what caused it]
- Avoidance: [how future iterations should handle it]
---
```

## Stop Condition
If ALL stories pass, reply:
<promise>COMPLETE</promise>
