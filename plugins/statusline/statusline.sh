#!/usr/bin/env bash
# Toolbelt status line.
# Reads the session JSON on stdin, prints up to four lines, and always exits 0.
# Config: ~/.config/toolbelt/statusline.conf (or $TOOLBELT_CONFIG).
# Env overrides: TOOLBELT_ICONS=ascii|nerd, NO_COLOR=1, TOOLBELT_WARN_1M=1,
# TOOLBELT_SEGMENTS=effort,folder,branch,pr,worktree,context,cost,duration,warning,subagents,rate_limits,
# TOOLBELT_GIT_DIRTY=0, TOOLBELT_USAGE_API=0 (0 disables the fallback OAuth usage fetch).
# Width: COLUMNS limits each line; lower-priority segments drop until it fits.

# Detached Claude OAuth usage fetcher. The render path never touches the network:
# when the payload has no rate-limit windows (e.g. Enterprise seats), it spawns
# this subcommand detached, which reads the subscription OAuth token (macOS
# Keychain or .credentials.json), queries the OAuth usage endpoint, and writes
# a normalized cache the next render reads. Always exits 0 and stays silent.
if [ "${1:-}" = "--fetch-usage" ]; then
  fetch_cache_root=${TMPDIR:-/tmp}
  fetch_cache_root=${fetch_cache_root%/}
  [ -n "$fetch_cache_root" ] || fetch_cache_root=/tmp
  fetch_cache_dir="$fetch_cache_root/claude-statusline-${UID:-0}"
  mkdir -p "$fetch_cache_dir" 2>/dev/null && chmod 700 "$fetch_cache_dir" 2>/dev/null || exit 0
  fetch_lock_dir="$fetch_cache_dir/claude-usage.lock.d"
  trap 'rmdir "$fetch_lock_dir" 2>/dev/null || true' EXIT
  if command -v python3 >/dev/null 2>&1; then
    python3 - "$fetch_cache_dir" <<'PY' || true
import hashlib
import json
import math
import os
import re
import shutil
import subprocess
import sys
import time
import unicodedata
import urllib.error
import urllib.request
from datetime import datetime, timezone

cache_dir = sys.argv[1]
usage_file = os.path.join(cache_dir, "claude-usage.json")
retry_file = os.path.join(cache_dir, "claude-usage-retry-after")
now = int(time.time())


def suppress(seconds):
    try:
        tmp = retry_file + ".tmp.%d" % os.getpid()
        with open(tmp, "w", encoding="utf-8") as handle:
            handle.write(str(now + int(seconds)))
        os.replace(tmp, retry_file)
    except OSError:
        pass


def is_number(value):
    return isinstance(value, (int, float)) and not isinstance(value, bool) and math.isfinite(value)


def clamp_pct(value):
    return min(100.0, max(0.0, float(value)))


def parse_reset_ms(value):
    if is_number(value):
        return int(value) if value > 10_000_000_000 else int(value * 1000)
    if isinstance(value, str) and value.strip():
        text = value.strip()
        try:
            numeric = float(text)
        except ValueError:
            try:
                parsed = datetime.fromisoformat(text.replace("Z", "+00:00"))
            except ValueError:
                return None
            if parsed.tzinfo is None:
                parsed = parsed.replace(tzinfo=timezone.utc)
            return int(parsed.timestamp() * 1000)
        return int(numeric) if numeric > 10_000_000_000 else int(numeric * 1000)
    return None


def map_window(raw, minutes):
    if not isinstance(raw, dict) or not is_number(raw.get("used_percentage")):
        return None
    return {
        "usedPercent": clamp_pct(raw["used_percentage"]),
        "resetsAt": parse_reset_ms(raw.get("resets_at")),
        "windowMinutes": minutes,
    }


def money_to_major(money):
    if is_number(money):
        return float(money)
    if not isinstance(money, dict) or not is_number(money.get("amount_minor")):
        return None
    exponent = money.get("exponent", 2)
    if exponent is None:
        exponent = 2
    if not isinstance(exponent, int) or isinstance(exponent, bool) or not 0 <= exponent <= 6:
        return None
    return float(money["amount_minor"]) / (10 ** exponent)


def currency_of(*values):
    for value in values:
        if isinstance(value, dict):
            currency = value.get("currency")
            if isinstance(currency, str) and currency.strip():
                return currency.strip()
    return "USD"


def map_spend(spend):
    if not isinstance(spend, dict):
        return None
    spent = money_to_major(spend.get("used"))
    limit = money_to_major(spend.get("limit"))
    cap = spend.get("cap")
    if limit is None and isinstance(cap, dict):
        limit = money_to_major(cap.get("money"))
    balance = money_to_major(spend.get("balance"))
    if limit is None and balance is None:
        return None
    if is_number(spend.get("percent")):
        spent_pct = clamp_pct(spend["percent"])
    elif spent is not None and limit is not None and limit > 0:
        spent_pct = clamp_pct(spent / limit * 100)
    else:
        spent_pct = None
    return {
        "balance": balance,
        "currency": currency_of(spend.get("used"), spend.get("limit"), cap.get("money") if isinstance(cap, dict) else None),
        "enabled": spend.get("enabled") is True,
        "spent": spent,
        "spendLimit": limit,
        "spentPercent": spent_pct,
    }


def map_legacy(extra):
    if not isinstance(extra, dict):
        return None
    limit = money_to_major({"amount_minor": extra.get("monthly_limit"), "exponent": extra.get("decimal_places")})
    if limit is None:
        return None
    spent = money_to_major({"amount_minor": extra.get("used_credits"), "exponent": extra.get("decimal_places")})
    if limit > 0 and spent is not None:
        spent_pct = clamp_pct(spent / limit * 100)
    elif is_number(extra.get("utilization")):
        spent_pct = clamp_pct(extra["utilization"])
    else:
        spent_pct = None
    return {
        "balance": None,
        "currency": currency_of(extra),
        "enabled": extra.get("is_enabled") is True,
        "spent": spent,
        "spendLimit": limit,
        "spentPercent": spent_pct,
    }


def spend_window(extra):
    if not extra or not is_number(extra.get("spentPercent")) or not is_number(extra.get("spendLimit")) or extra["spendLimit"] <= 0:
        return None
    return {"usedPercent": extra["spentPercent"], "resetsAt": None, "windowMinutes": 43200}


def normalize(data):
    if not isinstance(data, dict):
        return None
    session = map_window(data.get("five_hour"), 300)
    weekly = map_window(data.get("seven_day"), 10080)
    extra = map_spend(data.get("spend")) or map_legacy(data.get("extra_usage"))
    # Enterprise seats have no 5h/7d windows; their monthly spend cap is the only limit that binds.
    monthly = None if (session or weekly) else spend_window(extra)
    if not session and not weekly and not monthly and not extra:
        return None
    return {"fetchedAt": now * 1000, "session": session, "weekly": weekly, "monthly": monthly, "extraUsage": extra}


def oauth_candidate(text):
    try:
        data = json.loads(text)
    except (TypeError, ValueError):
        return None
    oauth = data.get("claudeAiOauth") if isinstance(data, dict) else None
    if not isinstance(oauth, dict):
        return None
    token = oauth.get("accessToken")
    if not isinstance(token, str) or not token.strip():
        return None
    expires_at = oauth.get("expiresAt")
    return (float(expires_at) if is_number(expires_at) else 0.0, token.strip())


def token_candidates():
    config_dir = os.environ.get("CLAUDE_CONFIG_DIR") or os.path.join(os.path.expanduser("~"), ".claude")
    custom = bool(os.environ.get("CLAUDE_CONFIG_DIR"))
    candidates = []
    security = shutil.which("security")
    if security:
        account_raw = os.environ.get("USER") or os.environ.get("USERNAME") or ""
        if not account_raw:
            try:
                import getpass
                account_raw = getpass.getuser()
            except Exception:
                account_raw = ""
        account = account_raw if re.fullmatch(r"[A-Za-z0-9._-]+", account_raw or "") else "claude-code-user"
        service = "Claude Code-credentials"
        if custom:
            suffix = hashlib.sha256(unicodedata.normalize("NFC", config_dir).encode("utf-8")).hexdigest()[:8]
            service = service + "-" + suffix
        try:
            result = subprocess.run(
                [security, "find-generic-password", "-s", service, "-a", account, "-w"],
                capture_output=True, text=True, timeout=3, stdin=subprocess.DEVNULL,
            )
        except (OSError, subprocess.TimeoutExpired):
            result = None
        if result is not None and result.returncode == 0 and result.stdout.strip():
            candidate = oauth_candidate(result.stdout)
            if candidate:
                candidates.append(candidate)
    try:
        with open(os.path.join(config_dir, ".credentials.json"), encoding="utf-8") as handle:
            candidate = oauth_candidate(handle.read())
    except OSError:
        candidate = None
    if candidate:
        candidates.append(candidate)
    return candidates


def fetch_data(token):
    fixture = os.environ.get("TOOLBELT_USAGE_FIXTURE_FILE")
    if fixture:
        with open(fixture, encoding="utf-8") as handle:
            return json.load(handle)
    url = os.environ.get("TOOLBELT_USAGE_URL") or "https://api.anthropic.com/api/oauth/usage"
    request = urllib.request.Request(
        url,
        headers={
            "Authorization": "Bearer " + token,
            "anthropic-beta": "oauth-2025-04-20",
            "User-Agent": "claude-code/2.1.0",
        },
        method="GET",
    )
    with urllib.request.urlopen(request, timeout=10) as response:
        return json.loads(response.read(1_000_000).decode("utf-8"))


def main():
    candidates = token_candidates()
    if not candidates:
        # API-key / Bedrock / Vertex setups have no subscription OAuth token; nothing to fetch.
        suppress(300)
        return
    token = max(candidates, key=lambda candidate: candidate[0])[1]
    try:
        data = fetch_data(token)
    except urllib.error.HTTPError as error:
        if error.code in (401, 403):
            suppress(3600)
        elif error.code == 429:
            retry_after = error.headers.get("Retry-After") if error.headers else None
            try:
                seconds = int(retry_after) if retry_after else 300
            except (TypeError, ValueError):
                seconds = 300
            suppress(max(60, min(seconds, 3600)) if seconds > 0 else 300)
        else:
            suppress(300)
        return
    except Exception:
        suppress(300)
        return
    normalized = normalize(data)
    if normalized is None:
        suppress(300)
        return
    try:
        tmp = usage_file + ".tmp.%d" % os.getpid()
        with open(tmp, "w", encoding="utf-8") as handle:
            json.dump(normalized, handle, separators=(",", ":"))
        os.replace(tmp, usage_file)
        try:
            os.remove(retry_file)
        except OSError:
            pass
    except OSError:
        suppress(300)


try:
    main()
except Exception:
    pass
PY
  fi
  exit 0
fi

input=$(cat 2>/dev/null || true)
trap 'exit 0' EXIT
TOOLBELT_SCRIPT_VERSION="0.9.4"

# Optional config file. Environment variables take precedence.
config_file=${TOOLBELT_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/toolbelt/statusline.conf}
cfg_icons=""
cfg_segments=""
cfg_git_dirty=""
cfg_warn_1m=""
cfg_color=""
cfg_usage_api=""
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
      usage_api) cfg_usage_api=$cfg_value ;;
      color) cfg_color=$cfg_value ;;
    esac
  done < "$config_file"
fi
[ -n "${TOOLBELT_ICONS+x}" ] || TOOLBELT_ICONS=${cfg_icons:-nerd}
[ -n "${TOOLBELT_SEGMENTS+x}" ] || TOOLBELT_SEGMENTS=${cfg_segments:-effort,folder,branch,pr,worktree,context,cost,duration,warning,subagents,rate_limits}
[ -n "${TOOLBELT_GIT_DIRTY+x}" ] || TOOLBELT_GIT_DIRTY=${cfg_git_dirty:-1}
[ -n "${TOOLBELT_WARN_1M+x}" ] || TOOLBELT_WARN_1M=${cfg_warn_1m:-0}
# Fallback OAuth usage fetch: default on, but only spawns when the payload
# carries no rate-limit windows. Set 0 to opt out of the network fetch entirely.
[ -n "${TOOLBELT_USAGE_API+x}" ] || TOOLBELT_USAGE_API=${cfg_usage_api:-1}
case "$TOOLBELT_USAGE_API" in 0|1) ;; *) TOOLBELT_USAGE_API=1 ;; esac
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
full_pct=0
cost_fmt="0.00"
mins=0
secs=0
transcript_path=""
session_id=""
effort=""
rate5=""
rate7=""
rate30=""
rate30_spent=""
rate30_limit=""
rate30_currency=""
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
  IFS= read -r -d '' full_pct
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
| (if $tin > 0 then (if $ctx > 0 then (($tin * 100 / $ctx) | floor | clamp0) else 0 end) elif $ctx > 0 then (($used * 100 / $ctx) | floor | clamp0) else 0 end) as $full_pct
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
    $worktree,
    $full_pct
  ]
| map(tostring + "\u0000")
| add
' <<< "$input" 2>/dev/null)

[ -n "$model" ] || model="unknown"
[ -n "$cost_fmt" ] || cost_fmt="0.00"
case "$pct" in ''|*[!0-9]*) pct=0 ;; esac
case "$ctx" in ''|*[!0-9]*) ctx=200000 ;; esac
case "$used" in ''|*[!0-9]*) used=0 ;; esac
case "$full_pct" in ''|*[!0-9]*) full_pct=0 ;; esac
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
  ICON_CTX=""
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
  # cod-window U+EB7F as UTF-8 bytes; locale-proof ($'\u...' stays literal under LC_ALL=C).
  ICON_CTX=$(printf '\356\255\277')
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

# Splits a percentage into 10-block bar parts (globals bar_filled_str/bar_empty_str).
pct_bar_parts() {
  local p=$1 filled i
  case "$p" in ''|'-'|*[!0-9-]*) p=0 ;; esac
  if [ "$p" -lt 0 ]; then p=0; fi
  if [ "$p" -gt 100 ]; then p=100; fi
  filled=$((p * 10 / 100))
  bar_filled_str=""
  bar_empty_str=""
  i=0
  while [ "$i" -lt "$filled" ]; do
    bar_filled_str="${bar_filled_str}█"
    i=$((i + 1))
  done
  while [ "$i" -lt 10 ]; do
    bar_empty_str="${bar_empty_str}░"
    i=$((i + 1))
  done
}

# Compact money for the monthly spend cap: $840, $2k, €1.2k. Empty on bad input.
money_fmt() {
  local currency=$1 amount=$2 symbol intpart frac major minor
  case "$amount" in ''|*[!0-9.]*) return 0 ;; esac
  intpart=${amount%%.*}
  case "$amount" in
    *.*) frac=${amount#*.} ;;
    *) frac="" ;;
  esac
  [ -n "$intpart" ] || intpart=0
  case "$currency" in
    USD|"") symbol='$' ;;
    EUR) symbol='€' ;;
    GBP) symbol='£' ;;
    JPY) symbol='¥' ;;
    BRL) symbol='R$' ;;
    *) symbol="${currency} " ;;
  esac
  if [ "$intpart" -ge 1000 ]; then
    major=$((intpart / 1000))
    minor=$(((intpart % 1000) / 100))
    if [ "$minor" -eq 0 ]; then
      printf '%s%sk' "$symbol" "$major"
    else
      printf '%s%s.%sk' "$symbol" "$major" "$minor"
    fi
  elif [ -n "$frac" ] && [ "$frac" != "0" ]; then
    printf '%s%s.%s' "$symbol" "$intpart" "$frac"
  else
    printf '%s%s' "$symbol" "$intpart"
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
  local file=$1 ttl=${2:-5} mtime age now
  case "$ttl" in ''|*[!0-9]*) ttl=5 ;; esac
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
  [ "$age" -ge 0 ] && [ "$age" -lt "$ttl" ]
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

# Fallback usage cache (Enterprise seats expose no payload windows). Only runs
# when the payload carried neither window; a payload window means zero network.
usage_cache="$cache_dir/claude-usage.json"
usage_retry_file="$cache_dir/claude-usage-retry-after"
usage_lock_dir="$cache_dir/claude-usage.lock.d"
if [ "${TOOLBELT_USAGE_API:-1}" = "1" ] && [ "$cache_enabled" = "1" ] \
  && has_segment rate_limits && [ -z "$rate5" ] && [ -z "$rate7" ]; then
  if [ -f "$usage_cache" ] && [ -n "$JQ_BIN" ]; then
    while IFS='|' read -r cached5 cached5_reset cached7 cached7_reset cached30 cached30_spent cached30_limit cached30_currency; do
      [ -n "$cached5" ] && { rate5=$cached5; reset5=$cached5_reset; }
      [ -n "$cached7" ] && { rate7=$cached7; reset7=$cached7_reset; }
      if [ -n "$cached30" ]; then
        rate30=$cached30
        rate30_spent=$cached30_spent
        rate30_limit=$cached30_limit
        rate30_currency=$cached30_currency
      fi
    done < <("$JQ_BIN" -r '
      def pct($v): if ($v | type) == "number" then (($v | floor) | if . < 0 then 0 elif . > 100 then 100 else . end | tostring) else "" end;
      def epoch_s($v): if ($v | type) == "number" then (($v / 1000) | floor | tostring) else "" end;
      def numstr($v): if ($v | type) == "number" then ($v | tostring) else "" end;
      def curstr($v): if ($v | type) == "string" then ($v | gsub("\\|"; "")) else "" end;
      [pct(.session.usedPercent), epoch_s(.session.resetsAt),
       pct(.weekly.usedPercent), epoch_s(.weekly.resetsAt),
       pct(.monthly.usedPercent),
       numstr(.extraUsage.spent), numstr(.extraUsage.spendLimit), curstr(.extraUsage.currency)] | join("|")
    ' "$usage_cache" 2>/dev/null)
  fi
  if ! cache_is_fresh "$usage_cache" 300; then
    usage_now=$(date +%s 2>/dev/null || true)
    case "$usage_now" in ''|*[!0-9]*) usage_now=0 ;; esac
    usage_suppressed=0
    if [ -f "$usage_retry_file" ]; then
      usage_retry_until=$(cat "$usage_retry_file" 2>/dev/null || true)
      case "$usage_retry_until" in ''|*[!0-9]*) ;; *)
        [ "$usage_now" -gt 0 ] && [ "$usage_retry_until" -gt "$usage_now" ] && usage_suppressed=1 ;;
      esac
    fi
    if [ "$usage_suppressed" = "0" ] && command -v python3 >/dev/null 2>&1; then
      usage_lock=0
      if mkdir "$usage_lock_dir" 2>/dev/null; then
        usage_lock=1
      else
        usage_lock_mtime=$(stat -c %Y "$usage_lock_dir" 2>/dev/null)
        case "$usage_lock_mtime" in ''|*[!0-9]*) usage_lock_mtime=$(stat -f %m "$usage_lock_dir" 2>/dev/null) ;; esac
        case "$usage_lock_mtime" in ''|*[!0-9]*) ;;
          *) if [ "$usage_now" -gt 0 ] && [ $((usage_now - usage_lock_mtime)) -ge 60 ]; then
               rmdir "$usage_lock_dir" 2>/dev/null && mkdir "$usage_lock_dir" 2>/dev/null && usage_lock=1
             fi ;;
        esac
      fi
      if [ "$usage_lock" = "1" ]; then
        usage_config_dir=${CLAUDE_CONFIG_DIR:-$HOME/.claude}
        if [ -f "$usage_config_dir/.credentials.json" ] || command -v security >/dev/null 2>&1; then
          nohup "$0" --fetch-usage </dev/null >/dev/null 2>&1 &
        else
          rmdir "$usage_lock_dir" 2>/dev/null || true
        fi
      fi
    fi
  fi
fi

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

bar_color=$(color_for_pct "$pct")
pct_bar_parts "$pct"
bar="${bar_filled_str}${bar_empty_str}"
pct_fmt=$(printf '%2s%%' "$pct")
cost_disp=$(printf '%6s' "\$${cost_fmt}")
if [ "$mins" -ge 60 ]; then
  dur_fmt=$(printf '%dh%02dm' $((mins / 60)) $((mins % 60)))
else
  dur_fmt=$(printf '%dm%02ds' "$mins" "$secs")
fi
# Pad so the ctx bar shares the rate bar column (nerd prefix 6 cols, ascii 8).
ctx_pad=""
if has_segment rate_limits && { [ -n "$rate5" ] || [ -n "$rate7" ] || [ -n "$rate30" ]; }; then
  if [ -n "$ICON_CTX" ]; then
    ctx_pad_n=0
  else
    ctx_pad_n=4
  fi
  ctx_pad=$(printf '%*s' "$ctx_pad_n" '')
fi
ctx_icon_txt=""
[ -n "$ICON_CTX" ] && ctx_icon_txt="${ICON_CTX} "
ctx_prefix_plain="${ctx_pad}${ctx_icon_txt}ctx "
ctx_prefix="${ctx_pad}${bar_color}${ctx_icon_txt}ctx${RESET} "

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
  local use_context=$1 use_cost=$2 use_duration=$3 use_warning=$4 use_full=$5 use_ctx_detail=$6 use_tokens=$7
  line2=""
  line2_plain=""
  if [ "$use_context" = "1" ]; then
    if [ "$use_ctx_detail" = "1" ]; then
      ctx_detail=" ac | ${used_label}/${ctx_label}"
      [ "$use_full" = "1" ] && ctx_detail="${ctx_detail} ${full_pct}% full"
    elif [ "$use_tokens" = "1" ]; then
      ctx_detail=" ${used_label}"
    else
      ctx_detail=""
    fi
    line2="${ctx_prefix}${bar_color}${bar}${RESET} ${pct_fmt}${ctx_detail}"
    line2_plain="${ctx_prefix_plain}${bar} ${pct_fmt}${ctx_detail}"
  fi
  if [ "$use_cost" = "1" ]; then
    if [ -n "$line2_plain" ]; then
      line2="${line2} | "
      line2_plain="${line2_plain} | "
    fi
    line2="${line2}${YELLOW}${cost_disp}${RESET}"
    line2_plain="${line2_plain}${cost_disp}"
  fi
  if [ "$use_duration" = "1" ]; then
    if [ -n "$line2_plain" ]; then
      line2="${line2} | "
      line2_plain="${line2_plain} | "
    fi
    line2="${line2}${ICON_TIMER} ${dur_fmt}"
    line2_plain="${line2_plain}${ICON_TIMER} ${dur_fmt}"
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
# Context detail cascades like the rate line: full suffix, then ac/denominator, then tokens.
use_full=1
use_ctx_detail=1
use_tokens=1
line2_build "$use_context" "$use_cost" "$use_duration" "$use_warning" "$use_full" "$use_ctx_detail" "$use_tokens"
while [ "${#line2_plain}" -gt "$width_limit" ]; do
  if [ "$use_duration" = "1" ]; then
    use_duration=0
  elif [ "$use_cost" = "1" ]; then
    use_cost=0
  elif [ "$use_full" = "1" ]; then
    use_full=0
  elif [ "$use_ctx_detail" = "1" ]; then
    use_ctx_detail=0
  elif [ "$use_tokens" = "1" ]; then
    use_tokens=0
  elif [ "$use_warning" = "1" ]; then
    use_warning=0
  else
    break
  fi
  line2_build "$use_context" "$use_cost" "$use_duration" "$use_warning" "$use_full" "$use_ctx_detail" "$use_tokens"
done
printf '%s\n' "$line2"

if has_segment subagents && [ -n "$sub_summary" ] && [ "${#sub_summary}" -le "$width_limit" ]; then
  printf '%s%s%s\n' "$DIM" "$sub_summary" "$RESET"
fi

# Appends one rate window at the given richness level:
#   3 = mini-bar + reset countdown (+ spent/cap money on 30d)
#   2 = mini-bar only
#   1 = text + reset countdown
#   0 = text only
rate_append() {
  local level=$1 label=$2 p=$3 resets_in=$4 color reset_txt money_spent money_limit pct_txt
  color=$(color_for_pct "$p")
  label=$(printf '%3s' "$label")
  pct_txt=$(printf '%2s%%' "$p")
  if [ -n "$rate_line" ]; then
    rate_line="${rate_line} · "
    rate_plain="${rate_plain} · "
  fi
  if [ "$level" -ge 2 ]; then
    pct_bar_parts "$p"
    rate_line="${rate_line}${color}${label} ${RESET}${color}${bar_filled_str}${RESET}${DIM}${bar_empty_str}${RESET} ${color}${pct_txt}${RESET}"
    rate_plain="${rate_plain}${label} ${bar_filled_str}${bar_empty_str} ${pct_txt}"
  else
    rate_line="${rate_line}${color}${label} ${pct_txt}${RESET}"
    rate_plain="${rate_plain}${label} ${pct_txt}"
  fi
  if [ "$level" = "3" ] || [ "$level" = "1" ]; then
    reset_txt=$(rate_reset "$resets_in")
    if [ -n "$reset_txt" ]; then
      rate_line="${rate_line} ${DIM}↻ ${reset_txt}${RESET}"
      rate_plain="${rate_plain} ↻ ${reset_txt}"
    fi
  fi
  if [ "$level" = "3" ] && [ "$label" = "30d" ] && [ -n "$rate30_spent" ] && [ -n "$rate30_limit" ]; then
    money_spent=$(money_fmt "$rate30_currency" "$rate30_spent")
    money_limit=$(money_fmt "$rate30_currency" "$rate30_limit")
    if [ -n "$money_spent" ] && [ -n "$money_limit" ]; then
      rate_line="${rate_line} ${DIM}·${RESET} ${YELLOW}${money_spent}/${money_limit}${RESET}"
      rate_plain="${rate_plain} · ${money_spent}/${money_limit}"
    fi
  fi
}

rate_build() {
  local level=$1
  rate_line=""
  rate_plain=""
  [ -n "$rate5" ] && rate_append "$level" "5h" "$rate5" "$reset5"
  [ -n "$rate7" ] && rate_append "$level" "7d" "$rate7" "$reset7"
  [ -n "$rate30" ] && rate_append "$level" "30d" "$rate30" ""
  rate_plain="${ICON_RATE} ${rate_plain}"
}

if has_segment rate_limits && { [ -n "$rate5" ] || [ -n "$rate7" ] || [ -n "$rate30" ]; }; then
  rate_build 3
  if [ "${#rate_plain}" -gt "$width_limit" ]; then
    rate_build 2
  fi
  if [ "${#rate_plain}" -gt "$width_limit" ]; then
    rate_build 1
  fi
  if [ "${#rate_plain}" -gt "$width_limit" ]; then
    rate_build 0
  fi
  if [ "${#rate_plain}" -le "$width_limit" ]; then
    printf '%s%s%s %s\n' "$DIM" "$ICON_RATE" "$RESET" "$rate_line"
  fi
fi

exit 0
