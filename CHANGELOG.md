# Changelog

All notable changes to Toolbelt are documented here.

## [Unreleased]

## [0.9.4] - 2026-12-15

### Fixed

- `doctor.sh` and `uninstall.sh` now normalize `CLAUDE_CONFIG_DIR` the same way the installer does (`cd && pwd` when the directory exists), so a trailing slash or doubled separators in the config path no longer cause false doctor failures or uninstall refusals from `//` path comparisons.

### Tests

- Doctor suite now finds its scripts relative to the test directory (runnable from a plugin-cache layout, like the other suites), normalizes its temp base for trailing-slash `TMPDIR` values, and covers trailing-slash config dirs; the uninstaller suite now drives its custom-config case with a trailing-slash `CLAUDE_CONFIG_DIR`.

## [0.9.3] - 2026-12-15

### Added

- Narrow-width cascade for the context segment: line 2 now sheds the full-window suffix, then the `ac` label and token denominator, then the tokens (then the warning), mirroring the rate-line richness cascade. The context segment fits terminals down to about 29 columns instead of truncating mid-segment.

### Documentation

- README previews are now organized by scenario, each with its payload context: standard annotated, 1M without a rate line, auto-compact divergence (`90% ac` vs `35% full`), opt-in 1M warning, narrow at COLUMNS=35 and COLUMNS=30, Enterprise monthly `30d` fallback, and ASCII icons (dark/light pairs for all).
- New `Context percentages: ac vs full` section documenting both denominators by Claude Code version and auto-compact state.

## [0.9.2] - 2026-12-15

### Tests

- Installer and uninstaller suites are now portable to macOS: the old-version marker is seeded with `sed -i.bak` (GNU and BSD sed), guarded so a sed failure fails the suite instead of masking the backup assertions, and the temp home is normalized with `cd && pwd` so a trailing-slash `TMPDIR` (the macOS default) no longer produces `//` in expected paths.

## [0.9.1] - 2026-12-15

### Fixed

- Installer script backups are now named by the version of the script being replaced (read from its `TOOLBELT_SCRIPT_VERSION` marker, `unknown` when absent) instead of the incoming version, so e.g. `.bak-0.9.0` actually contains 0.9.0.
- Context icon no longer renders as a literal `\uEB7F` under `LC_ALL=C`/POSIX locales: it is encoded as UTF-8 bytes, and the ctx alignment pad is derived from the icon mode instead of locale-dependent string lengths.

### Tests

- Statusline suite: `LC_ALL=C` regression case for the ctx glyph. Installer suite: reinstall now asserts the backup suffix and content against the previous script.

## [0.9.0] - 2026-12-15

### Changed

- Aligned the status-line bars into one column: the context bar now carries a `ctx` label preceded by a window icon (`cod-window`, U+EB7F in Nerd Font mode; in ASCII mode a dynamic pad substitutes the icon), and rate windows render 3-character right-aligned labels (` 5h`, ` 7d`, `30d`). Context, 5h/7d and monthly 30d bars now start at the same column in both icon modes, including the Enterprise monthly fallback.
- Fixed-width numbers prevent column jitter as values grow: context and rate percentages are space-padded to two digits (` 8%`), session cost is padded to 6 characters (` $0.50`), and duration seconds are zero-padded (`1m01s`).
- Session duration uses compact `XhYYm` past one hour (`10h14m`, seconds dropped), matching the rate reset countdowns, instead of unbounded minutes (`614m 53s`); the timer icon is followed by a single space.

### Documentation

- Regenerated the README preview images for the new layout. `scripts/render-preview.py` now also regenerates the Enterprise preview (monthly `30d` fallback with spent/cap) and includes the installed JetBrains Mono NL Nerd Font families in its font stack.

## [0.8.0] - 2026-12-14

### Added

- Fallback Claude usage fetch for payloads without rate-limit windows (e.g. Enterprise seats): a detached `--fetch-usage` subcommand reads the subscription OAuth token (`.credentials.json`, or the macOS Keychain via `security`), queries the OAuth usage endpoint, and caches normalized 5h/7d/monthly windows for 300 seconds. The status line renders the monthly spend cap as `30d NN%` when the payload exposes no windows.
- `usage_api` config key / `TOOLBELT_USAGE_API` env, default `1`; `0` disables the fetch entirely. The render path itself never touches the network, and API-key/Bedrock/Vertex setups (no OAuth token) never fetch.
- Doctor check for the usage fallback credentials.
- Rate windows now render as 10-block mini-bars like the context bar (filled blocks colored, empty blocks dimmed), with the monthly window also showing spent/cap money when width allows. The rate line cascades by width: bars + countdowns → bars → text + countdowns → plain text → hidden.

### Tests

- New `usage-api.test.sh` suite: spend/legacy-extra-usage mapping, Pro window suppression, detached spawn, opt-out, malformed/missing-token handling, Keychain service naming with stubbed `security`, and a loopback HTTP 401 backoff test.

## [0.7.0] - 2026-12-11

### Added

- Script version marker; the doctor compares the live script with the plugin version.
- The installer runs `doctor --json` and fails on real post-install failures.
- The doctor validates config keys and values.
- `scripts/render-preview.py` and `make preview` for reproducible README images.
- Dynamic `COLUMNS` fitting: each line drops lower-priority segments until it fits.
- Daily cleanup of cache files older than 7 days.

### Documentation

- Narrow-terminal preview at `COLUMNS=35`.

### Tests

- 36 statusline + 22 install + 17 uninstall + 7 doctor = 82 checks.

## [0.6.0] - 2026-12-11

### Added

- `doctor.sh --json` for machine-readable checks (`ok`, `pass`, `warn`, `fail`, `checks`).

### Documentation

- Narrow-terminal preview (`COLUMNS=75`) showing which segments hide.

## [0.5.1] - 2026-12-11

### Changed

- Removed the automatic `non-default model` warning. The 1M context warning remains opt-in via `TOOLBELT_WARN_1M=1`.

### Documentation

- Annotated README preview with a legend explaining every status-line segment.

## [0.5.0] - 2026-12-11

### Added

- Config file at `~/.config/toolbelt/statusline.conf` (or `$TOOLBELT_CONFIG`); environment variables win.
- `COLUMNS`-aware width: rate limits, PR/worktree, branch, and effort/duration hide on narrow terminals.
- PR number and worktree segments.
- Dirty marker now shows the number of changed files (`main*3`).
- Rate-limit reset countdowns (`↻ 1h12m`) and a distinct hourglass icon.
- `/statusline:doctor` and `scripts/doctor.sh`.
- Atomic install with a script backup and smoke test.
- Version consistency check and a manual `make release` helper.

### Changed

- Used tokens fall back to `current_usage` or the used percentage when totals are missing.
- Sub-agent summaries ignore `<synthetic>` models.
- Status-line tests expanded to 33 checks; the manual suite now runs 33 + 22 + 17 + 3 checks.

## [0.4.0] - 2026-12-11

### Added

- Git dirty `*` marker with a 5-second cache; set `TOOLBELT_GIT_DIRTY=0` to disable it.
- Configurable segments via `TOOLBELT_SEGMENTS`.
- 5h/7d rate-limit line when the payload exposes `rate_limits`.
- Tests for dirty, segment selection, and rate limits.

### Changed

- Status-line tests expanded to 27 checks; the manual suite now runs 27 + 21 + 17 checks.

## [0.3.0] - 2026-12-11

### Added

- `/statusline:uninstall` command and a safe uninstaller that only removes a statusLine pointing at the Toolbelt script.
- Uninstaller test suite.
- Cache and stat coverage: branch/subagent cache hits, 5-second expiry, session separation, and the `stat -f` fallback.
- README badges and a troubleshooting section.

### Changed

- Status-line tests expanded to 21 checks.
- `make test` now runs the status-line, installer, and uninstaller suites.

## [0.2.0] - 2026-12-11

### Fixed

- Deduplicate sub-agent token usage by `message.id`; repeated transcript entries no longer inflate the summary.

### Added

- Installer test suite (`tests/install.test.sh`) covering confirmation, backup, merge, rerun, and `CLAUDE_CONFIG_DIR`.
- `TOOLBELT_ICONS=ascii` for a no-Nerd-Font icon set.
- `NO_COLOR` support.
- `TOOLBELT_WARN_1M=1` to opt into the 1M context warning.
- `CLAUDE_CONFIG_DIR` support in the installer.
- `refreshInterval: 5` in the installed `statusLine`.
- Manual `make test` and `make validate` targets.

### Changed

- Status-line tests expanded to 13 checks.

## [0.1.0] - 2026-12-07

### Added

- Initial `toolbelt` marketplace and `statusline` plugin.
- Dark/light README previews.
- Installer with settings backup and merge.
