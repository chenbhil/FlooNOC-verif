#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# Exact-diff gate for behavior-neutral refactors.
#   trace_gate.sh record [router|mesh]   - run the bench's trace test, save the baseline
#   trace_gate.sh check  [router|mesh]   - run it again and diff against the baseline
# Default bench: router.
#   router: floonoc_trace_test      -> logs/baseline/router_trace{,_sb}.txt
#   mesh:   floonoc_mesh_trace_test -> logs/baseline/mesh_trace{,_sb}.txt
#           (always the default 2x2 build: MESH_* variables are cleared)
# Lines are sorted so that same-timestep events reported by different monitor
# processes cannot reorder the file; every line carries its own timestamp, so
# sorting loses no information. The baselines live in the gitignored logs/
# directory: they are local to this checkout and are lost with `rm -rf logs`.
# -----------------------------------------------------------------------------
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
usage() { echo "usage: trace_gate.sh record|check [router|mesh]" >&2; exit 2; }
mode="${1:-}"
bench="${2:-router}"
case "$mode" in record|check) ;; *) usage ;; esac
case "$bench" in
  router)
    LOG=logs/run_floonoc_trace_test.log
    SB_RE='\[SB\] accepted'
    run_trace() { ./scripts/run_verilator.sh run-test floonoc_trace_test; }
    ;;
  mesh)
    LOG=logs/run_floonoc_mesh_trace_test.log
    SB_RE='\[SB\] (accepted|hops)'
    run_trace() {
      env -u MESH_X -u MESH_Y -u MESH_IN_FIFO_DEPTH -u MESH_OUT_FIFO_DEPTH \
        MESH_TEST=floonoc_mesh_trace_test ./scripts/run_verilator.sh run-mesh
    }
    ;;
  *) usage ;;
esac
BASE="logs/baseline/${bench}_trace.txt"
BASE_SB="logs/baseline/${bench}_trace_sb.txt"
die() { echo "[trace_gate] $*" >&2; exit 1; }
# extract <trace_out> <sb_out>: fails loudly instead of leaving an empty file.
extract() {
  grep '\[TRACE\] t=' "$LOG" | sed 's/.*\[TRACE\] //' | LC_ALL=C sort > "$1" \
    || die "no [TRACE] lines in $LOG (is trace_en reaching the scoreboard?)"
  grep -E "$SB_RE" "$LOG" | sed 's/.*\[SB\] //' > "$2" \
    || die "no [SB] summary in $LOG"
}
if [ "$mode" = check ] && { [ ! -s "$BASE" ] || [ ! -s "$BASE_SB" ]; }; then
  die "no $bench baseline in logs/baseline/ — run 'trace_gate.sh record $bench' first"
fi
run_trace
mkdir -p logs/baseline
case "$mode" in
  record)
    # Temp files first, so a failed extract never destroys the old baseline.
    extract "logs/trace_new_$bench.txt" "logs/trace_new_${bench}_sb.txt"
    mv "logs/trace_new_$bench.txt" "$BASE"
    mv "logs/trace_new_${bench}_sb.txt" "$BASE_SB"
    echo "[trace_gate] $bench: recorded $(wc -l < "$BASE" | tr -d ' ') trace lines"
    ;;
  check)
    extract "logs/trace_now_$bench.txt" "logs/trace_now_${bench}_sb.txt"
    if diff "$BASE" "logs/trace_now_$bench.txt" && diff "$BASE_SB" "logs/trace_now_${bench}_sb.txt"; then
      echo "[trace_gate] $bench: IDENTICAL ($(wc -l < "logs/trace_now_$bench.txt" | tr -d ' ') lines)"
    else
      echo "[trace_gate] $bench: DIFFERENT — the change is not behavior-neutral" >&2
      exit 1
    fi
    ;;
esac
