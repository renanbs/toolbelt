#!/usr/bin/env bash
# Install the Toolbelt status line into ~/.claude.
set -u

PLUGIN_ROOT=$(cd "$(dirname "$0")/.." && pwd)
SOURCE="$PLUGIN_ROOT/statusline.sh"
CONFIG_DIR=${CLAUDE_CONFIG_DIR:-$HOME/.claude}

say() { printf '%s\n' "$*"; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

[ -f "$SOURCE" ] || die "statusline.sh not found at $SOURCE"
command -v jq >/dev/null 2>&1 || die "jq is required (install jq first)"
command -v python3 >/dev/null 2>&1 || die "python3 is required"
mkdir -p "$CONFIG_DIR" 2>/dev/null || die "cannot create $CONFIG_DIR"
CONFIG_DIR=$(cd "$CONFIG_DIR" && pwd) || die "cannot resolve $CONFIG_DIR"
TARGET="$CONFIG_DIR/statusline-toolbelt.sh"
SETTINGS="$CONFIG_DIR/settings.json"
COMMAND="$TARGET"

if [ -f "$SETTINGS" ]; then
  jq empty "$SETTINGS" 2>/dev/null || die "invalid JSON in $SETTINGS"
fi

existing=""
existing_command=""
if [ -f "$SETTINGS" ]; then
  existing=$(jq -c '.statusLine // empty' "$SETTINGS" 2>/dev/null || true)
  existing_command=$(jq -r '.statusLine.command // empty' "$SETTINGS" 2>/dev/null || true)
fi

if [ -n "$existing" ] && [ "$existing_command" != "$COMMAND" ]; then
  say "Existing statusLine: $existing"
  if [ "${STATUSLINE_INSTALL_YES:-0}" != "1" ]; then
    if [ -t 0 ]; then
      printf 'Replace it with the Toolbelt status line? [y/N] '
      read -r answer || answer=""
      case "$answer" in
        y|Y|yes|YES) ;;
        *) say "Cancelled."; exit 1 ;;
      esac
    else
      say "Refusing to replace it without confirmation." >&2
      say "Re-run with STATUSLINE_INSTALL_YES=1 after the user approves." >&2
      exit 1
    fi
  fi
fi

timestamp=$(date +%Y%m%d-%H%M%S)
backup="$SETTINGS.bak-$timestamp"
[ ! -e "$backup" ] || backup="$backup-$$"
if [ -f "$SETTINGS" ]; then
  cp -p "$SETTINGS" "$backup" || die "cannot back up $SETTINGS"
  say "Backup: $backup"
fi

VERSION=$(jq -r '.version // "unknown"' "$PLUGIN_ROOT/.claude-plugin/plugin.json" 2>/dev/null || true)
[ -n "$VERSION" ] || VERSION=unknown
if [ -f "$TARGET" ]; then
  script_backup="$TARGET.bak-$VERSION"
  [ ! -e "$script_backup" ] || script_backup="$script_backup-$timestamp"
  cp -p "$TARGET" "$script_backup" || die "cannot back up $TARGET"
  say "Script backup: $script_backup"
fi

tmp_target="$TARGET.tmp.$$"
cp "$SOURCE" "$tmp_target" || die "cannot copy statusline to a temp file"
chmod 755 "$tmp_target" || { rm -f "$tmp_target"; die "cannot chmod temp statusline"; }
printf '{}\n' | "$tmp_target" >/dev/null 2>&1 || { rm -f "$tmp_target"; die "new statusline did not run"; }
mv "$tmp_target" "$TARGET" || { rm -f "$tmp_target"; die "cannot install statusline to $TARGET"; }
say "Installed statusline: $TARGET"

tmp="$SETTINGS.tmp.$$"
if [ -f "$SETTINGS" ]; then
  jq --arg cmd "$COMMAND" '.statusLine = {"type":"command","command":$cmd,"padding":1,"refreshInterval":5}' "$SETTINGS" > "$tmp" || { rm -f "$tmp"; die "jq merge failed"; }
else
  jq -n --arg cmd "$COMMAND" '.statusLine = {"type":"command","command":$cmd,"padding":1,"refreshInterval":5}' > "$tmp" || { rm -f "$tmp"; die "jq create failed"; }
fi
jq empty "$tmp" 2>/dev/null || { rm -f "$tmp"; die "generated settings are invalid"; }
chmod 644 "$tmp" 2>/dev/null || true
mv "$tmp" "$SETTINGS" || die "cannot write $SETTINGS"

printf '{}\n' | TOOLBELT_USAGE_API=0 "$TARGET" >/dev/null 2>&1 || die "installed statusline did not run"

DOCTOR="$PLUGIN_ROOT/scripts/doctor.sh"
if [ -f "$DOCTOR" ]; then
  doctor_rc=0
  doctor_json=$(CLAUDE_CONFIG_DIR="$CONFIG_DIR" bash "$DOCTOR" --json 2>/dev/null) || doctor_rc=$?
  if [ "$doctor_rc" -ne 0 ] || ! printf '%s' "$doctor_json" | jq -e '.ok == true' >/dev/null 2>&1; then
    say "Post-install doctor failed." >&2
    CLAUDE_CONFIG_DIR="$CONFIG_DIR" bash "$DOCTOR" >&2 || true
    say "Backups: settings ${backup:-none}; script ${script_backup:-none}" >&2
    die "post-install doctor failed"
  fi
  say "Doctor: OK"
fi

say "statusLine command: $COMMAND"
jq -c '.statusLine' "$SETTINGS" 2>/dev/null || true
exit 0
