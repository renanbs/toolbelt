---
description: Install the Toolbelt status line into ~/.claude/settings.json.
---

Install the Toolbelt status line.

1. Read `~/.claude/settings.json` if it exists and show the current `.statusLine` value (or "none") to the user.
2. If a different statusLine is configured, ask the user explicitly whether to replace it. Do not proceed without a yes.
3. After approval (or if there is no statusLine), run:
   `STATUSLINE_INSTALL_YES=1 bash "${CLAUDE_PLUGIN_ROOT}/scripts/install.sh"`
4. Report the installed script path (`~/.claude/statusline-toolbelt.sh`), the settings backup path, and the final `.statusLine` value.
