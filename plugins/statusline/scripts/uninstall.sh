#!/usr/bin/env bash
# Uninstall the Toolbelt status line from ~/.claude.
set -u

CONFIG_DIR=${CLAUDE_CONFIG_DIR:-$HOME/.claude}
if [ -d "$CONFIG_DIR" ]; then
  resolved_config_dir=$(cd "$CONFIG_DIR" && pwd) && CONFIG_DIR=$resolved_config_dir
fi
TARGET="$CONFIG_DIR/statusline-toolbelt.sh"
SETTINGS="$CONFIG_DIR/settings.json"

say() { printf '%s\n' "$*"; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

if [ ! -f "$SETTINGS" ]; then
  say "No settings file at $SETTINGS; nothing to uninstall."
  exit 0
fi

jq empty "$SETTINGS" 2>/dev/null || die "invalid JSON in $SETTINGS"
current=$(jq -r '.statusLine.command // empty' "$SETTINGS" 2>/dev/null || true)
if [ -z "$current" ]; then
  say "No statusLine configured; nothing to uninstall."
  exit 0
fi
if [ "$current" != "$TARGET" ]; then
  say "Refusing to remove statusLine: it points to $current" >&2
  exit 1
fi

if [ "${STATUSLINE_UNINSTALL_YES:-0}" != "1" ]; then
  if [ -t 0 ]; then
    printf 'Remove the Toolbelt status line? [y/N] '
    read -r answer || answer=""
    case "$answer" in
      y|Y|yes|YES) ;;
      *) say "Cancelled."; exit 1 ;;
    esac
  else
    say "Refusing to uninstall without confirmation." >&2
    say "Re-run with STATUSLINE_UNINSTALL_YES=1 after the user approves." >&2
    exit 1
  fi
fi

timestamp=$(date +%Y%m%d-%H%M%S)
backup="$SETTINGS.bak-$timestamp"
[ ! -e "$backup" ] || backup="$backup-$$"
cp -p "$SETTINGS" "$backup" || die "cannot back up $SETTINGS"

tmp="$SETTINGS.tmp.$$"
jq 'del(.statusLine)' "$SETTINGS" > "$tmp" || { rm -f "$tmp"; die "jq update failed"; }
jq empty "$tmp" 2>/dev/null || { rm -f "$tmp"; die "generated settings are invalid"; }
chmod 644 "$tmp" 2>/dev/null || true
mv "$tmp" "$SETTINGS" || die "cannot write $SETTINGS"
rm -f "$TARGET"

say "Removed statusLine from $SETTINGS"
say "Backup: $backup"
exit 0
