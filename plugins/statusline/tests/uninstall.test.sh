#!/usr/bin/env bash
# Uninstaller tests. Manual runner: ./plugins/statusline/tests/uninstall.test.sh
set -u

TESTS_DIR=$(cd "$(dirname "$0")" && pwd)
INSTALLER="$TESTS_DIR/../scripts/install.sh"
UNINSTALLER="$TESTS_DIR/../scripts/uninstall.sh"
pass=0
fail=0
tmpdirs=()

cleanup() {
  [ "${KEEP:-0}" = "1" ] || rm -rf "${tmpdirs[@]}"
}
trap cleanup EXIT

ok() { printf 'PASS %s\n' "$*"; pass=$((pass + 1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail + 1)); }

assert_eq() {
  local expected=$1 actual=$2 name=$3
  if [ "$expected" = "$actual" ]; then ok "$name"; else bad "$name (expected '$expected', got '$actual')"; fi
}

new_home() {
  NEW_HOME=$(mktemp -d "${TMPDIR:-/tmp}/toolbelt-uninstall.XXXXXX")
  NEW_HOME=$(cd "$NEW_HOME" && pwd)
  tmpdirs+=("$NEW_HOME")
  mkdir -p "$NEW_HOME/tmp"
}

# 1. A different statusLine must be left alone.
new_home
home=$NEW_HOME
config="$home/.claude"
mkdir -p "$config"
settings="$config/settings.json"
printf '%s\n' '{"theme":"keep-me","statusLine":{"type":"command","command":"other"}}' > "$settings"
printf '%s\n' '#!/bin/sh' > "$config/statusline-toolbelt.sh"
chmod +x "$config/statusline-toolbelt.sh"
cp "$settings" "$home/before.json"
if HOME="$home" TMPDIR="$home/tmp" STATUSLINE_UNINSTALL_YES=0 bash "$UNINSTALLER" < /dev/null >/dev/null 2>&1; then
  bad "refuses a different statusLine"
else
  ok "refuses a different statusLine"
fi
if cmp -s "$home/before.json" "$settings"; then ok "different statusLine: settings unchanged"; else bad "different statusLine: settings changed"; fi
if [ -f "$config/statusline-toolbelt.sh" ]; then ok "different statusLine: script kept"; else bad "different statusLine: script removed"; fi

# 2. Install then uninstall the Toolbelt status line.
new_home
home2=$NEW_HOME
mkdir -p "$home2/.claude"
printf '%s\n' '{"theme":"keep-me"}' > "$home2/.claude/settings.json"
HOME="$home2" TMPDIR="$home2/tmp" STATUSLINE_INSTALL_YES=1 bash "$INSTALLER" >/dev/null
config2="$home2/.claude"
settings2="$config2/settings.json"
target2="$config2/statusline-toolbelt.sh"
if jq -e --arg t "$target2" '.statusLine.command == $t' "$settings2" >/dev/null; then ok "install prepared the statusLine"; else bad "install prepared the statusLine"; fi
if HOME="$home2" TMPDIR="$home2/tmp" STATUSLINE_UNINSTALL_YES=1 bash "$UNINSTALLER" >/dev/null; then
  ok "uninstall succeeds"
else
  bad "uninstall succeeds"
fi
if jq -e 'has("statusLine") | not' "$settings2" >/dev/null; then ok "statusLine removed"; else bad "statusLine removed"; fi
assert_eq "keep-me" "$(jq -r '.theme // empty' "$settings2")" "other settings preserved"
if [ ! -e "$target2" ]; then ok "installed script removed"; else bad "installed script removed"; fi
if find "$config2" -maxdepth 1 -name 'settings.json.bak-*' | grep -q .; then ok "uninstall backup created"; else bad "uninstall backup created"; fi
backup2=$(ls -t "$config2"/settings.json.bak-* 2>/dev/null | head -1)
assert_eq "$target2" "$(jq -r '.statusLine.command // empty' "$backup2")" "backup keeps previous statusLine"

# 3. Second uninstall is a no-op.
if HOME="$home2" TMPDIR="$home2/tmp" STATUSLINE_UNINSTALL_YES=1 bash "$UNINSTALLER" >/dev/null; then
  ok "second uninstall is a no-op"
else
  bad "second uninstall is a no-op"
fi
if jq -e 'has("statusLine") | not' "$settings2" >/dev/null; then ok "second uninstall keeps statusLine removed"; else bad "second uninstall keeps statusLine removed"; fi

# 4. No settings file.
new_home
home3=$NEW_HOME
if HOME="$home3" TMPDIR="$home3/tmp" STATUSLINE_UNINSTALL_YES=1 bash "$UNINSTALLER" >/dev/null; then
  ok "uninstall without settings succeeds"
else
  bad "uninstall without settings succeeds"
fi
if [ ! -e "$home3/.claude/settings.json" ]; then ok "uninstall without settings creates nothing"; else bad "uninstall without settings creates nothing"; fi

# 5. CLAUDE_CONFIG_DIR.
new_home
home4=$NEW_HOME
custom="$home4/custom-config"
HOME="$home4" CLAUDE_CONFIG_DIR="$custom" TMPDIR="$home4/tmp" STATUSLINE_INSTALL_YES=1 bash "$INSTALLER" >/dev/null
if HOME="$home4" CLAUDE_CONFIG_DIR="$custom/" TMPDIR="$home4/tmp" STATUSLINE_UNINSTALL_YES=1 bash "$UNINSTALLER" >/dev/null; then
  ok "uninstall with CLAUDE_CONFIG_DIR"
else
  bad "uninstall with CLAUDE_CONFIG_DIR"
fi
if jq -e 'has("statusLine") | not' "$custom/settings.json" >/dev/null; then ok "custom config: statusLine removed"; else bad "custom config: statusLine removed"; fi
if [ ! -e "$custom/statusline-toolbelt.sh" ]; then ok "custom config: script removed"; else bad "custom config: script removed"; fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
exit 0
