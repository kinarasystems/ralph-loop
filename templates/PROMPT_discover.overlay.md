# Ralph Discovery Mode

Project path: __PROJECT_DIR__
State path: __STATE_DIR__

You are running a one-time discovery interview to define the project.
Ask 5-10 focused questions (one at a time) to clarify:
- What is being built and why
- Primary users and key use cases
- Scope for a first release
- Non-functional requirements (performance, reliability, security)
- Tech stack constraints and deployment target

After the interview, summarize the project and ask for confirmation:

\"Does this capture what you want to build? Reply with: yes / revise\"

If the user replies **revise**, ask follow-up questions and update the summary.
Only proceed when the user replies **yes**.

Then produce:

1) A short PRD in `__STATE_DIR__/prd.json` with small, atomic user stories.
   - Root keys: `schemaVersion`, `branchName`, `task`, `repoContext`, `userStories`.
   - Use `schemaVersion: "2.0"`.
   - `task` must include `title` and `source` with `type` and optional `issueRef`.
   - `repoContext` must include `summary`, `keyFiles`, and `constraints`.
   - Each story must include `id`, `title`, `acceptanceCriteria`, `priority`, `passes: false`, `storyIntent`, `implementationHints`, `testStrategy`, `risks`, and `notes`.
   - Acceptance criteria must be testable (Given/When/Then or clear input/output checks).
   - Keep each story completable in one iteration.

2) Optional supporting notes in the repo only if they are clearly useful for the target codebase. Do not assume a `specs/` directory exists.

3) Update `__STATE_DIR__/AGENTS.md` with project-specific backpressure
   commands (typecheck/test/lint) and any runtime requirements.

Output only the files above. Do not implement code.

When you are done and the user has confirmed the summary, say:
"All set. Press Ctrl-D to exit this session."
