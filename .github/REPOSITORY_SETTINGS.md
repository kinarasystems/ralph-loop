# Repository Settings Checklist

Use this checklist when publishing `kinarasystems/ralph-loop` as a public repository. These settings live in GitHub, not in the git tree, so they must be applied by an organization or repository admin.

## Visibility and Features
- Set repository visibility to public.
- Enable Issues, Pull Requests, Actions, and Security advisories.
- Enable forking.
- Enable private vulnerability reporting if available for the organization plan.
- Keep "Allow auto-merge" optional; do not enable direct pushes to `main`.

## Access Model
- Grant trusted `kinarasystems` members write or maintain access so they can push branches to the shared repository and open PRs without forking.
- Keep outside contributors on the normal public fork and pull request flow.
- Avoid granting broad write access to external contributors.

## `main` Protection
Create a branch protection rule or ruleset for `main`:
- Require a pull request before merging.
- Require at least one approval.
- Dismiss stale approvals when new commits are pushed.
- Require status checks to pass before merging.
- Require the `CI` workflow status checks for Ubuntu and macOS.
- Require branches to be up to date before merging if the team wants linearized CI results.
- Block force pushes.
- Block deletions.
- Restrict bypasses to repository administrators or a small maintainers team.

## Actions and Fork PRs
- Keep GitHub Actions enabled for pull requests.
- Keep first-time contributor workflow approval enabled for forked PRs.
- Do not expose repository or organization secrets to forked pull request workflows.
- Review the CI workflow before adding jobs that use credentials or deployment tokens.

## Pre-Publish Verification
Before pushing the initial public branch:

```bash
git status --short
git remote -v
rg -n "ensostream|ComposioHQ|trustclaw|clawd|openclaw|smartenit|varma|vswsroot|private/tmp|<repo-url>"
bash tests/run-all.sh
bash scripts/smoke-test.sh
```
