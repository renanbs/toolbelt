# Changelog

All notable changes to Toolbelt are documented here.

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
