#!/usr/bin/env bash
# Verify that the marketplace, plugin, and changelog versions agree.
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
MARKETPLACE="$ROOT/.claude-plugin/marketplace.json"
PLUGIN="$ROOT/plugins/statusline/.claude-plugin/plugin.json"
CHANGELOG="$ROOT/CHANGELOG.md"
SCRIPT="$ROOT/plugins/statusline/statusline.sh"

marketplace_version=$(jq -r '.plugins[] | select(.name == "statusline") | .version // empty' "$MARKETPLACE" 2>/dev/null || true)
plugin_version=$(jq -r '.version // empty' "$PLUGIN" 2>/dev/null || true)
changelog_version=$(grep -m1 -E '^## \[[0-9]+\.[0-9]+\.[0-9]+\]' "$CHANGELOG" 2>/dev/null | sed -E 's/^## \[([^]]+)\].*/\1/')
script_version=$(sed -n 's/^TOOLBELT_SCRIPT_VERSION="\([^"]*\)"$/\1/p' "$SCRIPT" 2>/dev/null | head -n 1)

status=0
if [ -z "$marketplace_version" ]; then
  printf 'FAIL marketplace version is missing\n' >&2; status=1
fi
if [ -z "$plugin_version" ]; then
  printf 'FAIL plugin version is missing\n' >&2; status=1
fi
if [ -z "$changelog_version" ]; then
  printf 'FAIL changelog has no version heading\n' >&2; status=1
fi
if [ -z "$script_version" ]; then
  printf 'FAIL script version marker is missing\n' >&2; status=1
fi

if [ "$status" -eq 0 ]; then
  printf 'marketplace: %s\nplugin:      %s\nchangelog:   %s\nscript:      %s\n' "$marketplace_version" "$plugin_version" "$changelog_version" "$script_version"
  if [ "$marketplace_version" = "$plugin_version" ] && [ "$plugin_version" = "$changelog_version" ] && [ "$changelog_version" = "$script_version" ]; then
    printf 'OK versions agree\n'
  else
    printf 'FAIL versions differ\n' >&2
    status=1
  fi
fi
exit "$status"
