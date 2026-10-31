#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# Test ladders (Verilator). Runs the rungs of one ladder in order and stops at
# the FIRST failure; that rung names the shape that broke. Each ladder has its
# own top (own compile unit).
#   run_ladder.sh unit     - tb_top_unit, no DUT
#   run_ladder.sh router   - tb_top, single floo_router
# -----------------------------------------------------------------------------
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
ladder="${1:?usage: run_ladder.sh unit|router}"

run_rungs() { # $1 = run command, rest = rungs ("test" or "test:+plusarg")
  local cmd="$1"; shift
  local n=0 rung test plus
  for rung in "$@"; do
    n=$((n + 1))
    test="${rung%%:*}"; plus=""
    [ "$rung" != "$test" ] && plus="${rung#*:}"
    echo "[ladder] $ladder rung $n: $test $plus"
    if ! ./scripts/run_verilator.sh "$cmd" "$test" $plus; then
      echo "[ladder] STOP: $ladder rung $n ($test) failed — first failing rung" >&2
      exit 1
    fi
  done
  echo "[ladder] $ladder: all $n rungs PASS"
}

case "$ladder" in
  unit)
    ./scripts/run_verilator.sh build-unit
    run_rungs run-unit \
      floonoc_unit_item_wire_test \
      floonoc_unit_item_copy_test \
      floonoc_unit_router_item_rand_test \
      floonoc_unit_stim_checker_test \
      floonoc_unit_xy_model_test \
      floonoc_unit_port_vif_test \
      floonoc_unit_loopback_test \
      floonoc_unit_loopback_corrupt_test
    ;;
  router)
    ./scripts/run_verilator.sh build fst
    run_rungs run-test \
      floonoc_rung1_one_flit_test \
      floonoc_rung2_every_output_test \
      floonoc_rung3_every_input_test \
      floonoc_rung4_parallel_test \
      floonoc_rung5_contention_test \
      "floonoc_rung6_passive_port_test:+eject_stub" \
      floonoc_smoke_test
    make run-negative
    ;;
  *) echo "usage: run_ladder.sh unit|router" >&2; exit 2 ;;
esac
