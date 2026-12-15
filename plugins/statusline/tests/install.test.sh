#!/usr/bin/env bash
# Installer tests. Manual runner: ./plugins/statusline/tests/install.test.sh
set -u

TESTS_DIR=$(cd "$(dirname "$0")" && pwd)
INSTALLER="$TESTS_DIR/../scripts/install.sh"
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
  NEW_HOME=$(mktemp -d "${TMPDIR:-/tmp}/toolbelt-install.XXXXXX")
  NEW_HOME=$(cd "$NEW_HOME" && pwd)
  tmpdirs+=("$NEW_HOME")
  mkdir -p "$NEW_HOME/tmp"
}

# 1. Existing different statusLine, no confirmation, non-TTY.
new_home
home=$NEW_HOME
config="$home/.claude"
mkdir -p "$config"
settings="$config/settings.json"
printf '%s\n' '{"theme":"keep-me","statusLine":{"type":"command","command":"old-statusline"}}' > "$settings"
cp "$settings" "$home/before.json"
if HOME="$home" TMPDIR="$home/tmp" STATUSLINE_INSTALL_YES=0 bash "$INSTALLER" < /dev/null >/dev/null 2>&1; then
  bad "refuses to replace without confirmation"
else
  ok "refuses to replace without confirmation"
fi
if cmp -s "$home/before.json" "$settings"; then ok "settings unchanged after refusal"; else bad "settings changed after refusal"; fi
if [ ! -e "$config/statusline-toolbelt.sh" ]; then ok "script not copied after refusal"; else bad "script copied after refusal"; fi

# 2. Existing different statusLine, explicit yes.
if HOME="$home" TMPDIR="$home/tmp" STATUSLINE_INSTALL_YES=1 bash "$INSTALLER" >/dev/null; then
  ok "installs with STATUSLINE_INSTALL_YES=1"
else
  bad "install with STATUSLINE_INSTALL_YES=1"
fi
target="$config/statusline-toolbelt.sh"
assert_eq "$target" "$(jq -r '.statusLine.command // empty' "$settings")" "statusLine command points to target"
assert_eq "1" "$(jq -r '.statusLine.padding // empty' "$settings")" "statusLine padding is 1"
assert_eq "5" "$(jq -r '.statusLine.refreshInterval // empty' "$settings")" "statusLine refreshInterval is 5"
assert_eq "keep-me" "$(jq -r '.theme // empty' "$settings")" "other settings preserved"
if [ -x "$target" ]; then ok "target is executable"; else bad "target is executable"; fi
if find "$config" -maxdepth 1 -name 'settings.json.bak-*' | grep -q .; then ok "settings backup created"; else bad "settings backup created"; fi
if printf '{}\n' | HOME="$home" TMPDIR="$home/tmp" "$target" >/dev/null 2>&1; then ok "installed script runs"; else bad "installed script runs"; fi

# 3. No settings.json.
new_home
home2=$NEW_HOME
if HOME="$home2" TMPDIR="$home2/tmp" STATUSLINE_INSTALL_YES=1 bash "$INSTALLER" >/dev/null; then
  ok "creates settings when missing"
else
  bad "creates settings when missing"
fi
settings2="$home2/.claude/settings.json"
target2="$home2/.claude/statusline-toolbelt.sh"
assert_eq "$target2" "$(jq -r '.statusLine.command // empty' "$settings2")" "missing settings: command"
assert_eq "5" "$(jq -r '.statusLine.refreshInterval // empty' "$settings2")" "missing settings: refreshInterval"

# 4. Re-run with the same target.
before_backups=$(find "$config" -maxdepth 1 -name 'settings.json.bak-*' | wc -l | tr -d ' ')
sed -i.bak 's/TOOLBELT_SCRIPT_VERSION="[^"]*"/TOOLBELT_SCRIPT_VERSION="0.0.0-old"/' "$target" && rm -f "$target.bak" || bad "seed old version marker"
cp "$target" "$home/pre-reinstall.sh"
pre_version=$(grep -m1 -o 'TOOLBELT_SCRIPT_VERSION="[^"]*"' "$target" | cut -d'"' -f2)
if HOME="$home" TMPDIR="$home/tmp" STATUSLINE_INSTALL_YES=1 bash "$INSTALLER" >/dev/null; then
  ok "reinstall succeeds"
else
  bad "reinstall succeeds"
fi
after_backups=$(find "$config" -maxdepth 1 -name 'settings.json.bak-*' | wc -l | tr -d ' ')
if [ "$after_backups" -gt "$before_backups" ]; then ok "reinstall creates a new backup"; else bad "reinstall creates a new backup"; fi
if [ -f "$target.bak-$pre_version" ]; then ok "reinstall backup named by old version"; else bad "reinstall backup named by old version"; fi
if cmp -s "$home/pre-reinstall.sh" "$target.bak-$pre_version"; then ok "reinstall backup content is previous script"; else bad "reinstall backup content is previous script"; fi
assert_eq "$target" "$(jq -r '.statusLine.command // empty' "$settings")" "reinstall keeps target"

# 5. CLAUDE_CONFIG_DIR.
new_home
home3=$NEW_HOME
custom="$home3/custom-config"
if HOME="$home3" CLAUDE_CONFIG_DIR="$custom" TMPDIR="$home3/tmp" STATUSLINE_INSTALL_YES=1 bash "$INSTALLER" >/dev/null; then
  ok "installs with CLAUDE_CONFIG_DIR"
else
  bad "install with CLAUDE_CONFIG_DIR"
fi
assert_eq "$custom/statusline-toolbelt.sh" "$(jq -r '.statusLine.command // empty' "$custom/settings.json")" "custom config: command"
assert_eq "5" "$(jq -r '.statusLine.refreshInterval // empty' "$custom/settings.json")" "custom config: refreshInterval"
if [ ! -e "$home3/.claude/settings.json" ]; then ok "custom config does not write ~/.claude"; else bad "custom config wrote ~/.claude"; fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
exit 0
