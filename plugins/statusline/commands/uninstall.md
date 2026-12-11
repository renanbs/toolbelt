---
description: Remove the Toolbelt status line from ~/.claude/settings.json.
---

Uninstall the Toolbelt status line.

1. Read `${CLAUDE_CONFIG_DIR:-~/.claude}/settings.json` if it exists and show the current `.statusLine` value (or "none") to the user.
2. If it does not point to `${CLAUDE_CONFIG_DIR:-~/.claude}/statusline-toolbelt.sh`, explain that it is a different statusLine and stop without changing anything.
3. If it points to the Toolbelt script, ask the user explicitly whether to remove it. Do not proceed without a yes.
4. After approval, run:
   `STATUSLINE_UNINSTALL_YES=1 bash "${CLAUDE_PLUGIN_ROOT}/scripts/uninstall.sh"`
5. Report the settings backup path and the final `.statusLine` value.
