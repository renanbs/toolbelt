#!/usr/bin/env bash
# Usage-API fallback tests. Run from the repository root or this directory.
set -u

saved_home=${HOME-}
saved_claude_config=${CLAUDE_CONFIG_DIR-}
saved_tmpdir=${TMPDIR-}
saved_config=${TOOLBELT_CONFIG-}
saved_icons=${TOOLBELT_ICONS-}
saved_segments=${TOOLBELT_SEGMENTS-}
saved_usage_api=${TOOLBELT_USAGE_API-}
saved_fixture=${TOOLBELT_USAGE_FIXTURE_FILE-}
saved_usage_url=${TOOLBELT_USAGE_URL-}
saved_no_color=${NO_COLOR-}
saved_columns=${COLUMNS-}
saved_user=${USER-}

SCRIPT=${SCRIPT:-"$(cd "$(dirname "$0")/.." && pwd)/statusline.sh"}
WORK=$(mktemp -d "${TMPDIR:-/tmp}/toolbelt-usage-test.XXXXXX")
export TMPDIR="$WORK/cache-root"
mkdir -p "$TMPDIR"
export HOME="$WORK/home"
mkdir -p "$HOME"
export CLAUDE_CONFIG_DIR="$WORK/claude-config"
mkdir -p "$CLAUDE_CONFIG_DIR"
export TOOLBELT_CONFIG="$WORK/no-config"
export TOOLBELT_ICONS=ascii
export TOOLBELT_USAGE_API=1
export NO_COLOR=1
export COLUMNS=120
unset TOOLBELT_SEGMENTS TOOLBELT_USAGE_URL TOOLBELT_USAGE_FIXTURE_FILE
CACHE_DIR="$TMPDIR/claude-statusline-${UID:-0}"
server_pid=""
cleanup() {
  [ -n "$server_pid" ] && kill "$server_pid" 2>/dev/null
  [ "${KEEP:-0}" = "1" ] || rm -rf "$WORK"
}
trap cleanup EXIT

pass=0; fail=0
ok() { printf 'PASS %s\n' "$*"; pass=$((pass + 1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail + 1)); }

expect_contains() {
  case "$2" in
    *"$3"*) ok "$1" ;;
    *) bad "$1 (missing '$3' in: $2)" ;;
  esac
}

expect_not_contains() {
  case "$2" in
    *"$3"*) bad "$1 (unexpected '$3' in: $2)" ;;
    *) ok "$1" ;;
  esac
}

reset_cache() {
  case "$CACHE_DIR" in
    "$WORK"/*) rm -rf "$CACHE_DIR" ;;
    *) bad "refusing to reset cache outside WORK: $CACHE_DIR"; return ;;
  esac
  mkdir -p "$CACHE_DIR"
}

write_credentials() {
  printf '{"claudeAiOauth":{"accessToken":"dummy-token","expiresAt":9999999999999,"refreshToken":"dummy-refresh","subscriptionType":"enterprise"}}' \
    > "$CLAUDE_CONFIG_DIR/.credentials.json"
}

run_fetch() {
  "$SCRIPT" --fetch-usage </dev/null >/dev/null 2>&1
}

# Payload without rate_limits, like an Enterprise seat exposes.
payload="$WORK/payload.json"
python3 - "$payload" "$WORK" <<'PY'
import json, sys
out, work = sys.argv[1], sys.argv[2]
with open(out, "w", encoding="utf-8") as handle:
    json.dump({
        "model": {"display_name": "Opus"},
        "workspace": {"current_dir": work},
        "context_window": {"used_percentage": 20.0, "context_window_size": 200000,
                           "total_input_tokens": 40000, "total_output_tokens": 0},
        "cost": {"total_cost_usd": 0.01, "total_duration_ms": 5000},
        "transcript_path": work + "/s.jsonl",
        "session_id": "usage-test",
        "effort": {"level": "low"},
    }, handle)
PY

render() {
  "$SCRIPT" < "$payload"
}

cat > "$WORK/spend.json" <<'EOF'
{"spend":{"used":{"amount_minor":84000,"currency":"USD","exponent":2},"limit":{"amount_minor":200000,"currency":"USD","exponent":2},"percent":42,"enabled":true}}
EOF
cat > "$WORK/spend-no-percent.json" <<'EOF'
{"spend":{"used":{"amount_minor":50000,"currency":"USD","exponent":2},"limit":{"amount_minor":200000,"currency":"USD","exponent":2},"enabled":true}}
EOF
cat > "$WORK/legacy.json" <<'EOF'
{"extra_usage":{"is_enabled":true,"monthly_limit":200000,"used_credits":50000,"currency":"USD","decimal_places":2}}
EOF
cat > "$WORK/pro.json" <<'EOF'
{"five_hour":{"used_percentage":42,"resets_at":4102444800},"seven_day":{"used_percentage":18,"resets_at":4102444800},"spend":{"used":{"amount_minor":99000,"currency":"USD","exponent":2},"limit":{"amount_minor":100000,"currency":"USD","exponent":2},"percent":99,"enabled":true}}
EOF
printf 'not json{' > "$WORK/malformed.json"

# 1. Enterprise spend (new format) -> monthly cache + 30d render, token never cached.
reset_cache; write_credentials
TOOLBELT_USAGE_FIXTURE_FILE="$WORK/spend.json" run_fetch
if jq -e '.monthly.usedPercent == 42 and .monthly.windowMinutes == 43200 and .session == null' \
  "$CACHE_DIR/claude-usage.json" >/dev/null 2>&1; then
  ok "enterprise spend maps to monthly window"
else
  bad "enterprise spend maps to monthly window"
fi
expect_contains "enterprise renders 30d" "$(render)" "30d ████░░░░░░ 42% · \$840/\$2k"
if grep -q "dummy-token" "$CACHE_DIR/claude-usage.json" 2>/dev/null; then
  bad "cache must not contain the access token"
else
  ok "cache must not contain the access token"
fi
if [ ! -e "$CACHE_DIR/claude-usage-retry-after" ]; then
  ok "successful fetch leaves no retry suppression"
else
  bad "successful fetch leaves no retry suppression"
fi

# 2. Spend without percent -> percent computed from used/limit.
reset_cache; write_credentials
TOOLBELT_USAGE_FIXTURE_FILE="$WORK/spend-no-percent.json" run_fetch
if jq -e '.monthly.usedPercent == 25' "$CACHE_DIR/claude-usage.json" >/dev/null 2>&1; then
  ok "spend percent computed from amounts"
else
  bad "spend percent computed from amounts"
fi

# 3. Legacy extra_usage -> monthly from monthly_limit/used_credits minor units.
reset_cache; write_credentials
TOOLBELT_USAGE_FIXTURE_FILE="$WORK/legacy.json" run_fetch
if jq -e '.monthly.usedPercent == 25 and .extraUsage.spendLimit == 2000' \
  "$CACHE_DIR/claude-usage.json" >/dev/null 2>&1; then
  ok "legacy extra_usage maps to monthly window"
else
  bad "legacy extra_usage maps to monthly window"
fi

# 4. Pro windows present -> monthly suppressed, windows cached and rendered.
reset_cache; write_credentials
TOOLBELT_USAGE_FIXTURE_FILE="$WORK/pro.json" run_fetch
if jq -e '.monthly == null and .session.usedPercent == 42 and .weekly.usedPercent == 18' \
  "$CACHE_DIR/claude-usage.json" >/dev/null 2>&1; then
  ok "plan windows suppress monthly"
else
  bad "plan windows suppress monthly"
fi
pro_out=$(render)
expect_contains "cached windows render 5h" "$pro_out" "5h ████░░░░░░ 42%"
expect_not_contains "cached windows render no 30d" "$pro_out" "30d"

# 5. Detached spawn: first render omits, a later render shows the fetched value.
reset_cache; write_credentials
export TOOLBELT_USAGE_FIXTURE_FILE="$WORK/spend.json"
first_out=$(render)
expect_not_contains "first render omits 30d while fetching" "$first_out" "30d"
spawned=0
i=0
while [ "$i" -lt 50 ]; do
  if jq -e '.monthly.usedPercent == 42' "$CACHE_DIR/claude-usage.json" >/dev/null 2>&1; then
    spawned=1; break
  fi
  sleep 0.1; i=$((i + 1))
done
unset TOOLBELT_USAGE_FIXTURE_FILE
if [ "$spawned" = "1" ]; then
  ok "render spawns detached fetch"
  expect_contains "later render shows fetched 30d" "$(render)" "30d ████░░░░░░ 42% · \$840/\$2k"
else
  bad "render spawns detached fetch"
fi

# 6. Opt-out: usage_api=0 never spawns and renders no rate line.
reset_cache; write_credentials
out=$(TOOLBELT_USAGE_API=0 TOOLBELT_USAGE_FIXTURE_FILE="$WORK/spend.json" render)
sleep 0.5
expect_not_contains "opt-out renders no 30d" "$out" "30d"
if [ -e "$CACHE_DIR/claude-usage.json" ]; then
  bad "opt-out must not fetch"
else
  ok "opt-out must not fetch"
fi

# 7. Malformed response -> no cache, retry suppression written, exit 0.
reset_cache; write_credentials
TOOLBELT_USAGE_FIXTURE_FILE="$WORK/malformed.json" run_fetch
if [ ! -e "$CACHE_DIR/claude-usage.json" ] && [ -f "$CACHE_DIR/claude-usage-retry-after" ]; then
  ok "malformed response writes no cache and suppresses retry"
else
  bad "malformed response writes no cache and suppresses retry"
fi

# 8. No token anywhere -> no cache (API-key billing path never fetches with a key).
reset_cache; rm -f "$CLAUDE_CONFIG_DIR/.credentials.json"
TOOLBELT_USAGE_FIXTURE_FILE="$WORK/spend.json" run_fetch
if [ ! -e "$CACHE_DIR/claude-usage.json" ]; then
  ok "missing OAuth token writes no cache"
else
  bad "missing OAuth token writes no cache"
fi

# 9. macOS Keychain via stubbed `security`: default service name.
stub_bin="$WORK/stub-bin"
mkdir -p "$stub_bin"
cat > "$stub_bin/security" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$TOOLBELT_STUB_LOG"
printf '%s' '{"claudeAiOauth":{"accessToken":"keychain-dummy-token","expiresAt":9999999999999,"subscriptionType":"enterprise"}}'
EOF
chmod +x "$stub_bin/security"
reset_cache; write_credentials; rm -f "$CLAUDE_CONFIG_DIR/.credentials.json"
TOOLBELT_STUB_LOG="$WORK/stub.log" \
  env -u CLAUDE_CONFIG_DIR PATH="$stub_bin:$PATH" TOOLBELT_STUB_LOG="$WORK/stub.log" \
  TOOLBELT_USAGE_FIXTURE_FILE="$WORK/spend.json" "$SCRIPT" --fetch-usage </dev/null >/dev/null 2>&1
if grep -q "find-generic-password -s Claude Code-credentials -a " "$WORK/stub.log" 2>/dev/null \
  && jq -e '.monthly.usedPercent == 42' "$CACHE_DIR/claude-usage.json" >/dev/null 2>&1; then
  ok "keychain stub supplies token with default service"
else
  bad "keychain stub supplies token with default service"
fi
if grep -q "keychain-dummy-token" "$CACHE_DIR/claude-usage.json" 2>/dev/null; then
  bad "keychain token must not be cached"
else
  ok "keychain token must not be cached"
fi

# 10. Custom CLAUDE_CONFIG_DIR -> sha256-suffixed service; invalid USER -> fallback account.
reset_cache; rm -f "$WORK/stub.log"
expected_suffix=$(CLAUDE_CONFIG_DIR="$CLAUDE_CONFIG_DIR" python3 -c \
  'import hashlib,os,unicodedata;print(hashlib.sha256(unicodedata.normalize("NFC",os.environ["CLAUDE_CONFIG_DIR"]).encode()).hexdigest()[:8])')
env USER="svc@corp" PATH="$stub_bin:$PATH" TOOLBELT_STUB_LOG="$WORK/stub.log" \
  TOOLBELT_USAGE_FIXTURE_FILE="$WORK/spend.json" "$SCRIPT" --fetch-usage </dev/null >/dev/null 2>&1
if grep -q "Claude Code-credentials-$expected_suffix" "$WORK/stub.log" 2>/dev/null \
  && grep -q -- "-a claude-code-user" "$WORK/stub.log" 2>/dev/null; then
  ok "custom config dir uses suffixed service and fallback account"
else
  bad "custom config dir uses suffixed service and fallback account"
fi

# 11. Real HTTP path against a loopback stub: Bearer header sent, 401 backs off ~1h.
reset_cache; write_credentials
cat > "$WORK/stub_server.py" <<'PY'
import sys
from http.server import BaseHTTPRequestHandler, HTTPServer

class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        with open(sys.argv[2], "a", encoding="utf-8") as handle:
            handle.write(self.headers.get("Authorization", "") + "\n")
        body = b'{"error":"unauthorized"}'
        self.send_response(401)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass

server = HTTPServer(("127.0.0.1", 0), Handler)
server.timeout = 5
with open(sys.argv[1], "w", encoding="utf-8") as handle:
    handle.write(str(server.server_address[1]))
server.handle_request()
PY
python3 "$WORK/stub_server.py" "$WORK/port" "$WORK/auth.log" &
server_pid=$!
i=0
while [ "$i" -lt 50 ] && [ ! -s "$WORK/port" ]; do sleep 0.1; i=$((i + 1)); done
port=$(cat "$WORK/port" 2>/dev/null || true)
case "$port" in ''|*[!0-9]*) bad "stub server started" ;;
  *)
    env -u http_proxy -u https_proxy -u HTTP_PROXY -u HTTPS_PROXY \
      TOOLBELT_USAGE_URL="http://127.0.0.1:$port/api/oauth/usage" \
      "$SCRIPT" --fetch-usage </dev/null >/dev/null 2>&1
    wait "$server_pid" 2>/dev/null
    server_pid=""
    retry_until=$(cat "$CACHE_DIR/claude-usage-retry-after" 2>/dev/null || true)
    retry_delta=0
    case "$retry_until" in ''|*[!0-9]*) ;; *) retry_delta=$((retry_until - $(date +%s))) ;; esac
    if grep -q "Bearer dummy-token" "$WORK/auth.log" 2>/dev/null \
      && [ "$retry_delta" -ge 3500 ] && [ "$retry_delta" -le 3600 ] \
      && [ ! -e "$CACHE_DIR/claude-usage.json" ]; then
      ok "401 sends Bearer token and backs off about an hour"
    else
      bad "401 sends Bearer token and backs off about an hour"
    fi
    ;;
esac

# 12. Narrow terminal: cascade drops the mini-bar/money to plain text.
reset_cache; write_credentials
TOOLBELT_USAGE_FIXTURE_FILE="$WORK/spend.json" run_fetch
narrow_out=$(export COLUMNS=20; render)
expect_contains "narrow enterprise renders plain 30d" "$narrow_out" "30d 42%"
expect_not_contains "narrow enterprise drops the rate bar" "$narrow_out" "████"

if [ -n "$saved_home" ]; then export HOME="$saved_home"; else unset HOME; fi
if [ -n "$saved_claude_config" ]; then export CLAUDE_CONFIG_DIR="$saved_claude_config"; else unset CLAUDE_CONFIG_DIR; fi
if [ -n "$saved_tmpdir" ]; then export TMPDIR="$saved_tmpdir"; else unset TMPDIR; fi
if [ -n "$saved_config" ]; then export TOOLBELT_CONFIG="$saved_config"; else unset TOOLBELT_CONFIG; fi
if [ -n "$saved_icons" ]; then export TOOLBELT_ICONS="$saved_icons"; else unset TOOLBELT_ICONS; fi
if [ -n "$saved_segments" ]; then export TOOLBELT_SEGMENTS="$saved_segments"; else unset TOOLBELT_SEGMENTS; fi
if [ -n "$saved_usage_api" ]; then export TOOLBELT_USAGE_API="$saved_usage_api"; else unset TOOLBELT_USAGE_API; fi
if [ -n "$saved_fixture" ]; then export TOOLBELT_USAGE_FIXTURE_FILE="$saved_fixture"; else unset TOOLBELT_USAGE_FIXTURE_FILE; fi
if [ -n "$saved_usage_url" ]; then export TOOLBELT_USAGE_URL="$saved_usage_url"; else unset TOOLBELT_USAGE_URL; fi
if [ -n "$saved_no_color" ]; then export NO_COLOR="$saved_no_color"; else unset NO_COLOR; fi
if [ -n "$saved_columns" ]; then export COLUMNS="$saved_columns"; else unset COLUMNS; fi
if [ -n "$saved_user" ]; then export USER="$saved_user"; else unset USER; fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
exit 0
