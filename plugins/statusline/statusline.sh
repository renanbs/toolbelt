#!/usr/bin/env bash
# Toolbelt status line.
# Reads the session JSON on stdin, prints up to four lines, and always exits 0.
# Config: ~/.config/toolbelt/statusline.conf (or $TOOLBELT_CONFIG).
# Env overrides: TOOLBELT_ICONS=ascii|nerd, NO_COLOR=1, TOOLBELT_WARN_1M=1,
# TOOLBELT_SEGMENTS=effort,folder,branch,pr,worktree,context,cost,duration,warning,subagents,rate_limits,
# TOOLBELT_GIT_DIRTY=0.
# Width: COLUMNS limits each line; lower-priority segments drop until it fits.

input=$(cat 2>/dev/null || true)
trap 'exit 0' EXIT
TOOLBELT_SCRIPT_VERSION="0.7.0"

# Optional config file. Environment variables take precedence.
config_file=${TOOLBELT_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/toolbelt/statusline.conf}
cfg_icons=""
cfg_segments=""
cfg_git_dirty=""
cfg_warn_1m=""
cfg_color=""
if [ -f "$config_file" ]; then
  while IFS='=' read -r cfg_key cfg_value || [ -n "$cfg_key" ]; do
    cfg_key=${cfg_key%$'\r'}
    cfg_value=${cfg_value%$'\r'}
    case "$cfg_key" in
      ''|'#'*) continue ;;
      icons) cfg_icons=$cfg_value ;;
      segments) cfg_segments=$cfg_value ;;
      git_dirty) cfg_git_dirty=$cfg_value ;;
      warn_1m) cfg_warn_1m=$cfg_value ;;
      color) cfg_color=$cfg_value ;;
    esac
  done < "$config_file"
fi
[ -n "${TOOLBELT_ICONS+x}" ] || TOOLBELT_ICONS=${cfg_icons:-nerd}
[ -n "${TOOLBELT_SEGMENTS+x}" ] || TOOLBELT_SEGMENTS=${cfg_segments:-effort,folder,branch,pr,worktree,context,cost,duration,warning,subagents,rate_limits}
[ -n "${TOOLBELT_GIT_DIRTY+x}" ] || TOOLBELT_GIT_DIRTY=${cfg_git_dirty:-1}
[ -n "${TOOLBELT_WARN_1M+x}" ] || TOOLBELT_WARN_1M=${cfg_warn_1m:-0}
if [ -z "${NO_COLOR+x}" ] && [ "$cfg_color" = "never" ]; then
  NO_COLOR=1
fi
max_cols=${COLUMNS:-120}
case "$max_cols" in ''|*[!0-9]*) max_cols=120 ;; esac
width_limit=$max_cols
[ "$width_limit" -gt 4 ] && width_limit=$((width_limit - 4))
[ "$width_limit" -lt 1 ] && width_limit=1

# Parse the payload with jq and emit NUL-separated fields. Missing or
# malformed fields fall back to neutral values instead of breaking the line.
model="unknown"
dir=""
pct=0
ctx=200000
used=0
cost_fmt="0.00"
mins=0
secs=0
transcript_path=""
session_id=""
effort=""
rate5=""
rate7=""
reset5=""
reset7=""
pr_number=""
worktree=""

JQ_BIN=$(command -v jq 2>/dev/null || true)

{
  IFS= read -r -d '' model
  IFS= read -r -d '' dir
  IFS= read -r -d '' pct
  IFS= read -r -d '' ctx
  IFS= read -r -d '' used
  IFS= read -r -d '' cost_fmt
  IFS= read -r -d '' mins
  IFS= read -r -d '' secs
  IFS= read -r -d '' transcript_path
  IFS= read -r -d '' session_id
  IFS= read -r -d '' effort
  IFS= read -r -d '' rate5
  IFS= read -r -d '' rate7
  IFS= read -r -d '' reset5
  IFS= read -r -d '' reset7
  IFS= read -r -d '' pr_number
  IFS= read -r -d '' worktree
} < <("$JQ_BIN" -j '
def text: if type == "string" then gsub("\u0000"; "") else "" end;
def line_text: text | gsub("[\r\n]"; " ");
def num($fallback): if type == "number" then . else $fallback end;
def clamp0: if . < 0 then 0 else . end;
. as $d
| ($d.model.display_name | line_text | gsub("^\\s+|\\s+$"; "")) as $model_raw
| (if $model_raw == "" then "unknown" else $model_raw end) as $model
| ($d.workspace.current_dir | line_text) as $dir_ws
| ($d.cwd | line_text) as $dir_cwd
| (if $dir_ws != "" then $dir_ws else $dir_cwd end) as $dir
| (($d.context_window.used_percentage // 0) | num(0) | floor | clamp0) as $pct
| (($d.context_window.context_window_size // 200000) | num(200000) | floor) as $ctx_raw
| (if $ctx_raw < 0 then 200000 else $ctx_raw end) as $ctx
| (($d.context_window.total_input_tokens // 0) | num(0)) as $tin
| (($d.context_window.total_output_tokens // 0) | num(0)) as $tout
| (if ($tin + $tout) > 0 then ($tin + $tout)
   else
     (($d.context_window.current_usage.input_tokens // 0) | num(0))
     + (($d.context_window.current_usage.output_tokens // 0) | num(0))
     + (($d.context_window.current_usage.cache_creation_input_tokens // 0) | num(0))
     + (($d.context_window.current_usage.cache_read_input_tokens // 0) | num(0))
   end) as $used_raw
| (if $used_raw > 0 then ($used_raw | floor | clamp0)
   else (($pct * $ctx / 100) | floor | clamp0) end) as $used
| (($d.cost.total_cost_usd // 0) | num(0)) as $cost_raw
| (if $cost_raw < 0 then 0 else $cost_raw end) as $cost
| (($d.cost.total_duration_ms // 0) | num(0) | floor | clamp0) as $duration
| (($cost * 100) | round) as $cents
| (($cents / 100) | floor) as $cost_int
| (($cents % 100) | floor) as $cost_frac
| (($duration / 60000) | floor | tostring) as $mins
| ((($duration % 60000) / 1000) | floor | tostring) as $secs
| ($d.transcript_path | text) as $transcript
| ($d.session_id | text) as $session
| ($d.effort.level | line_text | gsub("^\\s+|\\s+$"; "")) as $effort
| (if ($d.rate_limits.five_hour.used_percentage | type) == "number" then ($d.rate_limits.five_hour.used_percentage | floor | clamp0 | tostring) else "" end) as $rate5
| (if ($d.rate_limits.seven_day.used_percentage | type) == "number" then ($d.rate_limits.seven_day.used_percentage | floor | clamp0 | tostring) else "" end) as $rate7
| (if ($d.rate_limits.five_hour.resets_at | type) == "number" then ($d.rate_limits.five_hour.resets_at | floor | tostring) else "" end) as $reset5
| (if ($d.rate_limits.seven_day.resets_at | type) == "number" then ($d.rate_limits.seven_day.resets_at | floor | tostring) else "" end) as $reset7
| (if ($d.pr.number | type) == "number" then ($d.pr.number | floor | tostring)
   elif ($d.pr.number | type) == "string" then ($d.pr.number | line_text)
   else "" end) as $pr
| (($d.workspace.git_worktree // $d.worktree.name // "") | line_text) as $worktree
| [
    $model,
    $dir,
    ($pct | tostring),
    ($ctx | tostring),
    ($used | tostring),
    "\($cost_int).\(if $cost_frac < 10 then "0" else "" end)\($cost_frac)",
    $mins,
    $secs,
    $transcript,
    $session,
    $effort,
    $rate5,
    $rate7,
    $reset5,
    $reset7,
    $pr,
    $worktree
  ]
| map(tostring + "\u0000")
| add
' <<< "$input" 2>/dev/null)

[ -n "$model" ] || model="unknown"
[ -n "$cost_fmt" ] || cost_fmt="0.00"
case "$pct" in ''|*[!0-9]*) pct=0 ;; esac
case "$ctx" in ''|*[!0-9]*) ctx=200000 ;; esac
case "$used" in ''|*[!0-9]*) used=0 ;; esac
case "$mins" in ''|*[!0-9]*) mins=0 ;; esac
case "$secs" in ''|*[!0-9]*) secs=0 ;; esac
if [ -z "$dir" ]; then
  dir=$PWD
fi

ESC=$'\033'
if [ -n "${NO_COLOR:-}" ]; then
  RESET=""
  CYAN=""
  MAGENTA=""
  GREEN=""
  YELLOW=""
  RED=""
  DIM=""
else
  RESET="${ESC}[0m"
  CYAN="${ESC}[36m"
  MAGENTA="${ESC}[35m"
  GREEN="${ESC}[32m"
  YELLOW="${ESC}[33m"
  RED="${ESC}[31m"
  DIM="${ESC}[2m"
fi

if [ "${TOOLBELT_ICONS:-nerd}" = "ascii" ]; then
  ICON_FOLDER="dir:"
  ICON_BRANCH="git:"
  ICON_EFFORT="effort:"
  ICON_TIMER="t:"
  ICON_WARN="!"
  ICON_SUB="->"
  ICON_RATE="rl:"
  ICON_PR="pr:"
  ICON_WORKTREE="wt:"
else
  ICON_FOLDER=""
  ICON_BRANCH=""
  ICON_EFFORT="󰧑"
  ICON_TIMER=""
  ICON_WARN=""
  ICON_SUB="↳"
  ICON_RATE="󰔟"
  ICON_PR=""
  ICON_WORKTREE=""
fi

has_segment() {
  case ",${TOOLBELT_SEGMENTS}," in
    *",$1,"*) return 0 ;;
    *) return 1 ;;
  esac
}

color_for_pct() {
  local p=$1
  if [ "$p" -ge 90 ]; then
    printf '%s' "$RED"
  elif [ "$p" -ge 70 ]; then
    printf '%s' "$YELLOW"
  else
    printf '%s' "$GREEN"
  fi
}

rate_reset() {
  local reset=$1 now secs days hours mins
  case "$reset" in ''|*[!0-9]*) return 0 ;; esac
  now=$(date +%s 2>/dev/null)
  case "$now" in ''|*[!0-9]*) return 0 ;; esac
  secs=$((reset - now))
  [ "$secs" -gt 0 ] || return 0
  days=$((secs / 86400))
  hours=$(((secs % 86400) / 3600))
  mins=$(((secs % 3600) / 60))
  if [ "$days" -gt 0 ]; then
    printf '%sd%sh' "$days" "$hours"
  elif [ "$hours" -gt 0 ]; then
    printf '%sh%sm' "$hours" "$mins"
  else
    printf '%sm' "$mins"
  fi
}

folder=$dir
while [ "${folder%/}" != "$folder" ] && [ "$folder" != "/" ]; do
  folder=${folder%/}
done
folder=${folder##*/}
[ -n "$folder" ] || folder="/"

compact_tokens() {
  local n=$1 major minor
  if [ "$n" -ge 1000000 ]; then
    major=$((n / 1000000))
    minor=$(( (n % 1000000) / 100000 ))
    if [ "$minor" -eq 0 ]; then
      printf '%sM' "$major"
    else
      printf '%s.%sM' "$major" "$minor"
    fi
  elif [ "$n" -ge 1000 ]; then
    major=$((n / 1000))
    minor=$(( (n % 1000) / 100 ))
    if [ "$minor" -eq 0 ]; then
      printf '%sK' "$major"
    else
      printf '%s.%sK' "$major" "$minor"
    fi
  else
    printf '%s' "$n"
  fi
}

ctx_label=$(compact_tokens "$ctx")
used_label=$(compact_tokens "$used")

# 5-second on-disk caches. The sub-agent cache is keyed by session_id.
cache_root=${TMPDIR:-/tmp}
cache_root=${cache_root%/}
[ -n "$cache_root" ] || cache_root=/tmp
cache_dir="$cache_root/claude-statusline-${UID:-0}"
cache_enabled=1
mkdir -p "$cache_dir" 2>/dev/null && chmod 700 "$cache_dir" 2>/dev/null || cache_enabled=0

if [ "$cache_enabled" = "1" ]; then
  cleanup_marker="$cache_dir/.last-cleanup"
  now=$(date +%s 2>/dev/null || true)
  last=$(cat "$cleanup_marker" 2>/dev/null || true)
  case "$now" in ''|*[!0-9]*) now=0 ;; esac
  case "$last" in ''|*[!0-9]*) last=0 ;; esac
  if [ "$now" -gt 0 ] && [ $((now - last)) -gt 86400 ]; then
    find "$cache_dir" -type f -mtime +7 ! -name '.last-cleanup' -delete 2>/dev/null || true
    printf '%s' "$now" > "$cleanup_marker" 2>/dev/null || true
  fi
fi

cache_is_fresh() {
  local file=$1 mtime age now
  [ -f "$file" ] || return 1
  mtime=$(stat -c %Y "$file" 2>/dev/null)
  case "$mtime" in
    ''|*[!0-9]*) mtime=$(stat -f %m "$file" 2>/dev/null) ;;
  esac
  case "$mtime" in
    ''|*[!0-9]*) return 1 ;;
  esac
  now=$(date +%s 2>/dev/null)
  case "$now" in
    ''|*[!0-9]*) return 1 ;;
  esac
  age=$((now - mtime))
  [ "$age" -ge 0 ] && [ "$age" -lt 5 ]
}

cache_write() {
  local file=$1 value=$2 tmp
  [ -n "$file" ] || return 1
  tmp="${file}.$$"
  if printf '%s' "$value" > "$tmp" 2>/dev/null && mv -f "$tmp" "$file" 2>/dev/null; then
    return 0
  fi
  rm -f "$tmp" 2>/dev/null
  return 1
}

branch=""
dirty=""
branch_cache=""
if has_segment branch; then
  if [ "$cache_enabled" = "1" ]; then
    branch_key=$(printf '%s' "$dir" | cksum 2>/dev/null | awk '{print $1}')
    case "$branch_key" in
      ''|*[!0-9]*) branch_key="" ;;
    esac
    if [ -n "$branch_key" ]; then
      branch_cache="$cache_dir/branch-$branch_key"
    fi
  fi
  if [ -n "$branch_cache" ] && cache_is_fresh "$branch_cache"; then
    IFS=$'\t' read -r branch dirty < "$branch_cache" || true
  else
    branch=$(git -C "$dir" branch --show-current 2>/dev/null || true)
    dirty=""
    if [ -n "$branch" ] && [ "${TOOLBELT_GIT_DIRTY:-1}" != "0" ]; then
      dirty_count=$(git -C "$dir" status --porcelain 2>/dev/null | wc -l | tr -d ' ')
      case "$dirty_count" in ''|*[!0-9]*) dirty_count=0 ;; esac
      if [ "$dirty_count" -gt 0 ]; then
        dirty="*${dirty_count}"
      fi
    fi
    if [ -n "$branch_cache" ]; then
      cache_write "$branch_cache" "${branch}"$'\t'"${dirty}"
    fi
  fi
fi

sub_summary=""
if has_segment subagents && [ -n "$transcript_path" ]; then
  sub_dir="${transcript_path%.jsonl}/subagents"
  sub_cache=""
  if [ "$cache_enabled" = "1" ] && [ -n "$session_id" ]; then
    safe_session=$(printf '%s' "$session_id" | tr -c 'A-Za-z0-9._-' '_' 2>/dev/null)
    if [ -n "$safe_session" ]; then
      sub_cache="$cache_dir/subagents-$safe_session"
    fi
  fi
  if [ -n "$sub_cache" ] && cache_is_fresh "$sub_cache"; then
    sub_summary=$(cat "$sub_cache" 2>/dev/null || true)
  else
    if [ -d "$sub_dir" ] && command -v python3 >/dev/null 2>&1; then
      sub_summary=$(python3 - "$sub_dir" <<'PY' 2>/dev/null
import json, os, sys

def tokens_in(usage):
    total = 0
    if isinstance(usage, dict):
        for key in ("input_tokens", "output_tokens", "cache_creation_input_tokens", "cache_read_input_tokens"):
            value = usage.get(key, 0)
            if isinstance(value, (int, float)) and not isinstance(value, bool):
                total += int(value)
    return total

directory = sys.argv[1]
families = {}
try:
    paths = [entry.path for entry in os.scandir(directory) if entry.name.endswith(".jsonl") and entry.is_file()]
except OSError:
    paths = []
for path in paths:
    last_model = None
    by_id = {}
    no_id_total = 0
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as handle:
            for line in handle:
                line = line.strip()
                if not line:
                    continue
                try:
                    entry = json.loads(line)
                except Exception:
                    continue
                if not isinstance(entry, dict):
                    continue
                message = entry.get("message")
                if not isinstance(message, dict):
                    continue
                model = message.get("model")
                if not isinstance(model, str) or not model:
                    continue
                if model.strip().lower() == "<synthetic>":
                    continue
                if entry.get("type") != "assistant" and message.get("role") != "assistant":
                    continue
                last_model = model
                tokens = tokens_in(message.get("usage"))
                message_id = message.get("id")
                if isinstance(message_id, str) and message_id:
                    by_id[message_id] = max(by_id.get(message_id, 0), tokens)
                else:
                    no_id_total += tokens
    except Exception:
        continue
    if last_model is None:
        continue
    total = sum(by_id.values()) + no_id_total
    lowered = last_model.lower()
    if "opus" in lowered:
        family = "Opus"
    elif "sonnet" in lowered:
        family = "Sonnet"
    elif "haiku" in lowered:
        family = "Haiku"
    else:
        family = last_model
    count, summed = families.get(family, (0, 0))
    families[family] = (count + 1, summed + total)

parts = []
for family in sorted(families, key=lambda name: name.lower()):
    count, summed = families[family]
    amount = f"{summed / 1000:.1f}K tok" if summed >= 1000 else f"{summed} tok"
    parts.append(f"{family} x{count} ({amount})")

if parts:
    sys.stdout.buffer.write(("↳ sub-agents: " + ", ".join(parts)).encode("utf-8", "replace") + b"\n")
PY
)
    fi
    if [ -n "$sub_cache" ]; then
      cache_write "$sub_cache" "$sub_summary"
    fi
  fi
fi

if [ -n "$sub_summary" ] && [ "$ICON_SUB" != "↳" ]; then
  sub_summary="${ICON_SUB} ${sub_summary#↳ }"
fi

warn=""
warn_plain=""
if [ "${TOOLBELT_WARN_1M:-0}" = "1" ] && [ "$ctx" -eq 1000000 ]; then
  warn="${YELLOW}${ICON_WARN} 1M context${RESET}"
  warn_plain="${ICON_WARN} 1M context"
fi

if [ "$pct" -ge 90 ]; then
  bar_color=$RED
elif [ "$pct" -ge 70 ]; then
  bar_color=$YELLOW
else
  bar_color=$GREEN
fi
bar_pct=$pct
if [ "$bar_pct" -gt 100 ]; then
  bar_pct=100
fi
filled=$((bar_pct * 10 / 100))
if [ "$filled" -gt 10 ]; then
  filled=10
fi
if [ "$filled" -lt 0 ]; then
  filled=0
fi
bar=""
i=0
while [ "$i" -lt 10 ]; do
  if [ "$i" -lt "$filled" ]; then
    bar="${bar}█"
  else
    bar="${bar}░"
  fi
  i=$((i + 1))
done

line1_build() {
  local use_effort=$1 use_folder=$2 use_branch=$3 use_pr=$4 use_worktree=$5
  line1="${CYAN}[${model}]${RESET}"
  line1_plain="[${model}]"
  if [ "$use_effort" = "1" ]; then
    line1="${line1} ${MAGENTA}${ICON_EFFORT} ${effort}${RESET}"
    line1_plain="${line1_plain} ${ICON_EFFORT} ${effort}"
  fi
  if [ "$use_folder" = "1" ]; then
    line1="${line1} ${ICON_FOLDER} ${folder}"
    line1_plain="${line1_plain} ${ICON_FOLDER} ${folder}"
  fi
  if [ "$use_branch" = "1" ]; then
    line1="${line1} | ${ICON_BRANCH} ${branch}${dirty}"
    line1_plain="${line1_plain} | ${ICON_BRANCH} ${branch}${dirty}"
  fi
  if [ "$use_pr" = "1" ]; then
    line1="${line1} | ${ICON_PR} #${pr_number}"
    line1_plain="${line1_plain} | ${ICON_PR} #${pr_number}"
  fi
  if [ "$use_worktree" = "1" ]; then
    line1="${line1} | ${ICON_WORKTREE} ${worktree}"
    line1_plain="${line1_plain} | ${ICON_WORKTREE} ${worktree}"
  fi
}

pr_number=${pr_number#\#}
use_effort=0
has_segment effort && [ -n "$effort" ] && use_effort=1
use_folder=0
has_segment folder && use_folder=1
use_branch=0
has_segment branch && [ -n "$branch" ] && use_branch=1
use_pr=0
has_segment pr && [ -n "$pr_number" ] && use_pr=1
use_worktree=0
has_segment worktree && [ -n "$worktree" ] && use_worktree=1
line1_build "$use_effort" "$use_folder" "$use_branch" "$use_pr" "$use_worktree"
while [ "${#line1_plain}" -gt "$width_limit" ]; do
  if [ "$use_worktree" = "1" ]; then
    use_worktree=0
  elif [ "$use_pr" = "1" ]; then
    use_pr=0
  elif [ "$use_branch" = "1" ]; then
    use_branch=0
  elif [ "$use_effort" = "1" ]; then
    use_effort=0
  else
    break
  fi
  line1_build "$use_effort" "$use_folder" "$use_branch" "$use_pr" "$use_worktree"
done
printf '%s\n' "$line1"

line2_build() {
  local use_context=$1 use_cost=$2 use_duration=$3 use_warning=$4
  line2=""
  line2_plain=""
  if [ "$use_context" = "1" ]; then
    line2="${bar_color}${bar}${RESET} ${pct}% ${used_label}/${ctx_label}"
    line2_plain="${bar} ${pct}% ${used_label}/${ctx_label}"
  fi
  if [ "$use_cost" = "1" ]; then
    if [ -n "$line2_plain" ]; then
      line2="${line2} | "
      line2_plain="${line2_plain} | "
    fi
    line2="${line2}${YELLOW}\$${cost_fmt}${RESET}"
    line2_plain="${line2_plain}\$${cost_fmt}"
  fi
  if [ "$use_duration" = "1" ]; then
    if [ -n "$line2_plain" ]; then
      line2="${line2} | "
      line2_plain="${line2_plain} | "
    fi
    line2="${line2}${ICON_TIMER}  ${mins}m ${secs}s"
    line2_plain="${line2_plain}${ICON_TIMER}  ${mins}m ${secs}s"
  fi
  if [ "$use_warning" = "1" ]; then
    if [ -n "$line2_plain" ]; then
      line2="${line2} | "
      line2_plain="${line2_plain} | "
    fi
    line2="${line2}${warn}"
    line2_plain="${line2_plain}${warn_plain}"
  fi
}

use_context=0
has_segment context && use_context=1
use_cost=0
has_segment cost && use_cost=1
use_duration=0
has_segment duration && use_duration=1
use_warning=0
has_segment warning && [ -n "$warn" ] && use_warning=1
line2_build "$use_context" "$use_cost" "$use_duration" "$use_warning"
while [ "${#line2_plain}" -gt "$width_limit" ]; do
  if [ "$use_duration" = "1" ]; then
    use_duration=0
  elif [ "$use_cost" = "1" ]; then
    use_cost=0
  elif [ "$use_warning" = "1" ]; then
    use_warning=0
  else
    break
  fi
  line2_build "$use_context" "$use_cost" "$use_duration" "$use_warning"
done
printf '%s\n' "$line2"

if has_segment subagents && [ -n "$sub_summary" ] && [ "${#sub_summary}" -le "$width_limit" ]; then
  printf '%s%s%s\n' "$DIM" "$sub_summary" "$RESET"
fi

rate_build() {
  local with_resets=$1 reset
  rate_line=""
  rate_plain=""
  if [ -n "$rate5" ]; then
    rate_line="$(color_for_pct "$rate5")5h ${rate5}%${RESET}"
    rate_plain="5h ${rate5}%"
    if [ "$with_resets" = "1" ]; then
      reset=$(rate_reset "$reset5")
      if [ -n "$reset" ]; then
        rate_line="${rate_line} ${DIM}↻ ${reset}${RESET}"
        rate_plain="${rate_plain} ↻ ${reset}"
      fi
    fi
  fi
  if [ -n "$rate7" ]; then
    if [ -n "$rate_line" ]; then
      rate_line="${rate_line} · "
      rate_plain="${rate_plain} · "
    fi
    rate_line="${rate_line}$(color_for_pct "$rate7")7d ${rate7}%${RESET}"
    rate_plain="${rate_plain}7d ${rate7}%"
    if [ "$with_resets" = "1" ]; then
      reset=$(rate_reset "$reset7")
      if [ -n "$reset" ]; then
        rate_line="${rate_line} ${DIM}↻ ${reset}${RESET}"
        rate_plain="${rate_plain} ↻ ${reset}"
      fi
    fi
  fi
  rate_plain="${ICON_RATE} ${rate_plain}"
}

if has_segment rate_limits && { [ -n "$rate5" ] || [ -n "$rate7" ]; }; then
  rate_build 1
  if [ "${#rate_plain}" -gt "$width_limit" ]; then
    rate_build 0
  fi
  if [ "${#rate_plain}" -le "$width_limit" ]; then
    printf '%s%s%s %s\n' "$DIM" "$ICON_RATE" "$RESET" "$rate_line"
  fi
fi

exit 0
