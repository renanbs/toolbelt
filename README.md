# Toolbelt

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

- model, reasoning effort, current folder, and git branch;
- context bar, used percentage, used tokens, and context window;
- session cost and duration;
- a non-default context warning (1M is intentionally silent);
- a dim sub-agent summary grouped by model family.

The icons use a Nerd Font (JetBrainsMono NF works well). Without one, the glyphs show as boxes.

## Install

```text
/plugin marketplace add renanbs/toolbelt
/plugin install statusline@toolbelt
/statusline:install
```

`/statusline:install` shows the current `statusLine` first, asks before replacing a
different one, backs up `~/.claude/settings.json`, copies the script to
`~/.claude/statusline-toolbelt.sh`, and merges:

```json
{
  "type": "command",
  "command": "/home/<you>/.claude/statusline-toolbelt.sh",
  "padding": 1
}
```

## Requirements

- Claude Code
- `jq`
- `python3`
- `git` (optional; the branch segment is omitted outside a repository)
- a Nerd Font for the icons

The script runs locally. It reads the status-line JSON from stdin and, for the
sub-agent line, the session's local sub-agent transcripts. It makes no network
requests.

## Uninstall

Restore the settings backup created by the installer, or remove the `statusLine`
key from `~/.claude/settings.json`, then delete
`~/.claude/statusline-toolbelt.sh`.

## Development

Run the status-line tests against the plugin copy:

```bash
./plugins/statusline/tests/statusline.test.sh
```

## License

MIT
