# Multi-flit packets: implementation plan

Spec: `docs/superpowers/specs/2026-11-15-multi-flit-packets-design.md`. Read it first; it is the contract.
Branch `feat/multi-flit-packets`. Verilator 5.052. `export UVM_HOME=/Users/chenbh/verification/uvm/1800.2-2017-1.0`.

## Rules for every task

- The regression proof in spec Section 6 is part of every task's acceptance. Never run `scripts/trace_gate.sh record`.
- No `timeout` binary on macOS. Do not use it.
- Vendor RTL under `rtl_or_vendor/` is never edited.
- Commit per task with a conventional message (`feat(vip): ...`, `test(router): ...`). No session links or
  attribution trailers in commit messages or committed files.
- Follow the existing style: hand-written `do_copy` (no field macros), header comment per file explaining why the
  file looks the way it does, config through `uvm_config_db` / env cfg objects.
- Report at the end: what changed, the exact commands run with their key output lines, any deviation from the spec
  and why, and every design decision you had to make that the spec did not settle.

## Wave 1 (serial): T1, VIP and unit ladder

Files: `tb/vip/floonoc_flit_item.sv`, `floonoc_port_driver.sv`, `floonoc_port_monitor.sv`, new
`floonoc_packet_seq.sv`, `floonoc_packet_obs.sv`, `floonoc_packet_tracker.sv`, `floonoc_vip_pkg.sv`,
`tb/tests/floonoc_unit_tests.sv`, `scripts/run_ladder.sh` (unit list), subclasses' `do_copy` if needed.

1. Item: spec 4.1. Extend unit rungs 1 and 2 for `last` and the new fields.
2. Driver: spec 4.2 (`pre_gap`, `drop_last_idx`).
3. Packet sequence, packet observation, tracker: spec 4.4, 4.5.
4. Unit rungs from spec Section 5 (unit rows), appended to the ladder. The two negatives use the existing
   `floonoc_unit_stim_catcher` pattern (provoke, catch, assert counts).
5. Gate: `make lint`, `make lint-mesh`, `make ladder-unit`, then the full Section 6 list, because the item and
   driver are shared by all three benches.

## Wave 2 (parallel, separate worktrees off the T1 commit)

Worktree setup (gitignored inputs are not in a fresh worktree): symlink `rtl_or_vendor/floonoc`,
`rtl_or_vendor/uvm` and `logs/baseline` from `/Users/chenbh/verification/FlooNOC-verif`, then `make sources`.
The VIP is frozen in this wave. If a VIP change is unavoidable, make it minimal and additive and call it out in
the report so the two tracks can be merged.

### T2, router track

Files: `tb/env/floonoc_scoreboard.sv`, `floonoc_router_env*.sv`, `tb/sequences/floonoc_smoke_seq.sv`,
`tb/tests/floonoc_smoke_test.sv`, `floonoc_router_ladder_tests.sv`, `floonoc_negative_tests.sv`,
`tb/coverage/floonoc_cov.sv` or a new packet coverage file, `tb/assertions/floonoc_router_sva.sv`,
`tb/pkg/floonoc_router_tb_pkg.sv`, `Makefile` (router targets only), `scripts/run_ladder.sh` (router list).

1. Scoreboard open-packet state and `ignore_lock_idx`: spec 4.7.
2. Output-side packet trackers per port, packet coverage, the SVA cover: spec 4.5, 4.10.
3. `+max_pkt_len`, `+pkt_gap_pct` in smoke: spec 4.9.
4. Router rungs and negatives: spec Section 5 (router rows).
5. Gate: router half of Section 6, the new rungs, `make run-negative` (now 6), mixed smoke seeds 1..3.

### T3, mesh track

Files: `tb/env/floonoc_mesh_scoreboard.sv`, `floonoc_mesh_env*.sv`, `tb/agents/floonoc_mesh_link_monitor.sv`,
`floonoc_mesh_hotspot_monitor.sv`, `tb/sequences/floonoc_mesh_smoke_seq.sv`, `floonoc_mesh_hotspot_seq.sv`,
`tb/tests/floonoc_mesh_*`, `tb/coverage/floonoc_mesh_*`, `tb/assertions/floonoc_mesh_router_sva.sv`,
`tb/pkg/floonoc_mesh_tb_pkg.sv`, `Makefile` (mesh targets only), `scripts/run_ladder.sh` (mesh list).

1. Scoreboard effective destination, per-hop path with the head's destination, `ignore_lock_idx`: spec 4.8.
2. Trackers per link and per Eject output; packet coverage; SVA cover.
3. Plusargs in smoke and hotspot; per-packet `[LAT]`.
4. Mesh rungs and negatives: spec Section 5 (mesh rows).
5. Gate: mesh half of Section 6 at 2x2 and 5x5, new rungs at both sizes, `make run-negative-mesh` (now 8),
   mixed smoke and hotspot ring+fill with `+max_pkt_len=4` at both sizes.

## Wave 3

- Opus review of T1 (before wave 2 starts), then of T2 and T3 in parallel. Fixes go back to the implementer.
- Merge T2 and T3 into `feat/multi-flit-packets`; resolve `Makefile` / `scripts/run_ladder.sh` overlaps.
- T4, docs: spec Section 7, with measured numbers from the merged tree.
- Final gate on the merged tree: everything in Section 6 plus every new test, 2x2 and 5x5.
