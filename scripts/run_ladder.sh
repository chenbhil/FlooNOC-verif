#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# Test ladders (Verilator). Runs the rungs of one ladder in order and stops at
# the FIRST failure; that rung names the shape that broke. Each ladder has its
# own top (own compile unit).
#   run_ladder.sh unit     - tb_top_unit, no DUT
#   run_ladder.sh router   - tb_top, single floo_router
#   run_ladder.sh mesh     - tb_top_mesh (size from MESH_X/MESH_Y, default 2x2)
# -----------------------------------------------------------------------------
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
ladder="${1:?usage: run_ladder.sh unit|router|mesh}"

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
    if [ "$test" = floonoc_mesh_rung11_contend_test ]; then
      # The lock-under-contention cover must have been hit at least once: a
      # rung that never reached C_BLOCKED_BY_OPEN_PACKET did not exercise the
      # wormhole lock against a requester (see floonoc_mesh_router_sva.sv).
      # Newest log of this rung (the size tag varies with MESH_X/MESH_Y).
      # The cover is an input-FIFO-full proxy and depends on the depth (see
      # floonoc_mesh_router_sva.sv): the check is only defined at depth 2.
      if [ "${MESH_IN_FIFO_DEPTH:-2}" != 2 ]; then
        echo "[ladder] $ladder rung $n: skipping the C_BLOCKED_BY_OPEN_PACKET hit check: FIFO depth != 2 (MESH_IN_FIFO_DEPTH=${MESH_IN_FIFO_DEPTH})"
      else
      log=$(ls -t logs/run_"$test"*.log 2>/dev/null | head -1 || true)
      if [ -z "$log" ] || ! grep -Eq '\[SVA\] C_BLOCKED_BY_OPEN_PACKET .* hits=[1-9]' "$log"; then
        echo "[ladder] STOP: $ladder rung $n ($test): C_BLOCKED_BY_OPEN_PACKET never hit (log: ${log:-none})" >&2
        exit 1
      fi
      echo "[ladder] $ladder rung $n: C_BLOCKED_BY_OPEN_PACKET hit ($(grep -E 'C_BLOCKED_BY_OPEN_PACKET' "$log" | tr -s ' ' | paste -sd ';' -))"
      fi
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
      floonoc_unit_loopback_corrupt_test \
      floonoc_unit_packet_loopback_test \
      floonoc_unit_packet_gap_test \
      floonoc_unit_packet_droplast_test \
      floonoc_unit_packet_interleave_test \
      floonoc_unit_packet_lie_test \
      floonoc_unit_packet_contig_test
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
      floonoc_smoke_test \
      floonoc_rung7_two_flit_test \
      floonoc_rung8_gap_lock_test \
      floonoc_rung9_contend_test \
      floonoc_rung10_lying_body_test \
      floonoc_rung11_backpressure_test
    make run-negative
    ;;
  mesh)
    ./scripts/run_verilator.sh build-mesh
    run_rungs run-mesh-test \
      floonoc_mesh_rung1_item_test \
      floonoc_mesh_rung2_one_hop_test \
      floonoc_mesh_rung3_two_hops_test \
      floonoc_mesh_rung4_every_link_test \
      floonoc_mesh_rung5_parallel_test \
      "floonoc_mesh_passive_test:+ep0_stub" \
      floonoc_mesh_smoke_test \
      "floonoc_mesh_hotspot_test:+hs_mode=ring +hs_fill" \
      floonoc_mesh_rung9_pkt2_test \
      floonoc_mesh_rung10_pkt4_gap_test \
      floonoc_mesh_rung11_contend_test \
      floonoc_mesh_rung12_lying_body_test \
      floonoc_mesh_rung13_bp_mid_pkt_test
    make run-negative-mesh
    ;;
  *) echo "usage: run_ladder.sh unit|router|mesh" >&2; exit 2 ;;
esac
