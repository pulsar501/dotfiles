#!/usr/bin/env bash
set -euo pipefail

GITLAB_HOST="${GITLAB_HOST:-gitlab.com}"
RENOVATE_SWEEP_USERNAME="${RENOVATE_SWEEP_USERNAME:?Set RENOVATE_SWEEP_USERNAME before running this script}"

if [[ "${GITLAB_TOKEN:-}" == op://* ]]; then
  exec op run -- "$0" "$@"
fi

endpoint="merge_requests?scope=all&state=opened&assignee_username=${RENOVATE_SWEEP_USERNAME}&per_page=100"
if [[ -n "${RENOVATE_AUTHOR:-}" ]]; then
  endpoint="${endpoint}&author_username=${RENOVATE_AUTHOR}"
fi

glab api --hostname "$GITLAB_HOST" --paginate "$endpoint" |
jq -c '
  def nums: split(".") | map(tonumber? // 0);
  def bump($from; $to):
    ($from | nums) as $a | ($to | nums) as $b |
    if ($a[0] // 0) != ($b[0] // 0) then 3
    elif ($a[0] // 0) == 0 and ($a[1] // 0) != ($b[1] // 0) then 3
    elif ($a[1] // 0) != ($b[1] // 0) then 2
    else 1
    end;
  def pairs:
    [(.description // "") | scan("v?([0-9]+(?:\\.[0-9]+){0,3})`?[[:space:]]*(?:->|→)[[:space:]]*`?v?([0-9]+(?:\\.[0-9]+){0,3})")];
  def update_type:
    pairs as $pairs |
    (.title | ascii_downcase) as $title |
    ((.labels // []) | map(ascii_downcase)) as $labels |
    if ($labels | index("major")) or (.source_branch | test("(^|/)major-")) then "major"
    elif ($pairs | length) > 0 then ["patch", "minor", "major"][([$pairs[] | bump(.[0]; .[1])] | max) - 1]
    elif ($title | test("lock file maintenance|digest")) or ($title | startswith("pin ")) or ($labels | index("digest")) then "patch"
    else "major"
    end;
  .[] |
  select(.source_branch | startswith("renovate/")) |
  .iid as $iid |
  pairs as $pairs |
  {
    project_id: .project_id,
    project_path: (.references.full | sub("!" + ($iid | tostring) + "$"; "")),
    iid,
    title,
    web_url,
    source_branch,
    target_branch,
    pipeline_status: (.head_pipeline.status // "none"),
    has_conflicts: (.has_conflicts // false),
    labels: (.labels // []),
    update_type: update_type,
    changes: [$pairs[] | {from: .[0], to: .[1]}] | unique
  }'
