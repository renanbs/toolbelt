#!/usr/bin/env bash
# Doctor tests. Run from the repository root or from this directory.
set -u

TESTS_DIR=$(cd "$(dirname "$0")" && pwd)
INSTALL="$TESTS_DIR/../scripts/install.sh"
DOCTOR="$TESTS_DIR/../scripts/doctor.sh"
WORK=$(mktemp -d "${TMPDIR:-/tmp}/toolbelt-doctor.XXXXXX")
WORK=$(cd "$WORK" && pwd)
trap 'rm -rf "$WORK"' EXIT
export TMPDIR="$WORK/cache"
mkdir -p "$TMPDIR"
export TOOLBELT_CONFIG="$WORK/no-config"

pass=0
fail=0
ok() { printf 'PASS %s\n' "$*"; pass=$((pass + 1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail + 1)); }

install_into() {
  local cfg=$1
  mkdir -p "$cfg"
  STATUSLINE_INSTALL_YES=1 CLAUDE_CONFIG_DIR="$cfg" bash "$INSTALL" >"$WORK/install.log" 2>&1
}

doctor_into() {
  local cfg=$1
  CLAUDE_CONFIG_DIR="$cfg" bash "$DOCTOR" >"$WORK/doctor.log" 2>&1
}

cfg1="$WORK/claude1"
if install_into "$cfg1" && doctor_into "$cfg1"; then
  ok "healthy install passes"
else
  bad "healthy install failed"
  sed 's/^/  /' "$WORK/doctor.log" 2>/dev/null || true
fi
if CLAUDE_CONFIG_DIR="$cfg1" bash "$DOCTOR" --json > "$WORK/doctor.json" 2>/dev/null \
  && jq -e '.ok == true and .fail == 0 and .pass >= 10 and (.checks | length) >= 11' "$WORK/doctor.json" >/dev/null 2>&1; then
  ok "healthy install emits JSON"
else
  bad "healthy install JSON"
  sed 's/^/  /' "$WORK/doctor.json" 2>/dev/null || true
fi
printf 'icons=bad\nsegments=context,bogus\n' > "$WORK/no-config"
if CLAUDE_CONFIG_DIR="$cfg1" bash "$DOCTOR" --json > "$WORK/doctor-config.json" 2>/dev/null \
  && jq -e '.checks[] | select(.name == "config_valid") | .status == "warn"' "$WORK/doctor-config.json" >/dev/null 2>&1; then
  ok "invalid config is reported as a warning"
else
  bad "invalid config JSON"
  sed 's/^/  /' "$WORK/doctor-config.json" 2>/dev/null || true
fi
rm -f "$WORK/no-config"

cfg2="$WORK/claude2"
if install_into "$cfg2"; then
  rm -f "$cfg2/statusline-toolbelt.sh"
  if doctor_into "$cfg2"; then
    bad "missing script should fail"
  elif grep -q 'FAIL status-line script not found' "$WORK/doctor.log"; then
    ok "missing script is reported"
  else
    bad "missing script produced no FAIL line"
  fi
  if CLAUDE_CONFIG_DIR="$cfg2" bash "$DOCTOR" --json > "$WORK/doctor-bad.json" 2>/dev/null; then
    bad "missing script JSON should fail"
  elif jq -e '.ok == false and .fail > 0' "$WORK/doctor-bad.json" >/dev/null 2>&1; then
    ok "missing script emits failing JSON"
  else
    bad "missing script JSON"
  fi
else
  bad "install for missing-script test failed"
fi

cfg3="$WORK/claude3"
if install_into "$cfg3"; then
  jq '.statusLine.command = "/tmp/other-statusline.sh"' "$cfg3/settings.json" > "$cfg3/settings.tmp" && mv "$cfg3/settings.tmp" "$cfg3/settings.json"
  if doctor_into "$cfg3"; then
    bad "wrong statusLine should fail"
  elif grep -q 'FAIL statusLine.command' "$WORK/doctor.log"; then
    ok "wrong statusLine is reported"
  else
    bad "wrong statusLine produced no FAIL line"
  fi
else
  bad "install for wrong-command test failed"
fi

cfg4="$WORK/claude4"
if install_into "$cfg4"; then
  target4="$cfg4/statusline-toolbelt.sh"
  sed 's/^TOOLBELT_SCRIPT_VERSION=".*"$/TOOLBELT_SCRIPT_VERSION="0.0.0"/' "$target4" > "$target4.tmp" && mv "$target4.tmp" "$target4"
  if CLAUDE_CONFIG_DIR="$cfg4" bash "$DOCTOR" --json > "$WORK/doctor-version.json" 2>/dev/null; then
    bad "version mismatch should fail"
  elif jq -e '.checks[] | select(.name == "script_version") | .status == "fail"' "$WORK/doctor-version.json" >/dev/null 2>&1; then
    ok "live script version mismatch is reported"
  else
    bad "version mismatch JSON"
  fi
else
  bad "install for version-mismatch test failed"
fi

if doctor_into "$cfg1/"; then
  ok "doctor tolerates trailing-slash config dir"
else
  bad "doctor tolerates trailing-slash config dir"
  sed 's/^/  /' "$WORK/doctor.log" 2>/dev/null || true
fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
