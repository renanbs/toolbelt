# Toolbelt

A small personal Claude Code toolbox. The first plugin is **statusline**.

## Status line

```text
[Opus] 󰧑 high  sub |  feature/test
█████████░ 95% 475K/500K | $0.50 |   1m 1s |  non-default model
↳ sub-agents: Haiku x1 (800 tok), Opus x1 (12.3K tok)
```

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
