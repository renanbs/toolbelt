---
description: Diagnose the Toolbelt status line
allowed-tools: Bash
---

Run the Toolbelt status-line doctor and report its result. Do not change any
settings or files.

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/doctor.sh"
```

Summarize the PASS/WARN/FAIL lines. If the doctor reports a failure, give the
single next step that fixes it. For machine-readable output, run the same script
with `--json`.
