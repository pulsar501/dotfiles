---
name: repo-tidy
description: Clean local Git repositories, prune obsolete branches and worktrees, and rebase branches that are behind. Trigger for clean local repos, prune branches, prune worktrees, rebase my branches, or tidy repos.
---

# Repo tidy

Clean the selected local Git repositories. Do not commit. Do not run `git gc --prune=now`, `git clean`, or `git reset --hard`.

Accept explicit repository paths. Also read `REPO_ROOTS` as colon-separated search roots. If it is unset, use `$HOME/code`. Use `fd -H -t d -t f --max-depth 5 '^\.git$'` in each search root. Convert each result to its repository root. De-duplicate roots. Skip a root when `git rev-parse --show-superproject-working-tree` shows that it is a submodule. State missing search roots and skipped submodules in the report.

Use branches and worktrees unless the user asks for branches only or worktrees only. Rebase by default. Do not rebase only when the user clearly says not to.

Use one subagent for each repository batch. Run at most four at once. A subagent must not spawn subagents. Give each subagent one repository at a time and require structured results. Keep reporting and all user questions in the orchestrator. If subagents are unavailable, process repositories serially.

## GitLab optional check

Use GitLab only to identify squash-merged branches. Local Git work must continue when GitLab is unavailable.

Set `GITLAB_HOST` to `gitlab.com` when it is unset. Let `glab` read `GITLAB_TOKEN`. When the token starts with `op://`, prefix every `glab` command with `op run --`. Pass `--hostname "$GITLAB_HOST"` to every `glab api` call. Never use raw HTTP or `curl`.

Before GitLab work, check `glab`, `jq`, and `git`. Check `glab api user`. Get the username from `git config --get gitlab.user`. If absent, get `git config --get user.email`, call `glab api "users?search=<email>" --hostname "$GITLAB_HOST"`, and continue only if exactly one result matches. Stop and ask the user if no unique username is available.
For a GitLab remote, get the project ID with a read-only API request. For each candidate branch, make a GET request to `projects/:id/merge_requests?source_branch=<url-encoded-branch>&state=merged`. A nonempty result marks the branch as squash-merged. If this check, authentication, or GitLab connectivity fails, skip squash detection for that repository and state why. Do not make mutating `glab` calls.

## Per repository

1. Run `git fetch --all --prune --tags`. Find the default branch from `refs/remotes/origin/HEAD`. If it is absent, run `git remote set-head origin -a` and check again. If there is still no default branch, report the repository and skip branch deletion and rebasing.
2. Read `git worktree list --porcelain`. Record every worktree path, branch, and lock state. For each existing worktree, inspect its own `git status --porcelain`, rebase, merge, and cherry-pick state. Inspect `git stash list`; when a stash can be tied to a worktree, treat that worktree as protected. If attribution is uncertain, protect it. Never change a protected worktree. Report its reason.
3. Run `git worktree prune` to remove only metadata for missing worktree directories. Do not remove an existing worktree yet.
4. Build the obsolete-branch set. Never include the default branch, `main`, `master`, `develop`, `release/*`, `production`, `staging`, or a branch checked out in any worktree. Include a branch when its upstream is gone and it is merged into `origin/<default>`, or its GitLab merge request is merged. Also include any non-protected branch merged into `origin/<default>`. Record unmerged branches with unpushed commits or no upstream as decision items. Never auto-delete those branches.
5. For each existing non-locked worktree whose branch is obsolete and which is not protected, run `git worktree remove <path>`. Then delete the branch under the deletion rules. Report locked worktrees without changing them.
6. Delete remaining safe obsolete branches. Use `git branch -d` for branches merged into the default branch. Use `git branch -D` only for a GitLab-confirmed squash-merged branch whose local tip equals the merged MR's `sha`. If the local tip differs, the branch has newer commits; record it as a decision item. Recheck that the branch is not checked out immediately before every delete.
7. Update the default branch. If its local ref is behind `origin/<default>`, fast-forward only. Use `git merge --ff-only` or `git pull --ff-only` in its clean, unprotected worktree. If it is not checked out, update only the local ref with `git fetch origin <default>:<default>`. Do not update it when the ref cannot fast-forward.
8. Rebase each remaining feature branch unless rebasing was disabled. First compare it with its upstream. When the upstream has new commits, rebase the branch onto that upstream and keep its local commits. Then compare it with `origin/<default>`; when it is behind, rebase it onto `origin/<default>`. Do not rebase a protected worktree or a protected branch.
9. Rebase a checked-out branch only in its clean, unprotected worktree. Rebase a branch not checked out in a temporary detached worktree under a new `mktemp -d` parent. Switch that temporary worktree to the branch, rebase it, remove the temporary worktree, then remove the empty parent. Use `git rebase --update-refs` when the branch is stacked or has local downstream branches. On a conflict, run `git rebase --abort`, preserve the branch, report the conflict, and continue.
10. After every successful rebase, compare the branch with its upstream. Record each upstream that now diverges. Do not push yet.

Do not delete a protected-looking branch, the default branch, or any branch checked out in a worktree, even after user approval. Do not remove a dirty, in-progress, stashed, or locked worktree. Stop work in a repository when a required safety check cannot be completed.

## Report and decisions

Write a Markdown report to `${XDG_STATE_HOME:-$HOME/.local/state}/repo-tidy/<YYYY-MM-DD>.md`. Create its parent directory if needed. Include, for every repository: deleted branches, removed worktrees, rebased branches with old and new base, protected or skipped worktrees, conflicts, locked worktrees, unmerged branches needing a decision, GitLab detection status, and pending pushes. Print a compact equivalent summary.

After the report, ask decisions with the host question tool. Ask one multi-select question for all pending force-pushes. For unmerged or unpushed branches, ask one decision question per batch of at most four branches. Collect `keep`, `delete`, or `push` for each branch. Use a plain-text question and wait if the host has no question tool.

Execute only approved actions. Recheck all safety rules before an approved delete. Push an approved ordinary branch with its upstream or with `git push -u origin <branch>` when it has no upstream. Push an approved rebased branch only with `git push --force-with-lease --force-if-includes`. Never push an unapproved branch.

Finish with one status line per repository. Re-running must safely continue from the current repository state.
