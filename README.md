# Toolbelt

[![Version](https://img.shields.io/github/v/release/renanbs/toolbelt?label=version)](https://github.com/renanbs/toolbelt/releases)
[![License](https://img.shields.io/badge/license-MIT-green.svg)](LICENSE)

A small personal Claude Code toolbox. The first plugin is **statusline**.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/statusline-dark.png">
    <source media="(prefers-color-scheme: light)" srcset="assets/statusline-light.png">
    <img src="assets/statusline-light.png" alt="Toolbelt status line: Opus max, folder toolbelt, branch main; 95% context 475K/500K, $0.50, 1m 1s, non-default warning; sub-agents Haiku and Opus" width="100%">
  </picture>
</p>

## Status line

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/statusline-1m-dark.png">
    <source media="(prefers-color-scheme: light)" srcset="assets/statusline-1m-light.png">
    <img src="assets/statusline-1m-light.png" alt="Toolbelt status line: Sonnet xhigh, folder plugins, branch main; 75% context 750K/1M, $2.50, 2m 5s, no warning" width="100%">
  </picture>
</p>

It shows:

- model, reasoning effort, current folder, and git branch (with `*` when dirty);
- context bar, used percentage, used tokens, and context window;
- session cost and duration;
- a non-default context warning (1M is silent by default; `TOOLBELT_WARN_1M=1` opts in);
- a dim sub-agent summary grouped by model family;
- 5h/7d rate limits when the payload exposes `rate_limits`.

The status line prints up to four lines.

The default icons use a Nerd Font (JetBrainsMono NF works well). Set
`TOOLBELT_ICONS=ascii` for text labels if you do not have one.

## Install

```text
/plugin marketplace add renanbs/toolbelt
/plugin install statusline@toolbelt
/statusline:install
```

`/statusline:install` shows the current `statusLine` first, asks before replacing a
different one, backs up `${CLAUDE_CONFIG_DIR:-~/.claude}/settings.json`, copies the
script to `${CLAUDE_CONFIG_DIR:-~/.claude}/statusline-toolbelt.sh`, and merges:

```json
{
  "type": "command",
  "command": "/home/<you>/.claude/statusline-toolbelt.sh",
  "padding": 1,
  "refreshInterval": 5
}
```

`CLAUDE_CONFIG_DIR` is honored; when set, the installer uses that directory
instead of `~/.claude`.

## Requirements

- Claude Code
- `jq`
- `python3`
- `git` (optional; the branch segment is omitted outside a repository)
- a Nerd Font for the default icons (optional with `TOOLBELT_ICONS=ascii`)

The script runs locally. It reads the status-line JSON from stdin and, for the
sub-agent line, the session's local sub-agent transcripts. It makes no network
requests.

## Configuration

The installed `statusLine` includes `refreshInterval: 5`. The status line reads:

- `TOOLBELT_ICONS=ascii` — text labels instead of Nerd Font glyphs.
- `NO_COLOR=1` — disable ANSI colors.
- `TOOLBELT_WARN_1M=1` — show the 1M context warning (silent by default).
- `TOOLBELT_SEGMENTS=context,cost,duration` — comma-separated segments to show. The default is `effort,folder,branch,context,cost,duration,warning,subagents,rate_limits`.
- `TOOLBELT_GIT_DIRTY=0` — hide the `*` dirty marker.

Set these in the shell that launches Claude Code, or in the `statusLine` command. The
rate-limit line only appears when the payload includes `.rate_limits` and the
`rate_limits` segment is enabled.

## Troubleshooting

- **Status line not visible:** check `jq -r '.statusLine' ~/.claude/settings.json`; run `/statusline:install`; Claude Code reloads settings automatically. Ensure `jq` and `python3` are on `PATH`.
- **Icons render as boxes:** use a Nerd Font or set `TOOLBELT_ICONS=ascii`.
- **No colors:** `NO_COLOR` is set; unset it or set `NO_COLOR=` in the statusLine command.
- **Sub-agent line missing:** the session may have no sub-agent transcripts yet, or the 5-second cache has not expired; the transcript layout is best-effort.
- **Dirty `*` never appears:** `TOOLBELT_GIT_DIRTY=0` is set; the branch cache also has a 5-second TTL.
- **Rate limits missing:** the payload may not include `rate_limits`, or the `rate_limits` segment is disabled in `TOOLBELT_SEGMENTS`.
- **A segment is missing:** check `TOOLBELT_SEGMENTS`; its default includes all segments.
- **1M context has no warning:** default behavior; set `TOOLBELT_WARN_1M=1`.
- **Different config directory:** set `CLAUDE_CONFIG_DIR`; the installer, command, and uninstaller use it.
- **Old statusLine was replaced:** restore the newest `settings.json.bak-*` backup.

## Uninstall

Run:

```text
/statusline:uninstall
```

It only removes the statusLine if it points to the Toolbelt script, backs up
`settings.json`, and deletes `statusline-toolbelt.sh`. To do it manually, remove
the `statusLine` key from `${CLAUDE_CONFIG_DIR:-~/.claude}/settings.json` and
delete `${CLAUDE_CONFIG_DIR:-~/.claude}/statusline-toolbelt.sh`.

## Development

Run the manual test suites:

```bash
make test
```

This runs the status-line, installer, and uninstaller tests.

Validate manifests and shell syntax:

```bash
make validate
```

There is no CI; both targets are run manually.

## License

MIT
