#!/usr/bin/env bash
# Diagnose a Toolbelt status-line installation.
set -u

PLUGIN_ROOT=$(cd "$(dirname "$0")/.." && pwd)
CONFIG_DIR=${CLAUDE_CONFIG_DIR:-$HOME/.claude}
TARGET="$CONFIG_DIR/statusline-toolbelt.sh"
SETTINGS="$CONFIG_DIR/settings.json"
CONFIG_FILE=${TOOLBELT_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/toolbelt/statusline.conf}
VERSION=$(jq -r '.version // "unknown"' "$PLUGIN_ROOT/.claude-plugin/plugin.json" 2>/dev/null || true)
[ -n "$VERSION" ] || VERSION=unknown

pass=0
warn=0
fail=0
ok()   { printf 'PASS %s\n' "$*"; pass=$((pass + 1)); }
note() { printf 'WARN %s\n' "$*"; warn=$((warn + 1)); }
bad()  { printf 'FAIL %s\n' "$*"; fail=$((fail + 1)); }

printf 'Toolbelt status line doctor\n'
printf 'version: %s\n' "$VERSION"
printf 'config:  %s\n' "$CONFIG_DIR"
printf 'target:  %s\n\n' "$TARGET"

if ! command -v jq >/dev/null 2>&1; then
  bad "jq is not installed"
else
  ok "jq is available"
fi

if ! command -v python3 >/dev/null 2>&1; then
  bad "python3 is not installed (sub-agent summaries need it)"
else
  ok "python3 is available"
fi

if command -v git >/dev/null 2>&1; then
  ok "git is available"
else
  note "git is not installed (branch and dirty markers will be empty)"
fi

if [ ! -f "$SETTINGS" ]; then
  bad "settings.json not found at $SETTINGS"
elif ! jq empty "$SETTINGS" >/dev/null 2>&1; then
  bad "settings.json is not valid JSON"
else
  ok "settings.json is valid JSON"
  command_value=$(jq -r '.statusLine.command // empty' "$SETTINGS" 2>/dev/null || true)
  if [ "$command_value" = "$TARGET" ]; then
    ok "statusLine points at $TARGET"
  else
    bad "statusLine.command is '${command_value:-<empty>}', expected '$TARGET'"
  fi
  refresh=$(jq -r '.statusLine.refreshInterval // empty' "$SETTINGS" 2>/dev/null || true)
  if [ "$refresh" = "5" ]; then
    ok "refreshInterval is 5 seconds"
  elif [ -n "$refresh" ]; then
    note "refreshInterval is $refresh, not 5"
  else
    note "refreshInterval is not set"
  fi
fi

if [ ! -f "$TARGET" ]; then
  bad "status-line script not found at $TARGET"
else
  if [ -x "$TARGET" ]; then
    ok "status-line script is executable"
  else
    bad "status-line script is not executable"
  fi
  if printf '{}\n' | "$TARGET" >/dev/null 2>&1; then
    ok "status-line script runs with an empty payload"
  else
    bad "status-line script failed with an empty payload"
  fi
fi

if [ -f "$CONFIG_FILE" ]; then
  ok "config file found at $CONFIG_FILE"
else
  note "no config file at $CONFIG_FILE (defaults are used)"
fi

icons=${TOOLBELT_ICONS:-}
if [ -z "$icons" ] && [ -f "$CONFIG_FILE" ]; then
  icons=$(grep -E '^[[:space:]]*icons[[:space:]]*=' "$CONFIG_FILE" 2>/dev/null | tail -n 1 | cut -d= -f2- | tr -d '[:space:]')
fi
if [ "${icons:-nerd}" = "ascii" ]; then
  ok "ASCII icons selected; Nerd Font is not required"
elif ! command -v fc-list >/dev/null 2>&1; then
  note "fc-list is not available; cannot verify a Nerd Font"
elif fc-list 2>/dev/null | grep -qi 'nerd'; then
  ok "a Nerd Font is installed"
else
  note "no Nerd Font found; set TOOLBELT_ICONS=ascii or install one"
fi

cache_root=${TMPDIR:-/tmp}
cache_root=${cache_root%/}
[ -n "$cache_root" ] || cache_root=/tmp
cache_dir="$cache_root/claude-statusline-${UID:-0}"
if mkdir -p "$cache_dir" 2>/dev/null && probe="$cache_dir/.doctor-$$" && printf 'ok' > "$probe" 2>/dev/null; then
  rm -f "$probe" 2>/dev/null
  ok "cache directory is writable"
else
  bad "cache directory is not writable: $cache_dir"
fi

printf '\n%d passed, %d warnings, %d failed\n' "$pass" "$warn" "$fail"
[ "$fail" -eq 0 ]
