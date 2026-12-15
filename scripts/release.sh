#!/usr/bin/env bash
# Manual release helper. Usage: scripts/release.sh VERSION [NOTES_FILE] [--dry-run]
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT" || exit 1

version=${1:-}
notes=${2:-}
dry_run=0
if [ "$notes" = "--dry-run" ]; then
  dry_run=1
  notes=""
fi
[ "${3:-}" = "--dry-run" ] && dry_run=1

die() { printf 'error: %s\n' "$*" >&2; exit 1; }
say() { printf '%s\n' "$*"; }

case "$version" in
  ''|*[!0-9.]*|.*|*..*|*.) die "usage: scripts/release.sh X.Y.Z [notes-file] [--dry-run]" ;;
esac
printf '%s' "$version" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' || die "version must be X.Y.Z"
[ "$(git rev-parse --abbrev-ref HEAD 2>/dev/null)" = "main" ] || die "release from main"
[ -z "$(git status --porcelain 2>/dev/null)" ] || die "worktree is not clean"
grep -q "^## \[$version\]" CHANGELOG.md || die "CHANGELOG.md needs a '## [$version]' section"
command -v gh >/dev/null 2>&1 || die "gh is required"
[ -z "$notes" ] || [ -f "$notes" ] || die "notes file not found: $notes"

marketplace=.claude-plugin/marketplace.json
plugin=plugins/statusline/.claude-plugin/plugin.json
script=plugins/statusline/statusline.sh
for file in "$marketplace" "$plugin" "$script"; do
  [ -f "$file" ] || die "missing $file"
done

if [ "$dry_run" = "1" ]; then
  say "Dry run for v$version; no files, commits, tags, or releases will change."
else
  orig_m=$(mktemp) || die "mktemp failed"
  orig_p=$(mktemp) || die "mktemp failed"
  orig_s=$(mktemp) || die "mktemp failed"
  cp "$marketplace" "$orig_m" || die "cannot back up $marketplace"
  cp "$plugin" "$orig_p" || die "cannot back up $plugin"
  cp "$script" "$orig_s" || die "cannot back up $script"
  tmp_m=$(mktemp) || die "mktemp failed"
  tmp_p=$(mktemp) || die "mktemp failed"
  tmp_s=$(mktemp) || die "mktemp failed"
  committed=0
  cleanup_release() {
    if [ "$committed" = "0" ]; then
      cp "$orig_m" "$marketplace" 2>/dev/null || true
      cp "$orig_p" "$plugin" 2>/dev/null || true
      cp "$orig_s" "$script" 2>/dev/null || true
    fi
    rm -f "$orig_m" "$orig_p" "$orig_s" "$tmp_m" "$tmp_p" "$tmp_s" 2>/dev/null || true
  }
  trap cleanup_release EXIT
  jq --arg v "$version" '.plugins = [.plugins[] | if .name == "statusline" then .version = $v else . end]' "$marketplace" > "$tmp_m" || die "cannot bump marketplace"
  jq --arg v "$version" '.version = $v' "$plugin" > "$tmp_p" || die "cannot bump plugin"
  awk -v v="$version" '/^TOOLBELT_SCRIPT_VERSION="/ { print "TOOLBELT_SCRIPT_VERSION=\"" v "\""; found=1; next } { print } END { if (!found) exit 1 }' "$script" > "$tmp_s" || die "cannot bump script version"
  jq empty "$tmp_m" "$tmp_p" || die "bumped JSON is invalid"
  mv "$tmp_m" "$marketplace" || die "cannot write $marketplace"
  mv "$tmp_p" "$plugin" || die "cannot write $plugin"
  mv "$tmp_s" "$script" || die "cannot write $script"
  chmod 755 "$script" || die "cannot chmod $script"
  say "Bumped versions to $version"
fi

make test || die "tests failed"
if [ "$dry_run" = "1" ]; then
  jq empty "$marketplace" "$plugin" || die "manifest JSON is invalid"
  bash -n plugins/statusline/statusline.sh plugins/statusline/scripts/install.sh plugins/statusline/scripts/uninstall.sh plugins/statusline/scripts/doctor.sh || die "shell syntax failed"
  say "Dry run complete; v$version is ready (version bump and validation run on release)."
  exit 0
fi
make validate || die "validation failed"

git add "$marketplace" "$plugin" "$script" || die "git add failed"
git commit -m "chore(release): v$version" || die "git commit failed"
committed=1
git tag -a "v$version" -m "v$version" || die "git tag failed"
git push || die "git push failed"
git push origin "v$version" || die "git push tag failed"
if [ -n "$notes" ]; then
  gh release create "v$version" --title "v$version" --notes-file "$notes" || die "gh release failed"
else
  gh release create "v$version" --title "v$version" --generate-notes || die "gh release failed"
fi
say "Released v$version"
