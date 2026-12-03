#!/usr/bin/env bash
# Claude Code status line — styled after Starship catppuccin_mocha config

input=$(cat)

# ANSI colors (catppuccin_mocha palette, terminal approximations)
lavender='\033[38;2;180;190;254m'   # directory
peach='\033[38;2;250;179;135m'      # git
teal='\033[38;2;148;226;213m'       # model
blue='\033[38;2;137;180;250m'       # effort / limits
green='\033[38;2;166;227;161m'      # context ok
yellow='\033[38;2;249;226;175m'     # context mid
red='\033[38;2;243;139;168m'        # context high
subtext0='\033[38;2;166;173;200m'   # dimmed separators
reset='\033[0m'

sep="${subtext0} | ${reset}"

# 1. Directory: absolute path, replace $HOME with ~
cwd=$(echo "$input" | jq -r '.cwd')
cwd_display="${cwd/#$HOME/\~}"
dir_str="${lavender} ${cwd_display}${reset}"

# 2. Model + effort level
model=$(echo "$input" | jq -r '.model.display_name // .model.id // empty')
effort=$(echo "$input" | jq -r '.effort.level // empty')
model_str=""
if [ -n "$model" ]; then
  model_str="${teal}󱙺 ${model}${reset}"
  if [ -n "$effort" ]; then
    model_str="${model_str} ${blue} ${effort}${reset}"
  fi
fi

# 3. Context usage
used_pct=$(echo "$input" | jq -r '.context_window.used_percentage // empty')
ctx_str=""
if [ -n "$used_pct" ]; then
  pct_int=$(printf '%.0f' "$used_pct")
  if [ "$pct_int" -ge 80 ]; then
    ctx_color="$red"
  elif [ "$pct_int" -ge 50 ]; then
    ctx_color="$yellow"
  else
    ctx_color="$green"
  fi
  ctx_str="${ctx_color}󰾆 ${pct_int}%${reset}"
fi

# 4. Session (5h) and weekly (7d) rate limits + reset time
five_pct=$(echo "$input" | jq -r '.rate_limits.five_hour.used_percentage // empty')
five_resets=$(echo "$input" | jq -r '.rate_limits.five_hour.resets_at // empty')
week_pct=$(echo "$input" | jq -r '.rate_limits.seven_day.used_percentage // empty')
limits_str=""
reset_str=""
if [ -n "$five_pct" ] || [ -n "$week_pct" ]; then
  parts=""
  if [ -n "$five_pct" ]; then
    parts="$(printf '') $(printf '%.0f' "$five_pct")%"
  fi
  if [ -n "$week_pct" ]; then
    week_fmt="$(printf '') $(printf '%.0f' "$week_pct")%"
    parts="${parts:+$parts }${week_fmt}"
  fi
  limits_str="${blue}${parts}${reset}"
fi
if [ -n "$five_resets" ] && [ "$five_resets" != "0" ] && [ "$five_resets" != "null" ]; then
  five_resets_int=$(printf '%.0f' "$five_resets" 2>/dev/null)
  now=$(date +%s)
  if [ -n "$five_resets_int" ] && [ "$five_resets_int" -gt "$now" ] 2>/dev/null; then
    secs_left=$(( five_resets_int - now ))
    hrs=$(( secs_left / 3600 ))
    mins=$(( (secs_left % 3600) / 60 ))
    reset_str="${subtext0}󰑐 ${hrs}h ${mins}m${reset}"
  fi
fi

# 5. Git repo name + branch (from workspace.repo and git)
repo_name=$(echo "$input" | jq -r '.workspace.repo.name // empty')
branch=""
git_status_str=""
if git -C "$cwd" rev-parse --git-dir >/dev/null 2>&1; then
  branch=$(git -C "$cwd" symbolic-ref --short HEAD 2>/dev/null || git -C "$cwd" rev-parse --short HEAD 2>/dev/null)
  # Gather status flags
  flags=""
  status_out=$(git -C "$cwd" status --porcelain 2>/dev/null)
  [ -n "$(echo "$status_out" | grep -E '^[MADRCU]')" ] && flags="${flags}+"
  [ -n "$(echo "$status_out" | grep -E '^\?')" ] && flags="${flags}?"
  [ -n "$(echo "$status_out" | grep -E '^.[MD]')" ] && flags="${flags}!"
  # Ahead/behind
  ahead=$(git -C "$cwd" rev-list --count @{u}..HEAD 2>/dev/null)
  behind=$(git -C "$cwd" rev-list --count HEAD..@{u} 2>/dev/null)
  [ "${ahead:-0}" -gt 0 ] 2>/dev/null && flags="${flags}⇡${ahead}"
  [ "${behind:-0}" -gt 0 ] 2>/dev/null && flags="${flags}⇣${behind}"
  [ -n "$flags" ] && git_status_str=" [${flags}]"
fi
git_str=""
if [ -n "$branch" ]; then
  if [ -n "$repo_name" ]; then
    git_str="${peach}$(printf '') ${repo_name} $(printf '')${branch}${git_status_str}${reset}"
  else
    git_str="${peach}$(printf '') ${branch}${git_status_str}${reset}"
  fi
fi

# Assemble output in requested order
line="$dir_str"

[ -n "$model_str" ]  && line="${line}${sep}${model_str}"
[ -n "$ctx_str" ]    && line="${line}${sep}${ctx_str}"
[ -n "$limits_str" ] && line="${line}${sep}${limits_str}"
[ -n "$reset_str" ]  && line="${line}${sep}${reset_str}"
[ -n "$git_str" ]    && line="${line}${sep}${git_str}"

printf "%b\n" "$line"
