#!/usr/bin/env bash
# Status-line tests. Run from the repository root or from this directory.
set -u

saved_no_color=${NO_COLOR-}
saved_icons=${TOOLBELT_ICONS-}
saved_warn_1m=${TOOLBELT_WARN_1M-}
saved_segments=${TOOLBELT_SEGMENTS-}
saved_git_dirty=${TOOLBELT_GIT_DIRTY-}
saved_usage_api=${TOOLBELT_USAGE_API-}
saved_config=${TOOLBELT_CONFIG-}
saved_columns=${COLUMNS-}
unset NO_COLOR TOOLBELT_ICONS TOOLBELT_WARN_1M TOOLBELT_SEGMENTS TOOLBELT_GIT_DIRTY TOOLBELT_USAGE_API
# The payload-driven suite must never spawn the background usage fetcher.
export TOOLBELT_USAGE_API=0

SCRIPT=${SCRIPT:-"$(cd "$(dirname "$0")/.." && pwd)/statusline.sh"}
WORK=$(mktemp -d "${TMPDIR:-/tmp}/statusline-test.XXXXXX")
export TMPDIR="$WORK/cache"
mkdir -p "$TMPDIR"
export GIT_CEILING_DIRECTORIES="$WORK"
export COLUMNS=120
export TOOLBELT_CONFIG="$WORK/no-config"
cleanup() { [ "${KEEP:-0}" = "1" ] || rm -rf "$WORK"; }
trap cleanup EXIT

pass=0; fail=0
ESC=$'\033'
RESET="${ESC}[0m"; CYAN="${ESC}[36m"; GREEN="${ESC}[32m"; YELLOW="${ESC}[33m"; RED="${ESC}[31m"; MAGENTA="${ESC}[35m"; DIM="${ESC}[2m"
CTX_ICON=$(printf '\356\255\277')

render() {
  local s=$1
  s=${s//"$CYAN"/[cyan]}; s=${s//"$GREEN"/[green]}; s=${s//"$YELLOW"/[yellow]}
  s=${s//"$RED"/[red]}; s=${s//"$MAGENTA"/[magenta]}; s=${s//"$DIM"/[dim]}; s=${s//"$RESET"/[reset]}
  printf '%s\n' "$s"
}

check() {
  local name=$1 payload=$2 expected=$3 cwd=$4 actual rc
  actual=$(cd "$cwd" && "$SCRIPT" < "$payload"); rc=$?
  if [ "$rc" -ne 0 ]; then
    printf 'FAIL %s: exit %s\n' "$name" "$rc"; fail=$((fail + 1)); return
  fi
  if [ "$actual" = "$expected" ]; then
    printf 'PASS %s\n' "$name"; pass=$((pass + 1))
  else
    printf 'FAIL %s: output mismatch\n' "$name"
    printf -- '--- expected ---\n'; render "$expected"
    printf -- '--- actual ---\n'; render "$actual"
    fail=$((fail + 1))
  fi
}

bad() {
  printf 'FAIL %s\n' "$*"
  fail=$((fail + 1))
}

old_touch() {
  local file=$1 stamp
  if stamp=$(date -d '6 seconds ago' +%Y%m%d%H%M.%S 2>/dev/null); then
    touch -t "$stamp" "$file"
  elif stamp=$(date -v-6S +%Y%m%d%H%M.%S 2>/dev/null); then
    touch -t "$stamp" "$file"
  else
    return 1
  fi
}

mk_payload() {
  local out=$1 model=$2 dir=$3 pct=$4 ctx=$5 used=$6 cost=$7 dur=$8 tp=$9 sid=${10} effort=${11}
  python3 - "$out" "$model" "$dir" "$pct" "$ctx" "$used" "$cost" "$dur" "$tp" "$sid" "$effort" <<'PY'
import json, sys
out, model, directory, pct, ctx, used, cost, dur, tp, sid, effort = sys.argv[1:]
with open(out, "w", encoding="utf-8") as handle:
    json.dump({
        "model": {"display_name": model},
        "workspace": {"current_dir": directory},
        "context_window": {
            "used_percentage": float(pct),
            "context_window_size": int(ctx),
            "total_input_tokens": int(used),
            "total_output_tokens": 0,
        },
        "cost": {"total_cost_usd": float(cost), "total_duration_ms": int(dur)},
        "transcript_path": tp,
        "session_id": sid,
        "effort": {"level": effort},
    }, handle)
PY
}

mkdir -p "$WORK/repo/sub" "$WORK/plain/dir3" "$WORK/plain/empty-dir" "$WORK/projects/-test"
git -C "$WORK/repo" init -q -b feature/test
touch "$WORK/projects/-test/s1.jsonl" "$WORK/projects/-test/s2.jsonl" "$WORK/projects/-test/s3.jsonl"

p1="$WORK/p1.json"
mk_payload "$p1" "Opus" "$WORK/repo/sub" 20.9 200000 40000 1.234 70000 "$WORK/projects/-test/s1.jsonl" "s1" "high"
exp1="${CYAN}[Opus]${RESET} ${MAGENTA}󰧑 high${RESET}  sub |  feature/test
${GREEN}${CTX_ICON} ctx${RESET} ${GREEN}██░░░░░░░░${RESET} 20% ac | 40K/200K 20% full | ${YELLOW} \$1.23${RESET} |  1m10s"

p2="$WORK/p2.json"
mk_payload "$p2" "Sonnet" "$WORK/repo/sub" 75 1000000 750000 2.5 125000 "$WORK/projects/-test/s2.jsonl" "s2" "xhigh"
exp2="${CYAN}[Sonnet]${RESET} ${MAGENTA}󰧑 xhigh${RESET}  sub |  feature/test
${YELLOW}${CTX_ICON} ctx${RESET} ${YELLOW}███████░░░${RESET} 75% ac | 750K/1M 75% full | ${YELLOW} \$2.50${RESET} |  2m05s"

p3="$WORK/p3.json"
mk_payload "$p3" "Opus" "$WORK/plain/dir3" 95 500000 475000 0.5 61000 "$WORK/projects/-test/s3.jsonl" "s3" "max"
exp3="${CYAN}[Opus]${RESET} ${MAGENTA}󰧑 max${RESET}  dir3
${RED}${CTX_ICON} ctx${RESET} ${RED}█████████░${RESET} 95% ac | 475K/500K 95% full | ${YELLOW} \$0.50${RESET} |  1m01s"

s4dir="$WORK/projects/-test/s4"
mkdir -p "$s4dir/subagents"
touch "$WORK/projects/-test/s4.jsonl"
cat > "$s4dir/subagents/agent-opus.jsonl" <<'EOF'
{"type":"assistant","message":{"id":"msg_opus_dup","role":"assistant","model":"claude-opus-4-1","usage":{"input_tokens":10000,"output_tokens":2000,"cache_creation_input_tokens":300,"cache_read_input_tokens":45}}}
{"type":"assistant","message":{"id":"msg_opus_dup","role":"assistant","model":"claude-opus-4-1","usage":{"input_tokens":10000,"output_tokens":2000,"cache_creation_input_tokens":300,"cache_read_input_tokens":45}}}
{"type":"assistant","message":{"id":"msg_opus_last","role":"assistant","model":"claude-opus-4-5","usage":{"input_tokens":0,"output_tokens":0,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}
EOF
cat > "$s4dir/subagents/agent-haiku.jsonl" <<'EOF'
{"type":"assistant","message":{"role":"assistant","model":"claude-haiku-4-5","usage":{"input_tokens":800,"output_tokens":0,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}
{"type":"assistant","message":{"role":"assistant","model":"<synthetic>","usage":{"input_tokens":999999,"output_tokens":0,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}
EOF
p4="$WORK/p4.json"
mk_payload "$p4" "Opus" "$WORK/repo/sub" 20 200000 40000 0.01 5000 "$WORK/projects/-test/s4.jsonl" "s4" "low"
exp4="${CYAN}[Opus]${RESET} ${MAGENTA}󰧑 low${RESET}  sub |  feature/test
${GREEN}${CTX_ICON} ctx${RESET} ${GREEN}██░░░░░░░░${RESET} 20% ac | 40K/200K 20% full | ${YELLOW} \$0.01${RESET} |  0m05s
${DIM}↳ sub-agents: Haiku x1 (800 tok), Opus x1 (12.3K tok)${RESET}"

printf '{}\n' > "$WORK/p5.json"
exp5="${CYAN}[unknown]${RESET}  empty-dir
${GREEN}${CTX_ICON} ctx${RESET} ${GREEN}░░░░░░░░░░${RESET}  0% ac | 0/200K 0% full | ${YELLOW} \$0.00${RESET} |  0m00s"

p5b="$WORK/p5b.json"
python3 - "$p5b" "$WORK/plain/dir3" <<'PY'
import json, sys
out, directory = sys.argv[1:]
with open(out, "w", encoding="utf-8") as handle:
    json.dump({"cwd": directory, "model": {"display_name": "Haiku"}, "transcript_path": "", "session_id": "s5b", "effort": {"level": None}}, handle)
PY
exp5b="${CYAN}[Haiku]${RESET}  dir3
${GREEN}${CTX_ICON} ctx${RESET} ${GREEN}░░░░░░░░░░${RESET}  0% ac | 0/200K 0% full | ${YELLOW} \$0.00${RESET} |  0m00s"

p7="$WORK/p7.json"
mk_payload "$p7" "Opus" "$WORK/plain/dir3" 50 128000 64000 0.1 10000 "$WORK/projects/-test/s7.jsonl" "s7" "medium"
exp7="${CYAN}[Opus]${RESET} ${MAGENTA}󰧑 medium${RESET}  dir3
${GREEN}${CTX_ICON} ctx${RESET} ${GREEN}█████░░░░░${RESET} 50% ac | 64K/128K 50% full | ${YELLOW} \$0.10${RESET} |  0m10s"

p8="$WORK/p8.json"
mk_payload "$p8" "Opus" "$WORK/plain/dir3" 50 1500000 750000 0.1 10000 "$WORK/projects/-test/s8.jsonl" "s8" "medium"
exp8="${CYAN}[Opus]${RESET} ${MAGENTA}󰧑 medium${RESET}  dir3
${GREEN}${CTX_ICON} ctx${RESET} ${GREEN}█████░░░░░${RESET} 50% ac | 750K/1.5M 50% full | ${YELLOW} \$0.10${RESET} |  0m10s"

p9="$WORK/p9.json"
mk_payload "$p9" "Opus" "$WORK/plain/dir3" 6.2 200000 12345 0.05 5000 "$WORK/projects/-test/s9.jsonl" "s9" "low"
exp9="${CYAN}[Opus]${RESET} ${MAGENTA}󰧑 low${RESET}  dir3
${GREEN}${CTX_ICON} ctx${RESET} ${GREEN}░░░░░░░░░░${RESET}  6% ac | 12.3K/200K 6% full | ${YELLOW} \$0.05${RESET} |  0m05s"

s10dir="$WORK/projects/-test/s10"
mkdir -p "$s10dir/subagents"
touch "$WORK/projects/-test/s10.jsonl"
cat > "$s10dir/subagents/agent-opus.jsonl" <<'EOF'
{"type":"assistant","message":{"role":"assistant","model":"claude-opus-4-5","usage":{"input_tokens":10000,"output_tokens":2000,"cache_creation_input_tokens":300,"cache_read_input_tokens":45}}}
EOF
cat > "$s10dir/subagents/agent-haiku.jsonl" <<'EOF'
{"type":"assistant","message":{"role":"assistant","model":"claude-haiku-4-5","usage":{"input_tokens":800,"output_tokens":0,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}
EOF

s11dir="$WORK/projects/-test/s11"
mkdir -p "$s11dir/subagents"
touch "$WORK/projects/-test/s11.jsonl"
cat > "$s11dir/subagents/agent-sonnet.jsonl" <<'EOF'
{"type":"assistant","message":{"role":"assistant","model":"claude-sonnet-4-5","usage":{"input_tokens":2000,"output_tokens":0,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}
EOF

p10="$WORK/p10.json"
mk_payload "$p10" "Opus" "$WORK/plain/dir3" 20 200000 40000 0.01 5000 "$WORK/projects/-test/s10.jsonl" "s10" "low"
exp_p10_800="${CYAN}[Opus]${RESET} ${MAGENTA}󰧑 low${RESET}  dir3
${GREEN}${CTX_ICON} ctx${RESET} ${GREEN}██░░░░░░░░${RESET} 20% ac | 40K/200K 20% full | ${YELLOW} \$0.01${RESET} |  0m05s
${DIM}↳ sub-agents: Haiku x1 (800 tok), Opus x1 (12.3K tok)${RESET}"
exp_p10_900="${CYAN}[Opus]${RESET} ${MAGENTA}󰧑 low${RESET}  dir3
${GREEN}${CTX_ICON} ctx${RESET} ${GREEN}██░░░░░░░░${RESET} 20% ac | 40K/200K 20% full | ${YELLOW} \$0.01${RESET} |  0m05s
${DIM}↳ sub-agents: Haiku x1 (900.0K tok), Opus x1 (12.3K tok)${RESET}"

p11="$WORK/p11.json"
mk_payload "$p11" "Opus" "$WORK/plain/dir3" 20 200000 40000 0.01 5000 "$WORK/projects/-test/s11.jsonl" "s11" "low"
exp_p11="${CYAN}[Opus]${RESET} ${MAGENTA}󰧑 low${RESET}  dir3
${GREEN}${CTX_ICON} ctx${RESET} ${GREEN}██░░░░░░░░${RESET} 20% ac | 40K/200K 20% full | ${YELLOW} \$0.01${RESET} |  0m05s
${DIM}↳ sub-agents: Sonnet x1 (2.0K tok)${RESET}"

check "1. 20.9% / 40K / 200K / git" "$p1" "$exp1" "$WORK/repo/sub"
check "2. 75% / 750K / 1M: silent" "$p2" "$exp2" "$WORK/repo/sub"
check "3. 95% / 475K / 500K: no warning" "$p3" "$exp3" "$WORK"
check "4. subagents / 40K / 200K" "$p4" "$exp4" "$WORK/repo/sub"
check "5. {} -> 0/200K" "$WORK/p5.json" "$exp5" "$WORK/plain/empty-dir"
check "6. .cwd -> 0/200K" "$p5b" "$exp5b" "$WORK"
check "7. 64K/128K" "$p7" "$exp7" "$WORK"
check "8. 750K/1.5M" "$p8" "$exp8" "$WORK"
check "9. 12.3K decimal" "$p9" "$exp9" "$WORK"

if locale -a 2>/dev/null | grep -qi '^pt_BR'; then
  saved_lc_all=${LC_ALL-}
  export LC_ALL=pt_BR.utf8
  check "10. locale pt_BR: dot cost + compact tokens" "$p1" "$exp1" "$WORK/repo/sub"
  if [ -n "$saved_lc_all" ]; then export LC_ALL="$saved_lc_all"; else unset LC_ALL; fi
else
  printf 'SKIP 10. locale pt_BR not installed\n'
fi

export TOOLBELT_ICONS=ascii
exp_ascii3="${CYAN}[Opus]${RESET} ${MAGENTA}effort: max${RESET} dir: dir3
${RED}ctx${RESET} ${RED}█████████░${RESET} 95% ac | 475K/500K 95% full | ${YELLOW} \$0.50${RESET} | t: 1m01s"
check "11. ascii icons" "$p3" "$exp_ascii3" "$WORK"

export NO_COLOR=1
exp_nocolor3="[Opus] effort: max dir: dir3
ctx █████████░ 95% ac | 475K/500K 95% full |  \$0.50 | t: 1m01s"
check "12. NO_COLOR" "$p3" "$exp_nocolor3" "$WORK"
unset NO_COLOR
unset TOOLBELT_ICONS

cat > "$WORK/statusline.conf" <<'EOF'
icons=ascii
segments=effort,folder,context,cost,duration,warning
EOF
export TOOLBELT_CONFIG="$WORK/statusline.conf"
check "12b. config file" "$p3" "$exp_ascii3" "$WORK"
export TOOLBELT_CONFIG="$WORK/no-config"

export TOOLBELT_WARN_1M=1
exp_1m_warn="${CYAN}[Sonnet]${RESET} ${MAGENTA}󰧑 xhigh${RESET}  sub |  feature/test
${YELLOW}${CTX_ICON} ctx${RESET} ${YELLOW}███████░░░${RESET} 75% ac | 750K/1M 75% full | ${YELLOW} \$2.50${RESET} |  2m05s | ${YELLOW} 1M context${RESET}"
check "13. 1M opt-in warning" "$p2" "$exp_1m_warn" "$WORK/repo/sub"
unset TOOLBELT_WARN_1M

cache_dir="$TMPDIR/claude-statusline-$(id -u)"
branch_key=$(printf '%s' "$WORK/repo/sub" | cksum | awk '{print $1}')
branch_cache="$cache_dir/branch-$branch_key"

exp1_dirty="${CYAN}[Opus]${RESET} ${MAGENTA}󰧑 high${RESET}  sub |  feature/test*2
${GREEN}${CTX_ICON} ctx${RESET} ${GREEN}██░░░░░░░░${RESET} 20% ac | 40K/200K 20% full | ${YELLOW} \$1.23${RESET} |  1m10s"
check "14. branch clean" "$p1" "$exp1" "$WORK/repo/sub"
touch "$WORK/repo/dirty.txt" "$WORK/repo/dirty2.txt"
if old_touch "$branch_cache"; then
  check "14b. git dirty marker" "$p1" "$exp1_dirty" "$WORK/repo/sub"
else
  bad "cannot age branch cache"
fi
export TOOLBELT_GIT_DIRTY=0
if old_touch "$branch_cache"; then
  check "14d. git dirty disabled" "$p1" "$exp1" "$WORK/repo/sub"
else
  bad "cannot age branch cache"
fi
unset TOOLBELT_GIT_DIRTY
rm -f "$WORK/repo/dirty.txt" "$WORK/repo/dirty2.txt"
if old_touch "$branch_cache"; then
  check "14c. git clean again" "$p1" "$exp1" "$WORK/repo/sub"
else
  bad "cannot age branch cache"
fi

exp1_cache="${CYAN}[Opus]${RESET} ${MAGENTA}󰧑 high${RESET}  sub |  cache-branch
${GREEN}${CTX_ICON} ctx${RESET} ${GREEN}██░░░░░░░░${RESET} 20% ac | 40K/200K 20% full | ${YELLOW} \$1.23${RESET} |  1m10s"
check "15. branch cache warm" "$p1" "$exp1" "$WORK/repo/sub"
git -C "$WORK/repo" checkout -q -b cache-branch
check "15b. branch cache hit" "$p1" "$exp1" "$WORK/repo/sub"
if old_touch "$branch_cache"; then
  check "15c. branch cache expiry" "$p1" "$exp1_cache" "$WORK/repo/sub"
else
  bad "cannot age branch cache"
fi

old_cache="$cache_dir/old-cache-file"
printf 'x' > "$old_cache"
if stamp=$(date -d '8 days ago' +%Y%m%d%H%M.%S 2>/dev/null); then
  touch -t "$stamp" "$old_cache"
elif stamp=$(date -v-8d +%Y%m%d%H%M.%S 2>/dev/null); then
  touch -t "$stamp" "$old_cache"
else
  stamp=""
fi
rm -f "$cache_dir/.last-cleanup"
"$SCRIPT" < "$p1" >/dev/null 2>&1
if [ -n "$stamp" ] && [ ! -e "$old_cache" ] && [ -f "$cache_dir/.last-cleanup" ]; then
  printf 'PASS 15d. cache cleanup
'; pass=$((pass + 1))
else
  printf 'FAIL 15d. cache cleanup
'; fail=$((fail + 1))
fi

check "16. subagent cache warm" "$p10" "$exp_p10_800" "$WORK"
cat > "$s10dir/subagents/agent-haiku.jsonl" <<'EOF'
{"type":"assistant","message":{"role":"assistant","model":"claude-haiku-4-5","usage":{"input_tokens":900000,"output_tokens":0,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}
EOF
check "16b. subagent cache hit" "$p10" "$exp_p10_800" "$WORK"
sub_cache="$cache_dir/subagents-s10"
if old_touch "$sub_cache"; then
  check "16c. subagent cache expiry" "$p10" "$exp_p10_900" "$WORK"
else
  bad "cannot age subagent cache"
fi
check "17. session separation" "$p11" "$exp_p11" "$WORK"

stat_bin=$(command -v stat)
mkdir -p "$WORK/fakebin"
cat > "$WORK/fakebin/stat" <<EOF
#!/bin/sh
if [ "\$1" = "-f" ] && [ "\$2" = "%m" ] && [ -n "\$3" ]; then
  "$stat_bin" -c %Y "\$3" 2>/dev/null || "$stat_bin" -f %m "\$3"
  exit \$?
fi
exit 1
EOF
chmod +x "$WORK/fakebin/stat"
old_path=$PATH
PATH="$WORK/fakebin:$PATH"
check "18. stat -f fallback" "$p10" "$exp_p10_900" "$WORK"
PATH=$old_path

export TOOLBELT_SEGMENTS=context,cost
exp_segments="${CYAN}[Opus]${RESET}
${GREEN}${CTX_ICON} ctx${RESET} ${GREEN}██░░░░░░░░${RESET} 20% ac | 40K/200K 20% full | ${YELLOW} \$1.23${RESET}"
check "19. configurable segments" "$p1" "$exp_segments" "$WORK/repo/sub"
unset TOOLBELT_SEGMENTS

p12="$WORK/p12.json"
mk_payload "$p12" "Opus" "$WORK/plain/dir3" 20 200000 40000 0.01 5000 "$WORK/projects/-test/s12.jsonl" "s12" "low"
now=$(date +%s)
five_reset=$((now + 4350))
seven_reset=$((now + 185400))
jq --argjson f "$five_reset" --argjson s "$seven_reset" \
  '. + {rate_limits:{five_hour:{used_percentage:42,resets_at:$f},seven_day:{used_percentage:18,resets_at:$s}}}' \
  "$p12" > "$p12.tmp"
mv "$p12.tmp" "$p12"
exp_p12="${CYAN}[Opus]${RESET} ${MAGENTA}󰧑 low${RESET}  dir3
${GREEN}${CTX_ICON} ctx${RESET} ${GREEN}██░░░░░░░░${RESET} 20% ac | 40K/200K 20% full | ${YELLOW} \$0.01${RESET} |  0m05s
${DIM}󰔟${RESET} ${GREEN} 5h ${RESET}${GREEN}████${RESET}${DIM}░░░░░░${RESET} ${GREEN}42%${RESET} ${DIM}↻ 1h12m${RESET} · ${GREEN} 7d ${RESET}${GREEN}█${RESET}${DIM}░░░░░░░░░${RESET} ${GREEN}18%${RESET} ${DIM}↻ 2d3h${RESET}"
check "20. rate limits" "$p12" "$exp_p12" "$WORK"

p13="$WORK/p13.json"
jq '.pr={number:123} | .workspace.git_worktree="feature-x"' "$p1" > "$p13"
exp_p13="${CYAN}[Opus]${RESET} ${MAGENTA}󰧑 high${RESET}  sub |  cache-branch |  #123 |  feature-x
${GREEN}${CTX_ICON} ctx${RESET} ${GREEN}██░░░░░░░░${RESET} 20% ac | 40K/200K 20% full | ${YELLOW} \$1.23${RESET} |  1m10s"
if old_touch "$branch_cache"; then
  check "21. PR and worktree" "$p13" "$exp_p13" "$WORK/repo/sub"
else
  bad "cannot age branch cache"
fi

export COLUMNS=56
exp_narrow="${CYAN}[Opus]${RESET} ${MAGENTA}󰧑 high${RESET}  sub |  cache-branch
${GREEN}${CTX_ICON} ctx${RESET} ${GREEN}██░░░░░░░░${RESET} 20% ac | 40K/200K 20% full | ${YELLOW} \$1.23${RESET}"
check "22. COLUMNS drops duration" "$p1" "$exp_narrow" "$WORK/repo/sub"
export COLUMNS=30
exp_very_narrow="${CYAN}[Opus]${RESET} ${MAGENTA}󰧑 high${RESET}  sub
${GREEN}${CTX_ICON} ctx${RESET} ${GREEN}██░░░░░░░░${RESET} 20% 40K"
check "23. COLUMNS drops branch and cost" "$p1" "$exp_very_narrow" "$WORK/repo/sub"
export COLUMNS=120

p14="$WORK/p14.json"
jq 'del(.context_window.total_input_tokens,.context_window.total_output_tokens)
    | .context_window.used_percentage=50
    | .context_window.current_usage={input_tokens:1000,output_tokens:2000,cache_creation_input_tokens:0,cache_read_input_tokens:0}' "$p3" > "$p14"
exp_p14="${CYAN}[Opus]${RESET} ${MAGENTA}󰧑 max${RESET}  dir3
${GREEN}${CTX_ICON} ctx${RESET} ${GREEN}█████░░░░░${RESET} 50% ac | 3K/500K 0% full | ${YELLOW} \$0.50${RESET} |  1m01s"
check "24. used tokens from current_usage" "$p14" "$exp_p14" "$WORK"

p15="$WORK/p15.json"
jq 'del(.context_window.total_input_tokens,.context_window.total_output_tokens,.context_window.current_usage)
    | .context_window.used_percentage=50' "$p3" > "$p15"
exp_p15="${CYAN}[Opus]${RESET} ${MAGENTA}󰧑 max${RESET}  dir3
${GREEN}${CTX_ICON} ctx${RESET} ${GREEN}█████░░░░░${RESET} 50% ac | 250K/500K 50% full | ${YELLOW} \$0.50${RESET} |  1m01s"
check "25. used tokens estimated from percentage" "$p15" "$exp_p15" "$WORK"

export COLUMNS=30
exp_p12_narrow="${CYAN}[Opus]${RESET} ${MAGENTA}󰧑 low${RESET}  dir3
${GREEN}${CTX_ICON} ctx${RESET} ${GREEN}██░░░░░░░░${RESET} 20% 40K
${DIM}󰔟${RESET} ${GREEN} 5h 42%${RESET} · ${GREEN} 7d 18%${RESET}"
check "26. narrow rate drops resets" "$p12" "$exp_p12_narrow" "$WORK"
exp_p4_narrow="${CYAN}[Opus]${RESET} ${MAGENTA}󰧑 low${RESET}  sub
${GREEN}${CTX_ICON} ctx${RESET} ${GREEN}██░░░░░░░░${RESET} 20% 40K"
check "27. narrow hides sub-agents" "$p4" "$exp_p4_narrow" "$WORK/repo/sub"
export COLUMNS=120

p16="$WORK/p16.json"
mk_payload "$p16" "Opus" "$WORK/plain/dir3" 50 1000000 201100 11.57 36893000 "$WORK/projects/-test/s16.jsonl" "s16" "medium"
jq '.rate_limits={five_hour:{used_percentage:8},seven_day:{used_percentage:9}}' "$p16" > "$p16.tmp"
mv "$p16.tmp" "$p16"
exp_p16="${CYAN}[Opus]${RESET} ${MAGENTA}󰧑 medium${RESET}  dir3
${GREEN}${CTX_ICON} ctx${RESET} ${GREEN}█████░░░░░${RESET} 50% ac | 201.1K/1M 20% full | ${YELLOW}\$11.57${RESET} |  10h14m
${DIM}󰔟${RESET} ${GREEN} 5h ${RESET}${GREEN}${RESET}${DIM}░░░░░░░░░░${RESET} ${GREEN} 8%${RESET} · ${GREEN} 7d ${RESET}${GREEN}${RESET}${DIM}░░░░░░░░░░${RESET} ${GREEN} 9%${RESET}"
check "28. ctx icon aligns rate bars; pct/duration pads" "$p16" "$exp_p16" "$WORK"

export TOOLBELT_ICONS=ascii
exp_p16_ascii="${CYAN}[Opus]${RESET} ${MAGENTA}effort: medium${RESET} dir: dir3
    ${GREEN}ctx${RESET} ${GREEN}█████░░░░░${RESET} 50% ac | 201.1K/1M 20% full | ${YELLOW}\$11.57${RESET} | t: 10h14m
${DIM}rl:${RESET} ${GREEN} 5h ${RESET}${GREEN}${RESET}${DIM}░░░░░░░░░░${RESET} ${GREEN} 8%${RESET} · ${GREEN} 7d ${RESET}${GREEN}${RESET}${DIM}░░░░░░░░░░${RESET} ${GREEN} 9%${RESET}"
check "29. ascii ctx pad aligns rate bars" "$p16" "$exp_p16_ascii" "$WORK"
unset TOOLBELT_ICONS

p17="$WORK/p17.json"
mk_payload "$p17" "Opus" "$WORK/plain/dir3" 50 1000000 201100 11.57 36893000 "$WORK/projects/-test/s17.jsonl" "s17" "medium"
printf '%s' '{"monthly":{"usedPercent":42},"extraUsage":{"spent":840,"spendLimit":2000,"currency":"USD"}}' > "$cache_dir/claude-usage.json"
export TOOLBELT_USAGE_API=1
exp_p17="${CYAN}[Opus]${RESET} ${MAGENTA}󰧑 medium${RESET}  dir3
${GREEN}${CTX_ICON} ctx${RESET} ${GREEN}█████░░░░░${RESET} 50% ac | 201.1K/1M 20% full | ${YELLOW}\$11.57${RESET} |  10h14m
${DIM}󰔟${RESET} ${GREEN}30d ${RESET}${GREEN}████${RESET}${DIM}░░░░░░${RESET} ${GREEN}42%${RESET} ${DIM}·${RESET} ${YELLOW}\$840/\$2k${RESET}"
check "30. enterprise 30d aligns ctx bar" "$p17" "$exp_p17" "$WORK"
export TOOLBELT_USAGE_API=0
rm -f "$cache_dir/claude-usage.json"
actual_c=$(LC_ALL=C "$SCRIPT" < "$p16")
if [ "$actual_c" = "$exp_p16" ]; then
  printf 'PASS 31. LC_ALL=C ctx glyph literal\n'; pass=$((pass + 1))
else
  printf 'FAIL 31. LC_ALL=C ctx glyph literal\n'
  printf -- '--- expected ---\n'; render "$exp_p16"
  printf -- '--- actual ---\n'; render "$actual_c"
  fail=$((fail + 1))
fi

export COLUMNS=35
exp_p16_narrow="${CYAN}[Opus]${RESET} ${MAGENTA}󰧑 medium${RESET}  dir3
${GREEN}${CTX_ICON} ctx${RESET} ${GREEN}█████░░░░░${RESET} 50% 201.1K
${DIM}󰔟${RESET} ${GREEN} 5h  8%${RESET} · ${GREEN} 7d  9%${RESET}"
check "32. COLUMNS=35 drops ctx detail before truncating" "$p16" "$exp_p16_narrow" "$WORK"
export COLUMNS=120

if [ -n "$saved_icons" ]; then export TOOLBELT_ICONS="$saved_icons"; else unset TOOLBELT_ICONS; fi
if [ -n "$saved_no_color" ]; then export NO_COLOR="$saved_no_color"; else unset NO_COLOR; fi
if [ -n "$saved_warn_1m" ]; then export TOOLBELT_WARN_1M="$saved_warn_1m"; else unset TOOLBELT_WARN_1M; fi
if [ -n "$saved_segments" ]; then export TOOLBELT_SEGMENTS="$saved_segments"; else unset TOOLBELT_SEGMENTS; fi
if [ -n "$saved_git_dirty" ]; then export TOOLBELT_GIT_DIRTY="$saved_git_dirty"; else unset TOOLBELT_GIT_DIRTY; fi
if [ -n "$saved_usage_api" ]; then export TOOLBELT_USAGE_API="$saved_usage_api"; else unset TOOLBELT_USAGE_API; fi
if [ -n "$saved_config" ]; then export TOOLBELT_CONFIG="$saved_config"; else unset TOOLBELT_CONFIG; fi
if [ -n "$saved_columns" ]; then export COLUMNS="$saved_columns"; else unset COLUMNS; fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
exit 0
