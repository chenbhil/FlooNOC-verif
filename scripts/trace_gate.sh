#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# Exact-diff gate for behavior-neutral refactors of the router bench.
#   trace_gate.sh record   - run floonoc_trace_test, save logs/baseline/router_trace.txt
#   trace_gate.sh check    - run it again and diff against the baseline
# Lines are sorted so that same-timestep events reported by different monitor
# processes cannot reorder the file; every line carries its own timestamp, so
# sorting loses no information. The baseline lives in the gitignored logs/
# directory: it is local to this checkout and is lost with `rm -rf logs`.
# -----------------------------------------------------------------------------
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
mode="${1:?usage: trace_gate.sh record|check}"
LOG=logs/run_floonoc_trace_test.log
BASE=logs/baseline/router_trace.txt
BASE_SB=logs/baseline/router_trace_sb.txt
die() { echo "[trace_gate] $*" >&2; exit 1; }
# extract <trace_out> <sb_out>: fails loudly instead of leaving an empty file.
extract() {
  grep '\[TRACE\] t=' "$LOG" | sed 's/.*\[TRACE\] //' | LC_ALL=C sort > "$1" \
    || die "no [TRACE] lines in $LOG (is trace_en reaching the scoreboard?)"
  grep '\[SB\] accepted' "$LOG" | sed 's/.*\[SB\] //' > "$2" \
    || die "no [SB] accepted summary in $LOG"
}
case "$mode" in
  record|check) ;;
  *) echo "usage: trace_gate.sh record|check" >&2; exit 2 ;;
esac
if [ "$mode" = check ] && { [ ! -s "$BASE" ] || [ ! -s "$BASE_SB" ]; }; then
  die "no baseline in logs/baseline/ — run 'trace_gate.sh record' first"
fi
./scripts/run_verilator.sh run-test floonoc_trace_test
mkdir -p logs/baseline
case "$mode" in
  record)
    # Write to temp files first so a failed extract never destroys the old baseline.
    extract logs/trace_new.txt logs/trace_new_sb.txt
    mv logs/trace_new.txt "$BASE"
    mv logs/trace_new_sb.txt "$BASE_SB"
    echo "[trace_gate] recorded $(wc -l < "$BASE" | tr -d ' ') trace lines"
    ;;
  check)
    extract logs/trace_now.txt logs/trace_now_sb.txt
    if diff "$BASE" logs/trace_now.txt && diff "$BASE_SB" logs/trace_now_sb.txt; then
      echo "[trace_gate] IDENTICAL ($(wc -l < logs/trace_now.txt | tr -d ' ') lines)"
    else
      echo "[trace_gate] DIFFERENT — the change is not behavior-neutral" >&2
      exit 1
    fi
    ;;
esac
