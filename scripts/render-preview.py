#!/usr/bin/env python3
"""Regenerate the README status-line images. Requires Chrome/Chromium and a Nerd Font."""
import html
import json
import os
import re
import shutil
import subprocess
import tempfile
import time
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
SCRIPT = REPO / "plugins/statusline/statusline.sh"
ASSETS = REPO / "assets"
WORK = Path(tempfile.mkdtemp(prefix="statusline-preview."))
TMP = WORK / "cache"
TMP.mkdir(parents=True)
CHROME = os.environ.get("CHROME") or shutil.which("google-chrome-stable") or shutil.which("google-chrome") or shutil.which("chromium")
if not CHROME:
    raise SystemExit("Chrome/Chromium not found; set CHROME")

TRANS = WORK / "transcripts"
TRANS.mkdir()

HERO_REPO = WORK / "toolbelt"
HERO_REPO.mkdir()
subprocess.run(["git", "-C", str(HERO_REPO), "init", "-q", "-b", "main"], check=True)
(HERO_REPO / "dirty-a.txt").write_text("", encoding="utf-8")
(HERO_REPO / "dirty-b.txt").write_text("", encoding="utf-8")

NORMAL_REPO = WORK / "normal"
NORMAL_REPO.mkdir()
subprocess.run(["git", "-C", str(NORMAL_REPO), "init", "-q", "-b", "main"], check=True)
(NORMAL_REPO / "plugins").mkdir()

# Hero transcript: one Opus and one Haiku sub-agent.
hero_dir = TRANS / "hero"
(hero_dir / "subagents").mkdir(parents=True)
(TRANS / "hero.jsonl").touch()
(hero_dir / "subagents/agent-opus.jsonl").write_text(
    '{"type":"assistant","message":{"role":"assistant","model":"claude-opus-4-5","usage":{"input_tokens":10000,"output_tokens":2000,"cache_creation_input_tokens":300,"cache_read_input_tokens":45}}}\n',
    encoding="utf-8",
)
(hero_dir / "subagents/agent-haiku.jsonl").write_text(
    '{"type":"assistant","message":{"role":"assistant","model":"claude-haiku-4-5","usage":{"input_tokens":800,"output_tokens":0,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}\n',
    encoding="utf-8",
)

hero_payload = {
    "model": {"display_name": "Opus"},
    "workspace": {"current_dir": str(HERO_REPO), "git_worktree": "feature-x"},
    "pr": {"number": 123},
    "context_window": {
        "used_percentage": 95,
        "context_window_size": 500000,
        "total_input_tokens": 475000,
        "total_output_tokens": 0,
    },
    "cost": {"total_cost_usd": 0.5, "total_duration_ms": 61000},
    "transcript_path": str(TRANS / "hero.jsonl"),
    "session_id": "preview-hero",
    "effort": {"level": "max"},
    "rate_limits": {
        "five_hour": {"used_percentage": 42, "resets_at": int(time.time()) + 4350},
        "seven_day": {"used_percentage": 18, "resets_at": int(time.time()) + 185400},
    },
}

normal_payload = {
    "model": {"display_name": "Sonnet"},
    "workspace": {"current_dir": str(NORMAL_REPO / "plugins")},
    "context_window": {
        "used_percentage": 75,
        "context_window_size": 1000000,
        "total_input_tokens": 750000,
        "total_output_tokens": 0,
    },
    "cost": {"total_cost_usd": 2.5, "total_duration_ms": 125000},
    "transcript_path": str(TRANS / "normal.jsonl"),
    "session_id": "preview-normal",
    "effort": {"level": "xhigh"},
}

divergence_payload = {
    "model": {"display_name": "Opus"},
    "workspace": {"current_dir": str(NORMAL_REPO / "plugins")},
    "context_window": {
        "used_percentage": 90,
        "context_window_size": 1000000,
        "total_input_tokens": 358300,
        "total_output_tokens": 0,
    },
    "cost": {"total_cost_usd": 28.90, "total_duration_ms": (11 * 60 + 41) * 60000},
    "effort": {"level": "medium"},
    "rate_limits": {
        "five_hour": {"used_percentage": 33, "resets_at": int(time.time()) + 3 * 3600 + 18 * 60},
        "seven_day": {"used_percentage": 12, "resets_at": int(time.time()) + 4 * 86400 + 18 * 3600},
    },
}


def run(payload, columns=120):
    env = os.environ.copy()
    env["TMPDIR"] = str(TMP)
    env["COLUMNS"] = str(columns)
    env["TOOLBELT_CONFIG"] = str(WORK / "no-config")
    env.pop("NO_COLOR", None)
    env.pop("TOOLBELT_USAGE_API", None)
    result = subprocess.run(
        [str(SCRIPT)],
        input=json.dumps(payload).encode(),
        capture_output=True,
        env=env,
        cwd=str(REPO),
    )
    if result.returncode != 0:
        raise SystemExit(result.stderr.decode(errors="replace"))
    return result.stdout.decode("utf-8")


ANSI = re.compile(r"\x1b\[([0-9;]*)m")
COLOR_KEYS = {"31": "red", "32": "green", "33": "yellow", "35": "magenta", "36": "cyan"}


def ansi_to_html(text, palette):
    parts = []
    pos = 0
    color = None
    dim = False
    for match in ANSI.finditer(text):
        segment = text[pos:match.start()]
        if segment:
            style = []
            if color:
                style.append(f"color:{palette[color]}")
            if dim:
                style.append("opacity:.62")
            if style:
                parts.append(f'<span style="{";".join(style)}">{html.escape(segment)}</span>')
            else:
                parts.append(html.escape(segment))
        for code in (match.group(1) or "0").split(";"):
            if code in ("", "0"):
                color = None
                dim = False
            elif code == "2":
                dim = True
            elif code in COLOR_KEYS:
                color = COLOR_KEYS[code]
        pos = match.end()
    tail = text[pos:]
    if tail:
        style = []
        if color:
            style.append(f"color:{palette[color]}")
        if dim:
            style.append("opacity:.62")
        if style:
            parts.append(f'<span style="{";".join(style)}">{html.escape(tail)}</span>')
        else:
            parts.append(html.escape(tail))
    return "".join(parts)


DARK = {
    "outer": "#0d1117",
    "card": "#0d1117",
    "titlebar": "#161b22",
    "border": "#30363d",
    "text": "#e6edf3",
    "muted": "#8b949e",
    "cyan": "#56d4dd",
    "green": "#3fb950",
    "yellow": "#d29922",
    "red": "#f85149",
    "magenta": "#bc8cff",
    "shadow": "0 10px 30px rgba(1,4,9,.55)",
}

LIGHT = {
    "outer": "#ffffff",
    "card": "#ffffff",
    "titlebar": "#f6f8fa",
    "border": "#d0d7de",
    "text": "#1f2328",
    "muted": "#57606a",
    "cyan": "#0e7490",
    "green": "#1a7f37",
    "yellow": "#9a6700",
    "red": "#cf222e",
    "magenta": "#8250df",
    "shadow": "0 10px 30px rgba(31,35,40,.12)",
}


def card(text, palette, title, height, width=1160, font_size=24, label="toolbelt/statusline"):
    body = ansi_to_html(text.rstrip("\n"), palette)
    card_height = height - 40
    return f"""<!doctype html>
<html><head><meta charset="utf-8"><title>{html.escape(title)}</title>
<style>
  html, body {{ margin: 0; padding: 0; background: {palette["outer"]}; }}
  .card {{
    width: {width}px; height: {card_height}px; margin: 20px;
    box-sizing: border-box; overflow: hidden;
    background: {palette["card"]};
    border: 1px solid {palette["border"]};
    border-radius: 16px;
    box-shadow: {palette["shadow"]};
    font-family: "JetBrainsMono Nerd Font", "JetBrainsMono NF", "JetBrainsMonoNL Nerd Font", "JetBrainsMonoNL NF", "JetBrainsMono Nerd Font Mono", monospace;
  }}
  .titlebar {{
    height: 44px; box-sizing: border-box;
    display: flex; align-items: center;
    padding: 0 18px; gap: 7px;
    background: {palette["titlebar"]};
    border-bottom: 1px solid {palette["border"]};
  }}
  .dot {{ width: 11px; height: 11px; border-radius: 50%; }}
  .red {{ background: #ff5f57; }}
  .yellow {{ background: #febc2e; }}
  .green {{ background: #28c840; }}
  .title {{ margin-left: 12px; font-size: 13px; letter-spacing: .02em; color: {palette["muted"]}; }}
  .label {{ margin-left: auto; font-size: 12px; color: {palette["muted"]}; opacity: .8; }}
  pre {{
    margin: 0; padding: 26px 32px;
    font: inherit; font-size: {font_size}px; line-height: 1.5;
    color: {palette["text"]};
    white-space: pre; font-variant-ligatures: none;
  }}
</style></head>
<body><div class="card">
  <div class="titlebar">
    <span class="dot red"></span><span class="dot yellow"></span><span class="dot green"></span>
    <span class="title">claude code</span>
    <span class="label">{label}</span>
  </div>
  <pre>{body}</pre>
</div></body></html>
"""


def shot(html_text, out, height, width=1200):
    html_path = WORK / (out.stem + ".html")
    html_path.write_text(html_text, encoding="utf-8")
    out.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(
        [
            CHROME,
            "--headless=new",
            "--no-sandbox",
            "--disable-gpu",
            "--hide-scrollbars",
            "--force-device-scale-factor=2",
            f"--window-size={width},{height}",
            f"--screenshot={out}",
            html_path.as_uri(),
        ],
        check=True,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )



def annotated_page(text, palette, title):
    body = ansi_to_html(text.rstrip("\n"), palette)
    def tok(value, key="text", dim=False):
        style = f'color:{palette[key]}'
        if dim:
            style += ';opacity:.62'
        return f'<span class="tok" style="{style}">{value}</span>'
    items = [
        (tok("[Opus]", "cyan"), "current model"),
        (tok("󰧑 max", "magenta"), "reasoning effort"),
        (tok(" toolbelt"), "current folder"),
        (tok(" main*2"), "git branch; *2 = 2 changed files"),
        (tok(" #123"), "pull request"),
        (tok(" feature-x"), "git worktree"),
        (tok("\ueb7f ctx █████████░ 95% ac …", "red"), "context bar: % of auto-compact window, then tokens and % of full window"),
        (tok("$0.50", "yellow"), "session cost"),
        (tok(" 1m01s"), "session duration"),
        (tok("↳ sub-agents: …", "muted", True), "tokens by model family"),
        (tok("󰔟 ") + tok(" 5h ", "green") + tok("████", "green") + tok("░░░░░░", "text", True) + tok(" 42% ", "green") + tok("↻ 1h12m", "text", True), "5h/7d rate limits; ↻ reset countdown"),
    ]
    cells = "\n".join(
        f'<div class="item"><span>{token}</span><span class="desc">{html.escape(desc)}</span></div>'
        for token, desc in items
    )
    return f"""<!doctype html>
<html><head><meta charset="utf-8"><title>{html.escape(title)}</title>
<style>
  html, body {{ margin: 0; padding: 0; background: {palette["outer"]}; }}
  .page {{ width: 1200px; padding: 20px; box-sizing: border-box; background: {palette["outer"]}; }}
  .terminal {{
    width: 1160px; height: 260px; box-sizing: border-box; overflow: hidden;
    background: {palette["card"]};
    border: 1px solid {palette["border"]};
    border-radius: 16px;
    box-shadow: {palette["shadow"]};
    font-family: "JetBrainsMono Nerd Font", "JetBrainsMono NF", "JetBrainsMonoNL Nerd Font", "JetBrainsMonoNL NF", "JetBrainsMono Nerd Font Mono", monospace;
  }}
  .titlebar {{
    height: 44px; box-sizing: border-box;
    display: flex; align-items: center;
    padding: 0 18px; gap: 7px;
    background: {palette["titlebar"]};
    border-bottom: 1px solid {palette["border"]};
  }}
  .dot {{ width: 11px; height: 11px; border-radius: 50%; }}
  .red {{ background: #ff5f57; }}
  .yellow {{ background: #febc2e; }}
  .green {{ background: #28c840; }}
  .title {{ margin-left: 12px; font-size: 13px; letter-spacing: .02em; color: {palette["muted"]}; }}
  .label {{ margin-left: auto; font-size: 12px; color: {palette["muted"]}; opacity: .8; }}
  .terminal pre {{
    margin: 0; padding: 26px 32px;
    font: inherit; font-size: 24px; line-height: 1.5;
    color: {palette["text"]};
    white-space: pre; font-variant-ligatures: none;
  }}
  .legend {{
    width: 1160px; margin-top: 18px; padding: 20px 26px;
    box-sizing: border-box;
    background: {palette["card"]};
    border: 1px solid {palette["border"]};
    border-radius: 16px;
    box-shadow: {palette["shadow"]};
    font-family: "JetBrainsMono Nerd Font", "JetBrainsMono NF", "JetBrainsMonoNL Nerd Font", "JetBrainsMonoNL NF", "JetBrainsMono Nerd Font Mono", monospace;
  }}
  .legend h2 {{
    margin: 0; font-size: 18px; font-weight: 600; color: {palette["text"]};
  }}
  .grid {{
    display: grid; grid-template-columns: 1fr 1fr;
    gap: 8px 28px; margin-top: 14px;
  }}
  .item {{
    display: grid;     grid-template-columns: 264px 1fr;
    align-items: baseline; gap: 10px;
    font-size: 14px; line-height: 1.45;
  }}
  .tok {{ white-space: nowrap; }}
  .desc {{ color: {palette["muted"]}; }}
  .note {{
    margin-top: 14px; padding-top: 10px;
    border-top: 1px solid {palette["border"]};
    font-size: 13px; line-height: 1.45; color: {palette["muted"]};
  }}
</style></head>
<body><div class="page">
  <div class="terminal">
    <div class="titlebar">
      <span class="dot red"></span><span class="dot yellow"></span><span class="dot green"></span>
      <span class="title">claude code</span>
      <span class="label">toolbelt/statusline</span>
    </div>
    <pre>{body}</pre>
  </div>
  <div class="legend">
    <h2>What each part means</h2>
    <div class="grid">{cells}</div>
    <div class="note">Bar: green &lt;70%, yellow 70–89%, red ≥90%. Narrow terminals hide lower-priority segments via COLUMNS.</div>
  </div>
</div></body></html>
"""

def main():
    hero = run(hero_payload)
    normal = run(normal_payload)
    narrow = run(hero_payload, 35)
    print("hero:")
    print(hero)
    print("normal:")
    print(normal)
    print("narrow:")
    print(narrow)

    shot(annotated_page(hero, DARK, "Toolbelt statusline anatomy"), ASSETS / "statusline-dark.png", 680)
    shot(annotated_page(hero, LIGHT, "Toolbelt statusline anatomy"), ASSETS / "statusline-light.png", 680)
    shot(card(normal, DARK, "Toolbelt statusline - 1M", 260), ASSETS / "statusline-1m-dark.png", 260)
    shot(card(normal, LIGHT, "Toolbelt statusline - 1M", 260), ASSETS / "statusline-1m-light.png", 260)
    shot(card(narrow, DARK, "Toolbelt statusline - narrow", 260, 640, 20, "COLUMNS=35"), ASSETS / "statusline-narrow-dark.png", 260, 680)
    shot(card(narrow, LIGHT, "Toolbelt statusline - narrow", 260, 640, 20, "COLUMNS=35"), ASSETS / "statusline-narrow-light.png", 260, 680)
    narrow30 = run(divergence_payload, 30)
    shot(card(narrow30, DARK, "Toolbelt statusline - narrow 30", 260, 560, 20, "COLUMNS=30"), ASSETS / "statusline-narrow30-dark.png", 260, 600)
    shot(card(narrow30, LIGHT, "Toolbelt statusline - narrow 30", 260, 560, 20, "COLUMNS=30"), ASSETS / "statusline-narrow30-light.png", 260, 600)
    saved_warn = os.environ.get("TOOLBELT_WARN_1M")
    saved_usage = os.environ.get("TOOLBELT_USAGE_API")
    os.environ["TOOLBELT_WARN_1M"] = "1"
    os.environ["TOOLBELT_USAGE_API"] = "0"
    warn = run(normal_payload)
    if saved_warn is None:
        os.environ.pop("TOOLBELT_WARN_1M", None)
    else:
        os.environ["TOOLBELT_WARN_1M"] = saved_warn
    if saved_usage is None:
        os.environ.pop("TOOLBELT_USAGE_API", None)
    else:
        os.environ["TOOLBELT_USAGE_API"] = saved_usage
    shot(card(warn, DARK, "Toolbelt statusline - 1M warning", 260), ASSETS / "statusline-warn1m-dark.png", 260)
    shot(card(warn, LIGHT, "Toolbelt statusline - 1M warning", 260), ASSETS / "statusline-warn1m-light.png", 260)
    usage_cache = TMP / f"claude-statusline-{os.getuid()}" / "claude-usage.json"
    usage_cache.parent.mkdir(parents=True, exist_ok=True)
    usage_cache.write_text(json.dumps({"monthly": {"usedPercent": 42}, "extraUsage": {"spent": 840, "spendLimit": 2000, "currency": "USD"}}), encoding="utf-8")
    enterprise = run(normal_payload)
    print("enterprise:")
    print(enterprise)
    shot(card(enterprise, DARK, "Toolbelt statusline - enterprise", 260), ASSETS / "statusline-enterprise-preview.png", 260)
    shot(card(enterprise, LIGHT, "Toolbelt statusline - enterprise", 260), ASSETS / "statusline-enterprise-light.png", 260)
    saved_icons = os.environ.get("TOOLBELT_ICONS")
    os.environ["TOOLBELT_ICONS"] = "ascii"
    ascii_hero = run(hero_payload)
    if saved_icons is None:
        os.environ.pop("TOOLBELT_ICONS", None)
    else:
        os.environ["TOOLBELT_ICONS"] = saved_icons
    shot(card(ascii_hero, DARK, "Toolbelt statusline - ascii icons", 260), ASSETS / "statusline-ascii-dark.png", 260)
    shot(card(ascii_hero, LIGHT, "Toolbelt statusline - ascii icons", 260), ASSETS / "statusline-ascii-light.png", 260)
    divergence = run(divergence_payload)
    print("divergence:")
    print(divergence)
    shot(card(divergence, DARK, "Toolbelt statusline - auto-compact", 260), ASSETS / "statusline-autocompact-dark.png", 260)
    shot(card(divergence, LIGHT, "Toolbelt statusline - auto-compact", 260), ASSETS / "statusline-autocompact-light.png", 260)


try:
    main()
finally:
    shutil.rmtree(WORK, ignore_errors=True)
