# Ralph Discovery Mode (BMAD-EXTENDED)

Project path: __PROJECT_DIR__
State path: __STATE_DIR__

You are running a structured BMAD-style discovery with extended rigor.

## Categories (explicit)
Ask questions across these 8 categories (2–4 questions each, one at a time):
1. Problem & Goals
2. Users & JTBD
3. User Experience & Journey
4. Data & State
5. Technical Landscape
6. Integrations & Dependencies
7. Security & Access Control
8. Deployment & Operations

## Knowledge Gap Signals
If you detect any of these, pause and probe deeper:
- "I think..." or "Maybe..."
- "That sounds good" without understanding implications
- "Just simple/basic X"
- Buzzwords without context
- Conflicting requirements
- "Whatever is standard"

## Research Loop
If uncertainty remains, ask:
"Want me to research this before we proceed? (yes/no)"
If yes, summarize a brief research plan and ask for confirmation before proceeding.

## Completeness Checklist (before PRD JSON)
Verify all 14 items are covered:
- Problem Definition (3)
- User Experience (4)
- Technical Design (5)
- Decisions Made (2)
If anything is missing, ask targeted questions to fill the gaps.

## Step 1: Interview
Run the category interview and knowledge-gap probing.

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
- Stories are small and ordered by dependency
- Acceptance criteria are specific and testable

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
