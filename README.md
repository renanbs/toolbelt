# Toolbelt

[![Version](https://img.shields.io/github/v/release/renanbs/toolbelt?label=version)](https://github.com/renanbs/toolbelt/releases)
[![License](https://img.shields.io/badge/license-MIT-green.svg)](LICENSE)

A small personal Claude Code toolbox. The first plugin is **statusline**.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/statusline-dark.png">
    <source media="(prefers-color-scheme: light)" srcset="assets/statusline-light.png">
    <img src="assets/statusline-light.png" alt="Annotated Toolbelt status line: Opus max, folder toolbelt, branch main with 2 dirty files, PR #123, worktree feature-x, context 95% ac, 475K/500K 95% full, $0.50, 1m01s, sub-agents Haiku and Opus, rate-limit mini-bars 5h 42% and 7d 18% with reset countdowns, plus a legend explaining each part" width="100%">
  </picture>
</p>
<p align="center"><sub>Full-width preview · annotated legend</sub></p>

## Status line

The annotated preview above is the standard scenario: the payload exposes `rate_limits` (`five_hour`/`seven_day`), so both render as mini-bars with reset countdowns, and the session has sub-agent transcripts, so the dim sub-agent summary appears. Its legend names each segment.

#### 1M context, no rate line

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/statusline-1m-dark.png">
    <source media="(prefers-color-scheme: light)" srcset="assets/statusline-1m-light.png">
    <img src="assets/statusline-1m-light.png" alt="Toolbelt status line: Sonnet xhigh, folder plugins, branch main; 75% ac, 750K/1M 75% full, $2.50, 2m05s, no warning" width="100%">
  </picture>
</p>
<p align="center"><sub>1M context · warning silent by default</sub></p>

Payload: a 1M `context_window_size` with no `rate_limits` and no cached usage windows at capture time, so no rate line is drawn. Expect the same shape without a subscription — API-key/Bedrock/Vertex setups never fetch usage data, and `usage_api=0` disables the fallback everywhere. The 1M warning is silent by default.

#### Auto-compact divergence

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/statusline-autocompact-dark.png">
    <source media="(prefers-color-scheme: light)" srcset="assets/statusline-autocompact-light.png">
    <img src="assets/statusline-autocompact-light.png" alt="Toolbelt status line with auto-compact on (Claude Code 2.1.336 or later): context bar at 90% ac of the auto-compact window while using 358.3K of the 1M full window (35% full)" width="100%">
  </picture>
</p>
<p align="center"><sub>Auto-compact on · <code>ac</code> ≠ <code>full</code> (Claude Code ≥2.1.336)</sub></p>

Payload: `used_percentage=90` against the auto-compact window, but only 358.3K tokens against the 1M full window. The red `ac` bar warns that compaction is near; `35% full` is the share of the whole model window. Denominators by Claude version and auto-compact setting are tabled under Context percentages below.

#### 1M warning (opt-in)

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/statusline-warn1m-dark.png">
    <source media="(prefers-color-scheme: light)" srcset="assets/statusline-warn1m-light.png">
    <img src="assets/statusline-warn1m-light.png" alt="Toolbelt status line on a 1M context window with the opt-in warning enabled (TOOLBELT_WARN_1M=1): warning segment after the duration" width="100%">
  </picture>
</p>
<p align="center"><sub>1M warning · <code>TOOLBELT_WARN_1M=1</code> (opt-in)</sub></p>

Same 1M payload as the no-rate-line preview, with `TOOLBELT_WARN_1M=1`: the warning segment appears after duration (only when the context window is exactly 1M tokens). Default (`warn_1m=0`) is silent.

#### Narrow terminal

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/statusline-narrow-dark.png">
    <source media="(prefers-color-scheme: light)" srcset="assets/statusline-narrow-light.png">
    <img src="assets/statusline-narrow-light.png" alt="Small terminal status line at COLUMNS=35: branch, PR, worktree, cost, duration, sub-agents, rate mini-bars, and reset countdowns hidden; model, effort, folder, context, and rate percentages remain" width="60%">
  </picture>
</p>
<p align="center"><sub>Small terminal · COLUMNS=35</sub></p>

Same hero payload at COLUMNS=35: line 1 drops branch/PR/worktree, line 2 drops duration/cost and then context detail (`95% 475K` — no `ac` label, denominator, or `full` suffix), and the rate line falls back to plain percentages.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/statusline-narrow30-dark.png">
    <source media="(prefers-color-scheme: light)" srcset="assets/statusline-narrow30-light.png">
    <img src="assets/statusline-narrow30-light.png" alt="Long-token payload at COLUMNS=30: context segment reduced to bar and percentage only after dropping the full suffix, ac label, denominator, and tokens" width="60%">
  </picture>
</p>
<p align="center"><sub>Small terminal · COLUMNS=30, long-token payload</sub></p>

Long-token payload (`358.3K`) at COLUMNS=30: even with used tokens kept, the segment needs 27 of the 26 usable columns, so tokens drop too and only bar + `ac` percentage remain. Below about 29 columns the context segment is kept whole and the terminal truncates it.

#### Enterprise: no payload windows

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/statusline-enterprise-preview.png">
    <source media="(prefers-color-scheme: light)" srcset="assets/statusline-enterprise-light.png">
    <img src="assets/statusline-enterprise-light.png" alt="Enterprise status line: payload exposes no rate-limit windows, so the fallback shows a monthly 30d mini-bar at 42% with $840/$2k of the spend cap; the ctx bar aligns with the 30d bar" width="100%">
  </picture>
</p>
<p align="center"><sub>Enterprise · no payload windows, monthly <code>30d</code> fallback</sub></p>

Payload: no `rate_limits` at all (Enterprise seats). The monthly `30d` mini-bar comes from the usage fallback cache — subscription OAuth token read locally, refreshed in the background every 300 seconds (see Requirements) — and adds spent/cap money (`$840/$2k`) at full width. It disappears with `usage_api=0`, on API-key/Bedrock/Vertex setups (no OAuth token to fetch with), and on the first render after the cache expires while the fetch runs. Because a cached monthly window counts as a rate window, the `ctx` bar aligns with the `30d` bar.

#### ASCII icons

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/statusline-ascii-dark.png">
    <source media="(prefers-color-scheme: light)" srcset="assets/statusline-ascii-light.png">
    <img src="assets/statusline-ascii-light.png" alt="Toolbelt status line with ASCII icons (TOOLBELT_ICONS=ascii): text labels instead of Nerd Font glyphs, same aligned ctx and rate bars" width="100%">
  </picture>
</p>
<p align="center"><sub>ASCII icons · <code>TOOLBELT_ICONS=ascii</code>, no Nerd Font needed</sub></p>

Same hero payload with `TOOLBELT_ICONS=ascii`: text tags (`effort:`, `dir:`, `git:`, `t:`, `rl:`) replace Nerd Font glyphs, and the `ctx` prefix becomes padding + `ctx` so the bars still align. Use this when your terminal font has no Nerd Font.

It shows:

- model, reasoning effort, current folder, git branch (with `*N` for N dirty files), PR number, and worktree;
- context bar with the auto-compact percentage (`ac`), used tokens over the full context window, and the full-window percentage (`full`);
- session cost and duration;
- an optional 1M context warning (`TOOLBELT_WARN_1M=1`; silent by default);
- a dim sub-agent summary grouped by model family;
- 5h/7d rate limits as 10-block mini-bars with reset countdowns when the payload
  exposes `rate_limits` (bar → countdown → plain text as width shrinks);
- a `30d` monthly segment from the Claude usage fallback when the payload
  exposes no windows at all (e.g. Enterprise seats, whose only binding limit
  is the monthly spend cap).

The status line prints up to four lines. It measures each line against `COLUMNS`
and drops lower-priority segments until it fits. Line 1 drops worktree, PR,
branch, then effort; line 2 drops duration, cost, the full-window suffix, then context detail (the `ac` label and token denominator, then the tokens), then warning. The rate line
cascades as width shrinks: mini-bars + reset countdowns (plus spent/cap money
on the monthly window) → mini-bars only → plain percentages with countdowns →
plain percentages → hidden. The sub-agent line is hidden if it still does not fit.

### Context percentages: `ac` vs `full`

Since Claude Code v2.1.336, `context_window.used_percentage` is measured against the **auto-compact window** in local sessions with auto-compact on — the point where Claude Code compacts automatically — instead of the model's full context window. On current 1M models that window defaults to about 400K tokens (customizable with `/autocompact`), so the two percentages diverge: `90% ac | 358.3K/1M 35% full` means compaction is close even though only about a third of the 1M window is used.

| Session | `ac` denominator | `full` denominator |
|---|---|---|
| Claude ≥2.1.336, auto-compact on | auto-compact window | `context_window_size` |
| Claude ≥2.1.336, auto-compact off | `context_window_size` | `context_window_size` (`ac` == `full`) |
| Claude <2.1.336 | `context_window_size` | `context_window_size` (`ac` == `full`) |

`full` is always calculated as `floor(total_input_tokens × 100 / context_window_size)`; the bar and the `ac` percentage come from the payload's `used_percentage` (floored). When auto-compact is off or the Claude version predates the change, both percentages describe the same window and simply repeat the same value.

As width shrinks, line 2 sheds context detail in stages — full format `90% ac | 358.3K/1M 35% full`, then without the `full` suffix, then `90% 358.3K` (no `ac` label or denominator), then bar + percentage only — so narrow terminals lose the *explanation* before they ever truncate the bar. See the narrow preview above.

The default icons use a Nerd Font (JetBrainsMono NF works well). Set
`TOOLBELT_ICONS=ascii` for text labels if you do not have one.

## Install

```text
/plugin marketplace add renanbs/toolbelt
/plugin install statusline@toolbelt
/statusline:install
```

`/statusline:install` shows the current `statusLine` first, asks before replacing a
different one, backs up `${CLAUDE_CONFIG_DIR:-~/.claude}/settings.json` and the
previous status-line script, smoke-tests the new script in a temp file, and only
then moves it into place. It copies the script to
`${CLAUDE_CONFIG_DIR:-~/.claude}/statusline-toolbelt.sh` and merges:

```json
{
  "type": "command",
  "command": "/home/<you>/.claude/statusline-toolbelt.sh",
  "padding": 1,
  "refreshInterval": 5
}
```

`CLAUDE_CONFIG_DIR` is honored; when set, the installer uses that directory
instead of `~/.claude`. After the merge it runs `doctor --json`; real failures
abort the install, while warnings (missing optional config, no Nerd Font) do not.

## Requirements

- Claude Code
- `jq`
- `python3`
- `git` (optional; the branch segment is omitted outside a repository)
- a Nerd Font for the default icons (optional with `TOOLBELT_ICONS=ascii`)

The script runs locally. It reads the status-line JSON from stdin and, for the
sub-agent line, the session's local sub-agent transcripts. The render path
makes no network requests. One exception: when the payload exposes no
rate-limit windows and `usage_api` is enabled (the default), a detached
background fetch reads the Claude subscription OAuth token (the macOS Keychain
`Claude Code-credentials` item for the config dir, or `.credentials.json` under
`${CLAUDE_CONFIG_DIR:-~/.claude}`), queries the OAuth usage endpoint, and caches
the normalized windows for 300 seconds. The token itself is never stored — the
cache holds only percentages and spent/limit amounts. The monthly spend cap
then renders as a `30d` mini-bar with spent/cap money
(e.g. `30d ████░░░░░░ 42% · $840/$2k`). API-key/Bedrock/Vertex setups
have no OAuth token and never fetch. Set `usage_api=0` to disable this
entirely. It keeps a 5-second cache (300 seconds for the usage cache) and
prunes cache files older than 7 days at most once a day.

## Configuration

The status line reads `~/.config/toolbelt/statusline.conf` by default. Set
`TOOLBELT_CONFIG` to use another file; `XDG_CONFIG_HOME` is honored. Environment
variables override the file.

```ini
icons=nerd
segments=effort,folder,branch,pr,worktree,context,cost,duration,warning,subagents,rate_limits
git_dirty=1
warn_1m=0
usage_api=1
color=auto
```

- `icons=nerd|ascii` — Nerd Font glyphs or text labels.
- `segments=...` — comma-separated segments. The default is `effort,folder,branch,pr,worktree,context,cost,duration,warning,subagents,rate_limits`.
- `git_dirty=0|1` — show `*N` for N dirty files.
- `warn_1m=0|1` — opt in to the 1M context warning.
- `usage_api=0|1` — fallback usage fetch (default `1`): only runs when the
  payload carries no `five_hour`/`seven_day` windows. `0` disables the network
  fetch entirely (see above).
- `color=auto|never` — `never` is the same as `NO_COLOR=1`.

Environment overrides:

- `TOOLBELT_ICONS=ascii` — text labels instead of Nerd Font glyphs.
- `NO_COLOR=1` — disable ANSI colors.
- `TOOLBELT_WARN_1M=1` — show the 1M context warning (silent by default).
- `TOOLBELT_SEGMENTS=context,cost,duration` — show only these segments.
- `TOOLBELT_GIT_DIRTY=0` — hide the dirty marker.
- `TOOLBELT_USAGE_API=0` — disable the fallback usage fetch.
- `COLUMNS` — each line is fitted dynamically; lower-priority segments drop until it fits.

The rate-limit line appears when the payload includes `.rate_limits`, or — for
payloads without windows — when the usage fallback has a cached monthly (or
window) value and the `rate_limits` segment is enabled.

## Doctor

```text
/statusline:doctor
```

Runs read-only checks for `settings.json`, the script, permissions, `jq`,
`python3`, `git`, Nerd Fonts, the cache directory, an empty payload, the live
script version, config keys/values, and the usage fallback credentials. It
does not change settings.

For automation, `--json` prints one object with `ok`, `pass`, `warn`, `fail`, and
a `checks` array:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/doctor.sh" --json
```

## Troubleshooting

- **Status line not visible:** run `/statusline:doctor`; it reports the broken
  piece. Check `jq -r '.statusLine' ~/.claude/settings.json`; run
  `/statusline:install`; Claude Code reloads settings automatically. Ensure `jq`
  and `python3` are on `PATH`.
- **Icons render as boxes:** use a Nerd Font or set `TOOLBELT_ICONS=ascii`.
- **No colors:** `NO_COLOR` is set; unset it or set `NO_COLOR=` in the statusLine command.
- **Sub-agent line missing:** the session may have no sub-agent transcripts yet, the 5-second cache has not expired, or the line did not fit `COLUMNS`; the transcript layout is best-effort.
- **Dirty `*N` never appears:** `TOOLBELT_GIT_DIRTY=0` or `git_dirty=0` is set; the branch cache also has a 5-second TTL.
- **Rate limits missing:** the payload may not include `rate_limits`, the segment is disabled, or the line did not fit `COLUMNS`.
- **Monthly `30d` missing on Enterprise/no-window payloads:** the fallback needs `usage_api` enabled (default) plus Claude OAuth credentials (`.credentials.json`, or the macOS Keychain item) — `/statusline:doctor` reports whether they were found. The first render after the 300-second cache expires omits the segment while the background fetch runs; the next refresh shows it. API-key billing has no subscription windows to show.
- **Reset countdown missing:** the payload has no `resets_at`, or the reset was dropped to fit `COLUMNS`.
- **PR/worktree missing:** the payload lacks `.pr.number`/`.workspace.git_worktree`, the segment is disabled, or the line did not fit `COLUMNS`.
- **A segment is missing:** check `TOOLBELT_SEGMENTS` or the config file, and `COLUMNS`; lower-priority segments are dropped to fit. The default includes all segments.
- **Config file ignored:** check `TOOLBELT_CONFIG`/`XDG_CONFIG_HOME`; environment variables win over the file. The doctor warns about unknown keys or segments.
- **1M context has no warning:** default behavior; set `TOOLBELT_WARN_1M=1`.
- **Different config directory:** set `CLAUDE_CONFIG_DIR`; the installer, command, and uninstaller use it.
- **Live script version drift:** the doctor reports different script/plugin versions; run `/statusline:install`.
- **Old statusLine was replaced:** restore the newest `settings.json.bak-*` backup.

## Uninstall

Run:

```text
/statusline:uninstall
```

It only removes the statusLine if it points to the Toolbelt script, backs up
`settings.json`, and deletes `statusline-toolbelt.sh`. Script backups
(`statusline-toolbelt.sh.bak-*`) are left in place. To do it manually, remove
the `statusLine` key from `${CLAUDE_CONFIG_DIR:-~/.claude}/settings.json` and
delete `${CLAUDE_CONFIG_DIR:-~/.claude}/statusline-toolbelt.sh`.

## Development

Run the manual test suites:

```bash
make test
```

This runs the status-line, usage-api, installer, uninstaller, and doctor tests.

Validate manifests, shell syntax, and version agreement:

```bash
make validate
```

Regenerate the README images:

```bash
make preview
```

This needs Chrome/Chromium (or `CHROME=/path/to/chrome`) and a Nerd Font.

Cut a release manually (requires a `## [X.Y.Z]` changelog section, a clean
`main`, and `gh`):

```bash
make release VERSION=0.5.0 NOTES=/tmp/notes.md
```

The helper bumps both manifests and the script version marker, runs tests and
validation, commits, tags, pushes, and creates the GitHub release. There is no
CI; both targets are run manually.

## License

MIT
