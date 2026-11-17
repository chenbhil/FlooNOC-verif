#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# Union coverage for one bench: runs a fixed regression set (the ladder rungs
# plus mixed multi-flit smoke runs over several seeds), each into its OWN
# coverage file under logs/cov_all/<bench>/, merges them, and reports the same
# three-way split as `make cov`. The "last run" files that `make cov` and
# `make cov-mesh` read (logs/coverage.dat, logs/coverage_mesh*.dat) are never
# written here, so a single run can still be compared against the union.
#
#   cov_all.sh router            needs `make build`
#   cov_all.sh mesh              needs `make build-mesh` (MESH_X/MESH_Y/FIFO env as for run-mesh)
#   SEEDS="1 2 3 4" cov_all.sh router
#
# Every run is pass/fail checked by run_verilator.sh; the first failure stops
# the script (a failing run's coverage must not enter the union). The set of
# files is rebuilt from scratch each time so stale files from an older build
# cannot be merged in. The previous headline is kept as headline.prev.txt and
# the change is printed. The rung lists mirror scripts/run_ladder.sh (keep in
# step); negative tests are excluded.
# -----------------------------------------------------------------------------
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
bench="${1:?usage: cov_all.sh router|mesh}"
SEEDS="${SEEDS:-1 2 3}"
MIXED="+max_pkt_len=4 +pkt_gap_pct=20"

case "$bench" in
  router)
    name=router; cmd=run-test
    runs=(
      floonoc_rung1_one_flit_test floonoc_rung2_every_output_test floonoc_rung3_every_input_test
      floonoc_rung4_parallel_test floonoc_rung5_contention_test "floonoc_rung6_passive_port_test:+eject_stub"
      floonoc_smoke_test floonoc_rung7_two_flit_test floonoc_rung8_gap_lock_test
      floonoc_rung9_contend_test floonoc_rung10_lying_body_test floonoc_rung11_backpressure_test
    )
    smoke=floonoc_smoke_test ;;
  mesh)
    name="mesh_${MESH_X:-2}x${MESH_Y:-2}${MESH_IN_FIFO_DEPTH:+_i$MESH_IN_FIFO_DEPTH}${MESH_OUT_FIFO_DEPTH:+_o$MESH_OUT_FIFO_DEPTH}"
    cmd=run-mesh-test
    runs=(
      floonoc_mesh_rung1_item_test floonoc_mesh_rung2_one_hop_test floonoc_mesh_rung3_two_hops_test
      floonoc_mesh_rung4_every_link_test floonoc_mesh_rung5_parallel_test "floonoc_mesh_passive_test:+ep0_stub"
      floonoc_mesh_smoke_test "floonoc_mesh_hotspot_test:+hs_mode=ring +hs_fill"
      floonoc_mesh_rung9_pkt2_test floonoc_mesh_rung10_pkt4_gap_test floonoc_mesh_rung11_contend_test
      floonoc_mesh_rung12_lying_body_test floonoc_mesh_rung13_bp_mid_pkt_test
    )
    smoke=floonoc_mesh_smoke_test ;;
  *) echo "usage: cov_all.sh router|mesh" >&2; exit 2 ;;
esac
for s in $SEEDS; do runs+=("$smoke:$MIXED +verilator+seed+$s"); done

dir="logs/cov_all/$name"
mkdir -p "$dir"
[ -f "$dir/headline.txt" ] && mv "$dir/headline.txt" "$dir/headline.prev.txt"
rm -f "$dir"/*.dat

i=0
for r in "${runs[@]}"; do
  i=$((i + 1))
  test="${r%%:*}"; plus=""
  [ "$r" != "$test" ] && plus="${r#*:}"
  file=$(printf '%s/%02d_%s.dat' "$dir" "$i" "$test")
  echo "[cov-all] $name run $i/${#runs[@]}: $test $plus"
  # $plus is intentionally word-split into plusargs
  COV_FILE="$file" ./scripts/run_verilator.sh "$cmd" "$test" $plus > "$dir/run_$i.out" 2>&1 || {
    echo "[cov-all] STOP: $test failed (see $dir/run_$i.out); no union written" >&2
    exit 1
  }
  [ -f "$file" ] || { echo "[cov-all] STOP: $test wrote no coverage file ($file)" >&2; exit 1; }
done

merged="$dir/merged.dat.out"
verilator_coverage --write "$merged" "$dir"/[0-9]*.dat > /dev/null
mv "$merged" "$dir/merged.cov"

{
  echo "=== FUNCTIONAL coverage (covergroups), union of ${#runs[@]} runs ==="
  verilator_coverage --filter-type covergroup --report summary,hier "$dir/merged.cov"
  echo
  echo "=== ASSERTION coverage (SVA cover points) ==="
  verilator_coverage --filter-type user --report summary,hier "$dir/merged.cov"
  echo
  echo "=== CODE coverage (DUT line coverage) ==="
  verilator_coverage --filter-type line --report summary "$dir/merged.cov"
} > "$dir/summary.log"

# One row per kind, taken from that kind's own summary line (functional =
# covergroup bins, assertion = SVA covers, code = DUT line points).
{
  printf 'functional '; verilator_coverage --filter-type covergroup --report summary "$dir/merged.cov" | grep -E '^  covergroup ' | head -1 | sed 's/^ *//'
  printf 'assertion  '; verilator_coverage --filter-type user --report summary "$dir/merged.cov" | grep -E '^  user ' | head -1 | sed 's/^ *//'
  printf 'code       '; verilator_coverage --filter-type line --report summary "$dir/merged.cov" | grep -E '^  line ' | head -1 | sed 's/^ *//'
} > "$dir/headline.txt"

echo "[cov-all] union headline ($name, ${#runs[@]} runs):"; cat "$dir/headline.txt"
if [ -f "$dir/headline.prev.txt" ]; then
  echo "[cov-all] change vs previous union:"
  diff "$dir/headline.prev.txt" "$dir/headline.txt" && echo "  (no change)" || true
fi
echo "[cov-all] full split: $dir/summary.log (merged file: $dir/merged.cov)"
