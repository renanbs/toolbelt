#!/usr/bin/env bash
# Diagnose a Toolbelt status-line installation.
set -u

PLUGIN_ROOT=$(cd "$(dirname "$0")/.." && pwd)
CONFIG_DIR=${CLAUDE_CONFIG_DIR:-$HOME/.claude}
if [ -d "$CONFIG_DIR" ]; then
  resolved_config_dir=$(cd "$CONFIG_DIR" && pwd) && CONFIG_DIR=$resolved_config_dir
fi
TARGET="$CONFIG_DIR/statusline-toolbelt.sh"
SETTINGS="$CONFIG_DIR/settings.json"
CONFIG_FILE=${TOOLBELT_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/toolbelt/statusline.conf}
VERSION=$(jq -r '.version // "unknown"' "$PLUGIN_ROOT/.claude-plugin/plugin.json" 2>/dev/null || true)
[ -n "$VERSION" ] || VERSION=unknown

json=0
for arg in "$@"; do
  case "$arg" in
    --json) json=1 ;;
    -h|--help)
      printf 'usage: doctor.sh [--json]\n'
      exit 0
      ;;
    *)
      printf 'usage: doctor.sh [--json]\n' >&2
      exit 2
      ;;
  esac
done

pass=0
warn=0
fail=0
json_checks=""

json_escape() {
  local s=$1
  s=${s//\\/\\\\}
  s=${s//\"/\\\"}
  s=${s//$'\n'/\\n}
  s=${s//$'\t'/\\t}
  printf '%s' "$s"
}

record() {
  local status=$1 name=$2 message=$3 label
  case "$status" in
    pass) pass=$((pass + 1)); label=PASS ;;
    warn) warn=$((warn + 1)); label=WARN ;;
    fail) fail=$((fail + 1)); label=FAIL ;;
  esac
  if [ "$json" = "1" ]; then
    [ -z "$json_checks" ] || json_checks="$json_checks,"
    json_checks="${json_checks}{\"name\":\"$(json_escape "$name")\",\"status\":\"$status\",\"message\":\"$(json_escape "$message")\"}"
  else
    printf '%s %s\n' "$label" "$message"
  fi
}

ok()   { record pass "$1" "$2"; }
note() { record warn "$1" "$2"; }
bad()  { record fail "$1" "$2"; }

if [ "$json" != "1" ]; then
  printf 'Toolbelt status line doctor\n'
  printf 'version: %s\n' "$VERSION"
  printf 'config:  %s\n' "$CONFIG_DIR"
  printf 'target:  %s\n\n' "$TARGET"
fi

if ! command -v jq >/dev/null 2>&1; then
  bad jq "jq is not installed"
else
  ok jq "jq is available"
fi

if ! command -v python3 >/dev/null 2>&1; then
  bad python3 "python3 is not installed (sub-agent summaries need it)"
else
  ok python3 "python3 is available"
fi

if command -v git >/dev/null 2>&1; then
  ok git "git is available"
else
  note git "git is not installed (branch and dirty markers will be empty)"
fi

if [ ! -f "$SETTINGS" ]; then
  bad settings "settings.json not found at $SETTINGS"
elif ! jq empty "$SETTINGS" >/dev/null 2>&1; then
  bad settings "settings.json is not valid JSON"
else
  ok settings "settings.json is valid JSON"
  command_value=$(jq -r '.statusLine.command // empty' "$SETTINGS" 2>/dev/null || true)
  if [ "$command_value" = "$TARGET" ]; then
    ok statusline "statusLine points at $TARGET"
  else
    bad statusline "statusLine.command is '${command_value:-<empty>}', expected '$TARGET'"
  fi
  refresh=$(jq -r '.statusLine.refreshInterval // empty' "$SETTINGS" 2>/dev/null || true)
  if [ "$refresh" = "5" ]; then
    ok refresh_interval "refreshInterval is 5 seconds"
  elif [ -n "$refresh" ]; then
    note refresh_interval "refreshInterval is $refresh, not 5"
  else
    note refresh_interval "refreshInterval is not set"
  fi
fi

if [ ! -f "$TARGET" ]; then
  bad script "status-line script not found at $TARGET"
else
  if [ -x "$TARGET" ]; then
    ok script_executable "status-line script is executable"
  else
    bad script_executable "status-line script is not executable"
  fi
  if printf '{}\n' | TOOLBELT_USAGE_API=0 "$TARGET" >/dev/null 2>&1; then
    ok script_runs "status-line script runs with an empty payload"
  else
    bad script_runs "status-line script failed with an empty payload"
  fi
  script_version=$(sed -n 's/^TOOLBELT_SCRIPT_VERSION="\([^"]*\)"$/\1/p' "$TARGET" 2>/dev/null | head -n 1)
  if [ -z "$script_version" ]; then
    bad script_version "live script has no version marker (run /statusline:install)"
  elif [ "$script_version" != "$VERSION" ]; then
    bad script_version "live script is $script_version, plugin is $VERSION (run /statusline:install)"
  else
    ok script_version "live script version $script_version matches plugin"
  fi
fi

if [ -f "$CONFIG_FILE" ]; then
  ok config "config file found at $CONFIG_FILE"
  config_problems=""
  while IFS='=' read -r cfg_key cfg_value || [ -n "$cfg_key" ]; do
    cfg_key=${cfg_key%$'\r'}
    cfg_value=${cfg_value%$'\r'}
    case "$cfg_key" in
      ''|'#'*) continue ;;
      icons)
        case "$cfg_value" in nerd|ascii) ;; *) config_problems="${config_problems}icons must be nerd|ascii; " ;; esac
        ;;
      git_dirty|warn_1m|usage_api)
        case "$cfg_value" in 0|1) ;; *) config_problems="${config_problems}${cfg_key} must be 0|1; " ;; esac
        ;;
      color)
        case "$cfg_value" in auto|never) ;; *) config_problems="${config_problems}color must be auto|never; " ;; esac
        ;;
      segments)
        IFS=',' read -r -a cfg_segments <<< "$cfg_value"
        for cfg_segment in "${cfg_segments[@]}"; do
          case "$cfg_segment" in
            effort|folder|branch|pr|worktree|context|cost|duration|warning|subagents|rate_limits) ;;
            '') config_problems="${config_problems}empty segment; " ;;
            *) config_problems="${config_problems}unknown segment '$cfg_segment'; " ;;
          esac
        done
        ;;
      *)
        config_problems="${config_problems}unknown key '$cfg_key'; "
        ;;
    esac
  done < "$CONFIG_FILE"
  if [ -n "$config_problems" ]; then
    note config_valid "config issues: $config_problems"
  else
    ok config_valid "config values are valid"
  fi
else
  note config "no config file at $CONFIG_FILE (defaults are used)"
fi

icons=${TOOLBELT_ICONS:-}
if [ -z "$icons" ] && [ -f "$CONFIG_FILE" ]; then
  icons=$(grep -E '^[[:space:]]*icons[[:space:]]*=' "$CONFIG_FILE" 2>/dev/null | tail -n 1 | cut -d= -f2- | tr -d '[:space:]')
fi
if [ "${icons:-nerd}" = "ascii" ]; then
  ok font "ASCII icons selected; Nerd Font is not required"
elif ! command -v fc-list >/dev/null 2>&1; then
  note font "fc-list is not available; cannot verify a Nerd Font"
elif fc-list 2>/dev/null | grep -qi 'nerd'; then
  ok font "a Nerd Font is installed"
else
  note font "no Nerd Font found; set TOOLBELT_ICONS=ascii or install one"
fi

cache_root=${TMPDIR:-/tmp}
cache_root=${cache_root%/}
[ -n "$cache_root" ] || cache_root=/tmp
cache_dir="$cache_root/claude-statusline-${UID:-0}"
probe="$cache_dir/.doctor-$$"
if mkdir -p "$cache_dir" 2>/dev/null && printf 'ok' > "$probe" 2>/dev/null; then
  rm -f "$probe" 2>/dev/null
  ok cache "cache directory is writable"
else
  rm -f "$probe" 2>/dev/null
  bad cache "cache directory is not writable: $cache_dir"
fi

usage_api=${TOOLBELT_USAGE_API:-}
if [ -z "$usage_api" ] && [ -f "$CONFIG_FILE" ]; then
  usage_api=$(grep -E '^[[:space:]]*usage_api[[:space:]]*=' "$CONFIG_FILE" 2>/dev/null | tail -n 1 | cut -d= -f2- | tr -d '[:space:]')
fi
case "${usage_api:-1}" in
  0)
    ok usage_api "Claude usage API fallback disabled (usage_api=0)"
    ;;
  1)
    if [ -f "$CONFIG_DIR/.credentials.json" ]; then
      ok usage_credentials "Claude credentials file found for the usage fallback"
    elif [ "$(uname -s)" = "Darwin" ] && command -v security >/dev/null 2>&1; then
      ok usage_credentials "macOS Keychain tool found for the usage fallback (item is read on first fetch)"
    else
      note usage_credentials "no Claude OAuth credentials found (credentials file or macOS Keychain); the Enterprise monthly fallback is unavailable"
    fi
    ;;
  *)
    note usage_api "usage_api must be 0|1 (got '$usage_api')"
    ;;
esac

ok_flag=false
[ "$fail" -eq 0 ] && ok_flag=true

if [ "$json" = "1" ]; then
  printf '{"ok":%s,"version":"%s","config":"%s","target":"%s","pass":%d,"warn":%d,"fail":%d,"checks":[%s]}\n' \
    "$ok_flag" "$(json_escape "$VERSION")" "$(json_escape "$CONFIG_DIR")" "$(json_escape "$TARGET")" \
    "$pass" "$warn" "$fail" "$json_checks"
else
  printf '\n%d passed, %d warnings, %d failed\n' "$pass" "$warn" "$fail"
fi
[ "$fail" -eq 0 ]
