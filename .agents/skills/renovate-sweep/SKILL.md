---
name: renovate-sweep
description: Handle assigned GitLab Renovate merge requests to update dependencies. Trigger for "renovate MRs", "dependency updates", or "update my dependencies".
---

Run this skill only for GitLab. Invoking this skill explicitly authorizes merge requests. Do not create releases without later explicit approval.

## Preflight

Set `GITLAB_HOST` to `gitlab.com` when it is unset. Use `GITLAB_TOKEN` for authentication. If its value starts with `op://`, run every `glab` command as `op run -- glab`. Pass `--hostname "$GITLAB_HOST"` to `glab api` commands. Do not use raw HTTP or `curl`.

Check that `glab`, `jq`, and `git` exist. Check that `glab api user` succeeds. Get the username from `git config --get gitlab.user`. If it is empty, get `git config --get user.email`, query `glab api "users?search=<email>"`, and require exactly one matching user. Otherwise ask the user and stop. State that comments, pushes, and merges use the token owner's identity.

Set `RENOVATE_SWEEP_USERNAME` to the resolved username. Run `scripts/list-mrs.sh`. If `RENOVATE_AUTHOR` is set, the script also filters by that author. The script emits one JSON object per MR.

Use the script's `update_type` (patch, minor, or major) and `changes`. The script uses the highest bump over all `from -> to` pairs in the MR body. It treats `digest`, `pin`, and `lockFileMaintenance` as patch, a `0.y` to `0.z` change as major, and unknown changes as major. Never downgrade a tier by hand. Group MRs by project. Print a short plan table with project, ordered MRs, tier, and action. Continue without another confirmation.

## Project work

Start at most four subagents at once. Start one subagent per project. Use the Claude Code `Agent` tool, Codex subagents, or the OpenCode `task` tool. A subagent must not start subagents. All MRs in a project run in strict sequence because every merge changes the target branch and lockfiles.

Give each subagent its project's MRs and these rules. Require this structured result: merged; skipped with reason; fixed with details; needs-release yes or no with reason; CI and plan notes.

For patch MRs, merge every safe-to-merge MR in sequence. After each merge, rebase the next MR with `glab mr rebase` or Renovate's rebase action. Resolve conflicts and regenerate lockfiles when required. If CI fails because of the update, check out the Renovate branch, fix code or configuration, push the fix, and wait for CI. Retry one job once only when it appears flaky. Do not merge a red pipeline, skip CI, force-push others' work, or disable tests. Stop that MR when the failure is unrelated or needs a product or design decision.

For minor MRs, first read upstream release notes or changelog over the changed versions. Use the Renovate description links when available and follow them if the description is truncated. Check for breaking changes, removals, required configuration, and raised minimum runtime versions. If any exist, use the major workflow. Otherwise use the patch workflow.

For major MRs, work one at a time in sensible order. Prefer lowest blast radius first. Upgrade toolchains before libraries when they depend on the toolchain. Read the migration guide and release notes. Check out the Renovate branch, adapt code to the new API or configuration, push, and wait for CI. Require all jobs green. For Terraform, OpenTofu, or Terragrunt projects, inspect plan output. The plan must contain no unexpected destroy, replace, or resource deletion, and only expected in-place or no-op changes. Never run apply. Stop and report an unsafe plan.

Merge a clean MR with `glab mr merge <iid> -R <project> --squash --remove-source-branch`. Use `--auto-merge` when the pipeline must finish first. If the project disallows squash, honor that setting and still remove the source branch. Use `glab ci status --live` or the host native monitor to wait. Do not poll with loops.

## Release decision

After each project completes, inspect its tags and default branch. A project is releasable only when it has semver tags in `vX.Y.Z` or `X.Y.Z` form. Keep its existing prefix style.

Mark a release needed when merged changes affect shipped artifacts: runtime dependencies, base images, providers or modules used by consumers, or toolchains that affect build output. Do not mark pure dev or CI dependencies, such as test frameworks, linters, or CI templates, unless the project ships them. Detect semantic-release, release-please, changesets, or a tag-on-merge job. For automated releases, do not tag manually and report the automation.

For each manual release proposal, increment the latest tag's patch number. Use default branch HEAD after all merges. The tag message and description must be exactly `dependency updates`. Use `glab release create <tag> --ref <default-branch> --notes "dependency updates" --tag-message "dependency updates"` when the project uses GitLab releases. Otherwise propose `glab api -X POST projects/:id/repository/tags` with `tag_name`, `ref`, and `message=dependency updates`. Do not run either command yet.

## Report and approval

The orchestrator writes a markdown report to `${XDG_STATE_HOME:-$HOME/.local/state}/renovate-sweep/<YYYY-MM-DD>.md`. Include each project, merged MRs with tier and version change, fixes, skipped or blocked MRs with reason and link, CI and plan verification, and the release proposal as current tag to next tag or why there is none. Also print a compact summary.

Only after the report, ask for release approval. Use the Claude Code `AskUserQuestion` tool, OpenCode `question` tool, or Codex plain-text question and wait. Use one host multi-select question with each proposed project and tag in its option label. If unavailable, ask one plain-text question per project and wait. Create tags only for approved projects. Do not release anything without explicit approval. End with one status line per project.

Re-runs must discover open remaining MRs and continue safely.
