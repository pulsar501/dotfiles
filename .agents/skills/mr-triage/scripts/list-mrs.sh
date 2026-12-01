#!/usr/bin/env bash
set -euo pipefail

GITLAB_HOST="${GITLAB_HOST:-gitlab.com}"

if [[ "${GITLAB_TOKEN:-}" == op://* ]]; then
  exec op run -- "$0" "$@"
fi

glab_api() {
  glab api --hostname "$GITLAB_HOST" "$@"
}

for command in glab jq git; do
  command -v "$command" >/dev/null
done

glab_api user >/dev/null

username="$(git config --get gitlab.user || true)"
if [[ -z "$username" ]]; then
  email="$(git config --get user.email || true)"
  if [[ -z "$email" ]]; then
    printf '%s\n' 'Set gitlab.user or user.email before running MR triage.' >&2
    exit 1
  fi
  encoded_email="$(jq -rn --arg value "$email" '$value | @uri')"
  users="$(glab_api "users?search=$encoded_email")"
  user_count="$(jq 'length' <<<"$users")"
  if [[ "$user_count" != 1 ]]; then
    printf '%s\n' 'Unable to resolve exactly one GitLab user from user.email.' >&2
    exit 1
  fi
  username="$(jq -r '.[0].username' <<<"$users")"
fi

list_role() {
  local role="$1"
  glab_api --paginate --output ndjson "merge_requests?state=opened&scope=all&${role}_username=${username}&per_page=100" |
    jq -c --arg role "$role" 'select(.source_branch | startswith("renovate/") | not) | . + {role: $role}'
}

mapfile -t merge_requests < <(
  {
    list_role author
    list_role assignee
    list_role reviewer
  } |
    jq -sc '
      group_by(.id)[] |
      {
        project_id: .[0].project_id,
        iid: .[0].iid,
        title: .[0].title,
        web_url: .[0].web_url,
        source_branch: .[0].source_branch,
        target_branch: .[0].target_branch,
        roles: ([.[].role] | unique)
      }
    ' |
    jq -c .
)

for merge_request in "${merge_requests[@]}"; do
  project_id="$(jq -r '.project_id' <<<"$merge_request")"
  iid="$(jq -r '.iid' <<<"$merge_request")"
  project="$(glab_api "projects/$project_id")"
  detail="$(glab_api "projects/$project_id/merge_requests/$iid?include_diverged_commits_count=true&include_rebase_in_progress=true")"
  approvals="$(glab_api "projects/$project_id/merge_requests/$iid/approvals")"
  discussions="$(glab_api --paginate --output ndjson "projects/$project_id/merge_requests/$iid/discussions" | jq -sc '.')"
  blocks="$(glab_api --paginate --output ndjson "projects/$project_id/merge_requests/$iid/blocks" | jq -sc '.')"
  unresolved_threads="$(jq -c '[.[] | select(any(.notes[]?; .resolvable == true and .resolved != true)) | {id, notes: [.notes[] | select(.resolvable == true and .resolved != true) | {id, body, position}]}]' <<<"$discussions")"
  discussion_excerpt="$(jq -c '[(.[] | .notes[]? | select(.system != true) | .body)] | join("\n") | .[:4000]' <<<"$discussions")"
  blocking_merge_requests="$(jq -c '[.[] | .blocking_merge_request? | select(.) | {id, iid, project_id, title, web_url, state, detailed_merge_status}]' <<<"$blocks")"
  jq -cn \
    --argjson merge_request "$merge_request" \
    --argjson project "$project" \
    --argjson detail "$detail" \
    --argjson approvals "$approvals" \
    --argjson discussion_excerpt "$discussion_excerpt" \
    --argjson unresolved_threads "$unresolved_threads" \
    --argjson blocking_merge_requests "$blocking_merge_requests" '
      {
        project: {id: $merge_request.project_id, path: $project.path_with_namespace},
        iid: $merge_request.iid,
        title: $merge_request.title,
        web_url: $merge_request.web_url,
        roles: $merge_request.roles,
        source_branch: $merge_request.source_branch,
        target_branch: $merge_request.target_branch,
        draft: ($detail.draft // false),
        detailed_merge_status: $detail.detailed_merge_status,
        has_conflicts: ($detail.has_conflicts // false),
        stale_branch: (($detail.diverged_commits_count // 0) > 0),
        rebase_in_progress: ($detail.rebase_in_progress // false),
        head_pipeline: ($detail.head_pipeline // {status: "missing"}),
        approvals: {
          approved: ($approvals.approved // false),
          approvals_required: ($approvals.approvals_required // 0),
          approvals_left: ($approvals.approvals_left // 0),
          approval_rules_left: (($approvals.approval_rules_left // []) | map({id, name, rule_type})),
          approved_by: (($approvals.approved_by // []) | map(.user.username))
        },
        unresolved_discussion_count: ($unresolved_threads | length),
        unresolved_threads: $unresolved_threads,
        discussion_excerpt: $discussion_excerpt,
        blocking_merge_requests: $blocking_merge_requests,
        description: (($detail.description // "")[:2000])
      }
    '
done
