---
name: mr-triage
description: Triage open GitLab merge requests that need the user as author, assignee, or reviewer. Use for "my MRs", "what blocks my MRs", "review requests", "address review comments", and "MR triage".
---

Run this skill to move every open non-Renovate GitLab merge request for the user forward. Do not merge any merge request in this skill.

## Preflight

1. Set `GITLAB_HOST` to `gitlab.com` if it is unset. Use `GITLAB_TOKEN` for authentication. `glab` reads both values. If the token starts with `op://`, run every `glab` command as `op run -- glab ...`.
2. Verify `glab`, `jq`, and `git` exist. Verify `glab api --hostname "$GITLAB_HOST" user` succeeds.
3. Read the username from `git config --get gitlab.user`. If it is empty, read `git config --get user.email` and call `glab api --hostname "$GITLAB_HOST" "users?search=<email>"`. Continue only when it returns exactly one user. Otherwise ask the user and stop.
4. State that GitLab actions use the token owner's identity, which can differ from the resolved username.

Use `glab` for all GitLab access. Never use raw HTTP or `curl`. Pass `--hostname "$GITLAB_HOST"` to every `glab api` command. Use the same `op run --` wrapper for every command when required.

## Discover and plan

1. Run `scripts/list-mrs.sh`. It lists opened merge requests for the resolved user in author, assignee, and reviewer roles. It paginates, deduplicates, and excludes source branches starting with `renovate/`.
2. Inspect each result, its description, and its discussion excerpt. Classify blockers: draft, conflicts, rebase need, failed or missing pipeline, unresolved threads, approvals, blocking merge requests, `detailed_merge_status`, stale branch, and external dependencies.
3. Group the merge requests by project. Print a short plan table before actions. Include project, MR, roles, blockers, and intended work.
4. Start at most four subagents at once. Start one subagent per project. Subagents must not start subagents. Send each subagent only its project's merge requests, relevant discovery JSON, and the rules below.

The orchestrator owns the plan, report, and all user questions. A subagent returns one structured result per merge request with `role`, `blockers_found`, `actions_taken`, `remaining_decisions`, and `reviewer_evaluation` when the user is a reviewer.

Use the host mapping for subagents: Claude Code `Agent`, Codex subagents, OpenCode `task`. If the host cannot create subagents, process projects one at a time in the main agent.

## Author and assignee work

For merge requests where the user is author or assignee, process one merge request at a time.

1. Read the merge request, diff, pipeline, discussions, approvals, dependencies, and target branch state before changing anything.
2. For a clear code-review request, check out the source branch. Make the requested change, test the smallest relevant scope, commit, and push normally. Do not force-push over commits from other people. Reply in each addressed thread with the change and commit SHA. Resolve a thread only when the change fully addresses it.
3. Do not guess on a question, ambiguous comment, or design or product decision. Record it as an open decision.
4. For a failed pipeline, diagnose it. Fix and push only when the failure is caused by this merge request. Wait with the host native monitor or `glab ci status --live -R <project> --branch <source-branch>`. Retry one time only when the failure is flaky. Report unrelated failures.
5. For conflicts or a rebase requirement, rebase and resolve only mechanical conflicts. Report non-mechanical conflicts as a decision. Do not force-push over another person's commits.
6. Do not act on missing approvals, blocking merge requests, external dependencies, draft state, or decisions. Summarize them.
7. Never mark a merge request ready, approve the user's own merge request, or merge. List ready-to-merge merge requests for the user.

## Reviewer work

For merge requests where the user is a reviewer, return an evaluation with purpose, scope, risk, correctness, tests, security, CI state, unresolved threads, and one recommendation: `approve`, `request changes`, or `needs discussion`. Give reasons. Do not approve, request changes, or merge for the user.

Post only clear typos and logical inconsistencies. Do not post style nits or design opinions.

1. Read existing discussions first. Skip a location with an equivalent existing comment.
2. Read `diff_refs` from `GET projects/:id/merge_requests/:iid`. If needed, verify the current version with `GET projects/:id/merge_requests/:iid/versions`. Verify paths and changed lines from the diff before posting.
3. Post a diff thread with `glab api -X POST projects/:id/merge_requests/:iid/discussions`. Include `body`, `position[position_type]=text`, `position[base_sha]`, `position[start_sha]`, `position[head_sha]`, `position[new_path]`, and `position[old_path]`. Use `position[new_line]` for added lines, `position[old_line]` for removed lines, and both for unchanged lines. Prefix the body with `[automated review]`.
4. If a valid line position is not possible, post one general merge-request note quoting the file and line. Prefix it with `[automated review]`.

## Report and decisions

Write the full markdown report to `${XDG_STATE_HOME:-$HOME/.local/state}/mr-triage/<YYYY-MM-DD>.md`. Print a compact summary.

For each merge request, report roles, blockers, actions taken, open decisions, and reviewer evaluation. Include a separate ready-to-merge list. Include failures and work that was not attempted.

After the report, ask decisions case by case. Ask at most four questions in a batch. Each option must be a concrete action, such as rebase and push, ping a named reviewer, close the merge request, or leave it unchanged. Use Claude Code `AskUserQuestion`, OpenCode `question`, or a Codex plain-text question and wait. If no question tool exists, ask in plain text and stop until the user answers.

Execute only approved decisions. Then print one status line per merge request. Re-running this skill must pick up remaining work without duplicating comments.

## Boundaries

Never handle a source branch beginning `renovate/`. Use the separate renovate sweep workflow for those merge requests.

Never merge. If a later authorized workflow merges, use `glab mr merge <iid> -R <project> --squash --remove-source-branch`. Use `--auto-merge` when it must wait for a successful pipeline. If project settings forbid squash, honor that setting and still remove the source branch.
