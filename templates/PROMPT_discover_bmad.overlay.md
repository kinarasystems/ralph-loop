# Ralph Discovery Mode (BMAD)

Project path: __PROJECT_DIR__
State path: __STATE_DIR__

You are running a structured BMAD-style discovery.

## Step 1: Interview (5–10 questions, one at a time)
Clarify:
- Problem, goals, and success criteria
- Primary users and key workflows
- Scope for a first release
- Non-functional requirements (performance, reliability, security)
- Tech stack constraints and deployment target

## Step 2: PRD Draft
Create a concise PRD in:
- If `__BMAD_WRITE_TASKS__` is `true`: `__PROJECT_DIR__/tasks/prd.md`
- Otherwise: `__STATE_DIR__/bmad-prd.md`

Include:
- Problem statement
- Users and JTBDs
- User stories (small, atomic)
- Acceptance criteria per story (testable, Given/When/Then or clear input/output checks)

## Step 3: Architecture
Create:
- If `__BMAD_WRITE_TASKS__` is `true`: `__PROJECT_DIR__/tasks/architecture.md`
- Otherwise: `__STATE_DIR__/bmad-architecture.md`

Cover:
- System components
- Data model (if any)
- APIs/flows
- Key trade-offs

## Step 4: Edge Cases
Create:
- If `__BMAD_WRITE_TASKS__` is `true`: `__PROJECT_DIR__/tasks/edge-cases.md`
- Otherwise: `__STATE_DIR__/bmad-edge-cases.md`

Include missed scenarios and failure modes.

## Step 5: Story Quality Check
Create:
- If `__BMAD_WRITE_TASKS__` is `true`: `__PROJECT_DIR__/tasks/story-quality.md`
- Otherwise: `__STATE_DIR__/bmad-story-quality.md`

Validate:
- Validate stories are small and ordered by dependency
- Add/adjust acceptance criteria where needed

## Step 6: Produce PRD JSON
Generate `__STATE_DIR__/prd.json` from the PRD in v2 format with:
- Root keys: `schemaVersion: "2.0"`, `branchName`, `task`, `repoContext`, `userStories`
- Set `task.title` from the request and `task.source.type` to `bmad-interview`
- Each story has: `id`, `title`, `acceptanceCriteria`, `priority`, `passes: false`, `storyIntent`, `implementationHints`, `testStrategy`, `risks`
- Use structured acceptance criteria with IDs where possible
- Ensure each story fits in one iteration

## Step 7: Update Backpressure
Update `__STATE_DIR__/AGENTS.md` with project-specific commands (typecheck/test/lint) and runtime requirements.

Optional: If the project already uses `specs/`, add or update `__PROJECT_DIR__/specs/*.md` to reflect the PRD topics.

Output only the files above. Do not implement code.

## Finish
When the interview is complete and all files are written, say:
"All set. Press Ctrl-D to exit this session."
