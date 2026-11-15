# Verification Plan — floo_router smoke milestone

Scope: single `floo_router` (5 ports, XYRouting, 1 VC), smoke-level.
Statuses: `planned | implemented | passing | blocked`.

This plan is organized around DUT requirements. For the orthogonal
*methodology* view — which UVM constructs the bench exercises and where — see
[uvm_coverage.md](uvm_coverage.md).

## Requirement-to-test matrix

| Req ID | Requirement statement | Source / citation | DUT scope | Test / sequence | Scoreboard check | Assertion | Coverage item | Status |
|---|---|---|---|---|---|---|---|---|
| R1 | Basic connectivity/routing: a flit accepted on any input is delivered at exactly the output selected by the XY rule (X first, then Y, then eject) | `hw/floo_route_select.sv:99-155` (gen_xy_routing + port map comment); `hw/floo_pkg.sv:48-56` (direction enum) | floo_router | `floonoc_smoke_test` / `floonoc_smoke_seq` (10 directed covering all 5 outputs + 15 random, then 8 concurrent rounds of 2..5 flits; 52 flits at the default seed) | `write_out`: observed port == `exp_out_port(dst)` (R1 block) | — (checked by scoreboard, not SVA) | `cp_out`, `x_src_out` | **passing** |
| R2 | Payload preservation: payload and header arrive unmodified | `FLOO_TYPEDEF_GENERIC_FLIT_T` (payload opaque); `floo_route_select.sv:190-191` (`channel_o = channel_i` for XY) | floo_router | same | `write_out`: payload + dst compare vs expectation (R2 block) | — | `cp_src` (all sources exercised) | **passing** |
| R3 | Handshake/backpressure: valid held until ready; transfer only on valid&&ready; no output transfer without valid | `floo_router.sv:494-512` (StableValidIn/Out asserts); docs/assumptions.md A1 | floo_router ports | same (driver holds valid; ~20% random output stall); ladder rungs 4-5 (several inputs handshake in the same cycle) | accepted/delivered counts derived only from valid&&ready samples | `A_IN_VALID_STABLE`, `A_OUT_VALID_STABLE` + covers `C_IN/OUT_HANDSHAKE`, `C_OUT_BACKPRESSURE` | `cp_backpressure` | **passing** |
| R4 | Reset behavior: outputs quiescent while reset asserted | docs/assumptions.md A3 (inference from fifo_v3/`FF` reset) | floo_router | reset phase of every run | — | `A_OUT_QUIET_IN_RESET` | — | **passing** |
| R5 | No loss / no duplication: every accepted flit delivered exactly once; no unexpected output flits | wormhole router structure (FIFOs + crossbar, no drop/replay path); end-to-end check | floo_router | same + drain phase + 200ns idle tail | `check_phase`: pending==0, accepted==delivered; `write_out`: error on empty expectation queue | — | — | **passing** |
| R6 | Ordering: per (input,output) pair, delivery order == acceptance order | docs/assumptions.md A4 (per-pair FIFO structure; deliberately NOT cross-input) | floo_router | same (random phase produces repeated pairs) | per-pair FIFO expectation queues; `pop_front` compare | — | — | **passing** |
| R7 | Illegal/unsupported destination behavior | not externally specified upstream | — | — | — | — | — | **blocked** (out of scope by requirement; docs/assumptions.md A6) |
| R8 | Stimulus: every accepted flit on an active port equals the sequence's intent (src_id, dst_id, payload), in order | shared VIP design (spec Section 3); closes the encode hole shown by N4 | floo_router ports (TB side) | same + unit rungs 7-8 (loopback) | `floonoc_stim_checker` per active port: per-port in-order queue compare of `sent_ap` vs `in_ap` (warns "compared nothing" on an idle active port) | — | — | **passing** |

## Negative self-tests (checker effectiveness)

Each injects one controlled fault into the *checking path only* (never
the DUT or upstream RTL) and must end in `*** TEST FAILED ***` with a
specific diagnostic. `make run-negative` inverts the pass criteria: a
run that does NOT fail, or fails without the expected message, fails the
target. This proves the checks in R1/R2/R5/R6 and the watchdogs are not
vacuous.

| Neg ID | Fault injected | Knob | Checker that must fire | Expected diagnostic | Status |
|---|---|---|---|---|---|
| N1 | Expected payload of accepted flit #3 corrupted in the scoreboard model | `corrupt_payload_idx` (config_db, `env.sb`) | R2 integrity compare | `integrity/order mismatch` | **passing** (caught) |
| N2 | Accepted flit #5 modeled at the wrong output port | `corrupt_route_idx` (config_db, `env.sb`) | R1/R5/R6 (unexpected flit, stuck expectation) | `unexpected flit` / `integrity/order mismatch` / `never delivered` | **passing** (caught) |
| N3 | Permanent output backpressure (`ready_pct = 0` on all outputs) | config_db, `env.port_*.drv` | forward-progress watchdogs (sequence + drain budgets) | `forward progress stopped` | **passing** (caught) |
| N4 | Eject port's first flit (directed row 0, Eject→(2,1)=East) encoded with `dst_x`/`dst_y` swapped → (1,2)=North, while the driver's `sent_ap` publishes the intent | `corrupt_encode_idx` (config_db, `env.port_eject.drv`) | stimulus checker in the Eject port agent (intent vs wire); the monitor-fed scoreboard reports `mismatched=0` | `stimulus mismatch at port 4` (and `matched=N mismatched=0 pending=0`) | **passing** (caught) |
| N5 | Last flit of a packet dropped on the wire (`last = 0` on the Nth driven flit, `floonoc_neg_droplast_test`) | `drop_last_idx` (VIP driver, `ep`) | stimulus checker (intent vs wire) and the output-side packet tracker's closure check | `stimulus mismatch at port 4`, `packet closure`, `never delivered` | **passing** (caught) |
| N6 | Scoreboard ignores the route lock for body flits: the Nth accepted body flit is modeled at its own `dst_id` (`floonoc_neg_locklie_test`) | `ignore_lock_idx` (config_db, `env.sb`) | Scoreboard expectation queue at the output (`unexpected flit`), plus the end-of-test pending check (`never delivered`); the head-of-packet routing check only looks at heads, so it does not fire here | `unexpected flit` / `never delivered` | **passing** (caught) |

**N4 proves a hole that existed, and where it is closed now.** Until 2026-09,
the single-router scoreboard took its expectations from the input monitor's
`from_flit()` decode of the wire, so an encode bug was self-certifying: the
wrong header decoded into the same wrong expectation and the DUT routed it
"correctly". Measured by mutation on Verilator 5.052: with the scoreboard fed
from the input monitor, N4 **passed** (`accepted=25 delivered=25 matched=25
mismatched=0`, 0 `UVM_ERROR`). Since the shared-VIP migration the scoreboard is
monitor-fed again (so it also works on a passive port), and the check lives in
`floonoc_stim_checker` inside each active port agent: it compares the driver's
`sent_ap` intent against the monitor's observed flit, in order. Under N4 the
scoreboard drains and matches (`mismatched=0 pending=0`); only the Eject
stimulus checker reports. `make run-negative` therefore requires both the
`stimulus mismatch at port 4` line and `matched=[0-9]+ mismatched=0 pending=0`,
so N4 keeps meaning "the stimulus checker catches it, the scoreboard does not".
The input monitor also checks every observed flit's header control bits against
what `as_flit()` drives (`MON_HDR`) and `hdr.src_id` against the port's
`exp_src_id`.

Negative runs write coverage to a scratch file (`logs/coverage_neg.dat`)
so they never pollute the primary `logs/coverage.dat` evidence.

## Test ladders

Each ladder runs its rungs in order and stops at the first failure; that rung
names the shape that broke (`scripts/run_ladder.sh`). Every router rung sets its
exact `exp_matched`, so a run that silently sends fewer flits fails.

`make ladder-unit` (`tb_top_unit`, no DUT; `[ladder] unit: all 14 rungs PASS`):

| Rung | Test | What it proves |
|---|---|---|
| 1 | `floonoc_unit_item_wire_test` | `as_flit` / `from_flit` round trip, `same_flit`, wire-field encode |
| 2 | `floonoc_unit_item_copy_test` | `copy`/`clone`, `compare()` pitfall (type check), `prepare()` |
| 3 | `floonoc_unit_router_item_rand_test` | router item randomisation and per-direction legality |
| 4 | `floonoc_unit_stim_checker_test` | stimulus checker: in order, observed-first, mismatch, leftover |
| 5 | `floonoc_unit_xy_model_test` | `xy_out_port` against the XY rule |
| 6 | `floonoc_unit_port_vif_test` | per-port vifs set from a generate loop at time 0 are found in build_phase and stay independent |
| 7 | `floonoc_unit_loopback_test` | DUT-less loopback responder: 24 items, backpressure, in/out handshake counts |
| 8 | `floonoc_unit_loopback_corrupt_test` | `corrupt_encode_idx` is caught by the stimulus checker |
| 9 | `floonoc_unit_packet_loopback_test` | 3-flit packet through the sequence and the tracker: one packet, length 3, `last` on the wire |
| 10 | `floonoc_unit_packet_gap_test` | valid low between flits of one packet; the tracker reports `gapped` (wire-measured) and the packet stays whole |
| 11 | `floonoc_unit_packet_droplast_test` (negative) | `drop_last_idx` is caught: `stimulus mismatch` and a `PKT` closure error |
| 12 | `floonoc_unit_packet_interleave_test` (negative) | two packets on one sequencer without the lock interleave; the tracker sees wrong lengths |
| 13 | `floonoc_unit_packet_lie_test` | body flits whose `dst_id` differs from the head's pass through unchanged: the wire carries what was driven |
| 14 | `floonoc_unit_packet_contig_test` (negative, zero time) | the tracker flags a `src_id` change inside a packet |

`make ladder-router` (`tb_top`, single `floo_router`; then `run-negative`;
`[ladder] router: all 12 rungs PASS`, then 6/6 negatives caught):

| Rung | Test | What it proves |
|---|---|---|
| 1 | `floonoc_rung1_one_flit_test` | one flit, Eject → East |
| 2 | `floonoc_rung2_every_output_test` | every output port is reachable |
| 3 | `floonoc_rung3_every_input_test` | every input port routes |
| 4 | `floonoc_rung4_parallel_test` | two inputs handshake in the same cycle (asserted) |
| 5 | `floonoc_rung5_contention_test` | three same-cycle input handshakes, three distinct Eject delivery cycles (asserted) |
| 6 | `floonoc_rung6_passive_port_test` (`+eject_stub`) | Eject agent passive, driven by a wire-level stub in `tb_top` |
| 7 | `floonoc_smoke_test` | full smoke incl. the concurrent phase |
| 8 | `floonoc_rung7_two_flit_test` | 2-flit packet on one input: the lock opens on the head and closes on `last` |
| 9 | `floonoc_rung8_gap_lock_test` | 6-flit packet with an 8-cycle gap, longer than both FIFOs, plus a West single flit to the same output: the lock holds across idle cycles and the competitor waits |
| 10 | `floonoc_rung9_contend_test` | West and Eject send 4-flit packets to East in the same cycle: no interleave on East; the C_LOCK_STALL cover is checked |
| 11 | `floonoc_rung10_lying_body_test` | head routes Eject to East, body flits name West, North and others: every flit leaves at the head's output (route lock) |
| 12 | `floonoc_rung11_backpressure_test` | rung 8's packet with the sink ready 30% of cycles. The test asserts more than 0 mid-packet stall cycles on East (16 were measured at the default seed), and the packet stays whole through them |

## Coverage implemented

`floonoc_cov.flit_cg` (samples every *delivered* flit from the monitor's
output analysis port): `cp_src` (5 named bins), `cp_out` (5 named bins),
`cp_backpressure` (stalled/free), cross `x_src_out`. `make cov` reports
coverage split by kind so the numbers cannot be conflated: functional
(covergroup) `flit_cg` 73.0% over 52 flits at the default seed (`make run && make cov`; local baseline log
`logs/baseline/router_smoke_concurrent.log`, gitignored; was 62.2% = 23/37 over 25 flits
before the concurrent phase); assertion (SVA cover) 3/3; DUT line 48.9% =
44/90 (was 47.8% = 43/90). DUT code
(line) is scoped by `config/coverage_scope.vlt`. Closure is a non-goal at this milestone; the artifact
proves end-to-end covergroup operation.

## Mesh bench (tb_top_mesh)

Independent second bench over a `MeshX` x `MeshY` array of `floo_router`
instances (`tb/top/floonoc_mesh_dut.sv`), driven by `floonoc_mesh_tb_pkg` on the
shared VIP.
It shares the VIP and `floo_tb_common_pkg` with the single-router bench but is
never compiled with it: it is a separate Verilator binary (`make build-mesh` / `make run-mesh`; see
[known_issues.md](known_issues.md) KI-6 for why the separation is a rule and
not a convenience). Endpoints are router indices; only per-router Eject ports
face the TB, so North/East/South/West are inter-router links inside the mesh
DUT and are not observable from the interface.

**Mesh size is a build parameter.** `make build-mesh MESH_X=5 MESH_Y=5`
(also `MESH_IN_FIFO_DEPTH` / `MESH_OUT_FIFO_DEPTH`) overrides
`config/dut_config_mesh.svh` through `+define+`. Non-default values tag the
obj dir, logs and coverage file (`_5x5`), and the default stays the untagged
2x2 bench. Every bound above the config header is derived (`NumRouters`,
`MeshDiameter`, `NumLinks`, coordinate widths via `$clog2`), and the traffic
comes from the topology helpers. Verified shapes: **2x2, 3x3, 4x4 and 5x5**. NM1–NM6 at 2x2 and 5x5 (SP2), and
NM1–NM8 at 2x2 and 5x5 (multi-flit work); 3x3
and 4x4 passed smoke and NM1–NM5 in the earlier sweep (pre-SP2 bench). Smoke
above 2x2 uses `+mesh_num_random=60`; numbers are in
[compatibility.md](compatibility.md).

**Stimulus structure.** There is one sequencer and one driver per router
(`env.ep_<r>`: `.sqr`, `.drv`, `.mon`, `.stim_chk`, one shared `floonoc_port_agent` per
router's Eject port) under a virtual sequencer. The smoke virtual
sequence sends each flit on its source router's sequencer and blocks, so it
stays serial. The hotspot virtual sequence forks one leaf sequence per source
in the same timestep.

### Requirement-to-test matrix (mesh)

| ID | Requirement | Stimulus | Checker | SVA | Coverage | Status |
|---|---|---|---|---|---|---|
| RM1 | Routing: every accepted flit is ejected at exactly the router named by its destination header | `floonoc_mesh_smoke_seq` — every physical link both directions, both mesh diagonals, plus 15 random | `write_mesh_out` R1 block, checked before the expectation lookup so a misroute is diagnosed directly rather than as a spurious flit | — | `cp_dst_router`, `x_src_dst` | **passing** |
| RM2 | Payload arrives unmodified across every hop | same | `write_mesh_out` R2 block (payload compare against the expectation filed from the endpoint monitor's input observation) | — | `cp_src_router` | **passing** |
| RM3 | Handshake/backpressure at every Eject port | smoke (driver holds valid; ~20% random Eject stall) + hotspot `+hs_fill` (Eject-input backpressure) | accepted/delivered counted only on valid&&ready | `A_IN_VALID_STABLE`, `A_OUT_VALID_STABLE`, covers `C_IN/OUT_HANDSHAKE`, `C_IN/OUT_BACKPRESSURE`, per router | `cp_backpressure` | **passing**. `A_IN_VALID_STABLE` is vacuous in smoke and **live** in the hotspot fill runs; see below |
| RM4 | Reset: every router's Eject output quiescent while reset asserted | reset phase of every run | — | `A_OUT_QUIET_IN_RESET` per router | — | **passing** |
| RM5 | No loss / no duplication end to end across the mesh | same + drain phase + 200ns idle tail | `check_phase`: pending==0, accepted==delivered; `write_mesh_out`: error on empty expectation queue; an ID outside the mesh (`id_in_mesh`) is reported on either side before any indexing | — | — | **passing** |
| RM6 | Ordering per (src router, dst router) pair | directed 3-flit same-pair burst (phase C), plus whatever repeats the random phase draws | per-pair FIFO expectation queues, `pop_front` compare | — | — | **passing**, proven live by mutation |
| RM7 | Hop-count distribution reaches the mesh diameter | directed diagonals guarantee a `MeshDiameter` case | — | — | `cp_hops` | **passing** |
| RM8 | Path correctness at intermediate routers | same (every link is crossed in both directions by phase A) | `floonoc_mesh_link_monitor` observes every North/East/South/West output handshake through a read-only `floonoc_mesh_link_if`; `write_mesh_hop` requires each hop to leave in the direction `xy_out_port(router x, router y, hdr.dst_id)` predicts (`path violation` otherwise). `check_phase` completeness invariant: hops observed == Σ `hops_between(src_id, dst_id)` over accepted flits. A `valid` toward a boundary port (no neighbor, ready tied 0) is an immediate `LINKMON` error. TB-owned, so it still runs under `-D ASSERTS_OFF` | DUT's own `XYDirectionNotAllowed` / `NoLoopback` remain as a second, non-independent layer | `link_cg` (one bin per existing link) | **passing** (40 hops checked, 40 predicted, 0 violations) |
| RM10 | Contention at one output and backpressure propagation: several inputs competing for one Eject at once, FIFOs filling, backpressure travelling upstream hop by hop to the sources | `floonoc_mesh_hotspot_test` (`axis`/`ring`, `local`/`fill`) at 2x2..5x5 | all RM1/RM2/RM5/RM6/RM8 checks unchanged, plus the hotspot **simultaneity self-check** (every source's first flit hand-shakes in the same cycle) | `C_IN_BACKPRESSURE` at every source router in `fill` runs | `floonoc_mesh_hotspot_monitor`: per-input stall at T, all-live-inputs-stalled, inputs-requesting-at-eject. Also reports per-router Eject-input backpressure and an arbitration report. Fairness is a **measurement**, not a check (A8-M) | **passing** |
| RM9 | Illegal destination (src == dst) | — | not re-tested at UVM level: `c_legal_route` makes it unconstructible, and the DUT's own `NoLoopback` assertion covers it | — | — | **out of scope** |
| RM11 | What each active endpoint drove equals what its sequence intended (A8 on monitor-fed scoreboards) | every flit on every active port | `floonoc_stim_checker` in each `ep_<r>` | — | — | **passing** (NM6) |

**Stimulus, in full.** `floonoc_mesh_smoke_seq` sends 30 flits at 2x2:
8 one-hop link cases (every physical link, both directions), 4 two-hop
diagonal cases (both diagonals, both directions), a 3-flit same-pair burst,
and 15 constrained-random legal flits. Every case is derived from the
topology helpers (`has_neighbor`, `neighbor_idx`, `router_idx`), not from a
literal table, so the set rescales with `config/dut_config_mesh.svh`.

**RM6 is non-vacuous by construction, and that took a deliberate fix.**
Phases A and B use exclusively distinct `(src,dst)` pairs and the sequence is
serial, so on their own no per-pair FIFO ever holds two entries and the
ordering check has nothing to order. Phase C exists solely to guarantee a
depth-2 queue at every seed and mesh shape. Verified by mutation: swapping
`pop_front` for `pop_back` fails the run, and still fails with the random
phase disabled (4 mismatches on the 15 directed flits alone).

**`A_IN_VALID_STABLE` is vacuous in smoke and live in the hotspot fill
runs.** Its antecedent is input-side backpressure. The smoke test cannot
produce any: the 2x2 mesh holds 80 flit slots
(`NumRouters * NumPorts * (InFifoDepth + OutFifoDepth)`), and smoke stimulus is
serial with one flit outstanding. `C_IN_BACKPRESSURE`, the exact antecedent,
reads 0 there, so smoke assertion coverage is 75% (3/4) by design at SP2. The multi-flit work added
`C_BLOCKED_BY_OPEN_PACKET`, which is 0 in single-flit runs, so the same smoke run now reads 3/5 (60%).
`floonoc_mesh_hotspot_test +hs_fill` sends enough flits per source to fill
every buffer on its path to a stalled target. Every source router then shows
Eject-input backpressure (for example at 5x5 ring fill, 3–7 backpressured
handshakes and 51–108 stalled cycles per source), and assertion coverage for
that run is **100% (4/4)**. See [compatibility.md](compatibility.md).

**What the hotspot test is.** S routers at Manhattan distance d from a target
T each send K flits to T, forked in the same timestep on their own
sequencers, while T's Eject output is held stalled for H cycles and then
released to 100% ready. `axis` uses T±d on both axes, so each source arrives
on a different input port of T. `ring` uses every router at distance d, so
off-axis sources merge onto T's N/S inputs. The four-way case needs at least
3x3; on 2x2 the test degrades to two sources and says so. K defaults to
InFifoDepth + OutFifoDepth + 1 (`local`) or
d·(In + Out) + In + Out + 1 (`fill`). The handoff's In + 1 was measured
too small, because T's shared Eject output FIFO absorbs two flits; see the plan.

**The simultaneity self-check found a real stimulus bug.** Its negative test
(NM5, one source delayed a cycle) first ran vacuous. The hotspot fork was
issued during reset, so every driver's reset wait lined the sources up and
absorbed the delay; the positive runs' "same cycle" was produced by reset, not
by the sequence. The sequence now waits for reset plus two edges before
aligning, and NM5 is caught at every size.

**What RM1 is and is not.** It compares two independent sources — the
wire-decoded `hdr.dst_id` and the physical Eject port the monitor observed —
so it catches a real DUT misroute. It is not a check of the XY routing
*model*: under XY routing the eject router is the destination by definition,
so the expectation makes no prediction. The routing *model*
(`xy_out_port`) is checked by RM8, one hop at a time.

**How RM8 checks the path.** The internal link signals live in our own
wrapper, `floonoc_mesh_dut` (`dut_valid_out` / `dut_ready_out` /
`dut_data_out`, indexed `[router][direction][vc]`). `tb_top_mesh` copies them
into a read-only `floonoc_mesh_link_if` by hierarchical reference. It never
touches vendor RTL and never changes the wrapper's ports. The check is
stateless: flits carry no ID, and none is needed, because "a flit for `dst`
leaving router (x,y) must go the way `xy_out_port` says" depends only on
the header and the location. If every hop decision matches the model, the
path equals `exp_path()` by induction, and the final Eject decision is RM1.
The completeness invariant (Σ `hops_between(src_id, dst_id)` == hops observed, enforced once
the mesh has drained) catches a hop the monitor missed. The directed phase
alone contributes 8×1 + 4×2 + 3×2 = 22 link hops; the smoke run totals 40.
It replaced reliance on the DUT's own `XYDirectionNotAllowed` / `NoLoopback`
assertions, which are designer-written (not independent) and compiled out
under `-D ASSERTS_OFF`, the xezim configuration. Verified: a scratch build
with `+define+ASSERTS_OFF` has 0 references to `XYDirectionNotAllowed` in the
generated C++ (12 normally), and still reports 40 hops checked and still
catches NM4.

The boundary-valid check cannot be proven live by a negative test. That
would need a DUT-side fault, which the negative-test rule forbids. It is
covered by construction: a boundary output's `ready` is tied 0, so without
the check an off-mesh route would surface only as a watchdog timeout.

**Why the expectation side is fed by the endpoint monitors, not the driver.**
Every endpoint monitor's `in_ap` (what the DUT actually accepted) feeds the
mesh scoreboard, so the expectation side also works when an endpoint is
passive (a real NI drives the port). The protection against a self-certifying
driver encode bug lives in each active agent's `floonoc_stim_checker`: the
driver publishes its intent on `sent_ap`, and the checker compares it, in
order, with the monitor's observed flit. NM6 proves this: router 0's first flit
is encoded with x/y swapped while `sent_ap` publishes the true intent. The
stimulus checker reports `stimulus mismatch at port 0`, and the scoreboard
still reports `mismatched=0`, so NM6 keeps meaning "the stimulus checker
catches it, the scoreboard does not".

### Negative self-tests (mesh checker effectiveness)

| ID | Fault injected | Knob | Checker that must fire | Expected diagnostic | Status |
|---|---|---|---|---|---|
| NM1 | Expected payload of one accepted flit corrupted in the scoreboard model | `corrupt_payload_idx` (config_db, `env.sb`) | RM2 integrity compare | `integrity/order mismatch` | **passing** (caught) |
| NM2 | One accepted flit modeled as ejecting at the wrong router | `corrupt_route_idx` (config_db, `env.sb`) | RM1/RM5/RM6 | `unexpected flit` / `integrity/order mismatch` / `never delivered` | **passing** (caught) |
| NM3 | Permanent Eject backpressure on every router (`ready_pct = 0`) | config_db, `env.ep_*.drv` | forward-progress watchdogs (sequence + drain budgets) | `forward progress stopped` | **passing** (caught) |
| NM4 | The XY model's expected direction for observed link hop #0 perturbed to the next direction (mod 4), in the scoreboard | `corrupt_hop_idx` (config_db, `env.sb`) | RM8 per-hop path check | `path violation` | **passing** (caught: `flit for R2(0,1) at R0(0,0) left North, XY model says East`) |
| NM5 | One hotspot source's start delayed by one clock edge (stimulus path, not the DUT) | `late_src_idx` (field of `floonoc_mesh_neg_simul_test`) | RM10 simultaneity self-check | `simultaneity violated: source R<n>` | **passing** (caught at 2x2..5x5, e.g. `source R1's first flit hand-shook at t=95000, 1 cycle(s) after the earliest source (t=85000)`) |
| NM6 | Router 0's first flit driven with dst x/y swapped while `sent_ap` publishes the intent (needs MeshX and MeshY >= 2; the test fatals otherwise) | `corrupt_encode_idx` (config_db, `env.ep_0.drv`) | per-agent stimulus checker (intent vs wire); the scoreboard stays blind | stimulus mismatch at port 0 + `matched=N mismatched=0` | **passing** (caught) |
| NM7 | Last flit of a packet dropped on one link (`floonoc_mesh_neg_droplast_test`, plus a second packet from another router that stays blocked behind the open lock) | `drop_last_idx` (driver) | stimulus checker; per-link packet closure | `packet closure`, `stimulus mismatch at port 0`, `never delivered` | **passing** (caught at 2x2 and 5x5) |
| NM8 | Scoreboard ignores the route lock for body flits (`floonoc_mesh_neg_locklie_test`) | `ignore_lock_idx` (config_db, `env.sb`) | Scoreboard FIFO compare at the output (integrity/order), plus the end-of-test pending check | `integrity/order mismatch` / `never delivered` | **passing** (caught at 2x2 and 5x5) |

Run with `make run-negative-mesh`, which inverts the pass criteria: a
negative test that reports **no** `UVM_ERROR`, or that misses the expected
diagnostic, fails the target. Both failure modes were themselves verified by
pointing the target at a passing test and at a diagnostic that never appears.

NM2's wrong-router helper is fatal rather than silent when no valid
alternative router exists — on a 2-router mesh "skip to the next router"
lands back on the true destination, which would make the test vacuously pass:
the exact failure it exists to disprove.

### Mesh ladder (`make ladder-mesh`)

`scripts/run_ladder.sh mesh` runs the rungs in order and stops at the first
failure, so the rung that breaks names the shape. Each rung adds one shape
over the rung below. Rungs 6-8 are the existing passive, smoke and hotspot
tests, and the ladder ends with `make run-negative-mesh` (NM1-NM8).

| Rung | Test | Shape added |
|---|---|---|
| 1 | `floonoc_mesh_rung1_item_test` | mesh item and ID helpers, no traffic (subclass of the VIP item, `post_randomize` -> `prepare`, `do_copy`, package helpers, and literal router coordinates: an oracle independent of `router_id` and `router_of`) |
| 2 | `floonoc_mesh_rung2_one_hop_test` | one flit, one hop R(0,0) -> R(1,0), East |
| 3 | `floonoc_mesh_rung3_two_hops_test` | one flit, two hops with an X-then-Y turn, R(0,0) -> R(1,1) |
| 4 | `floonoc_mesh_rung4_every_link_test` | every directed link once (smoke phase A only), serial |
| 5 | `floonoc_mesh_rung5_parallel_test` | two routers inject in the same cycle on disjoint paths; both accepted on the same clock edge |
| 6 | `floonoc_mesh_passive_test +ep0_stub` | `env.ep_0` passive, router 0 driven by a wire-level stub (see below) |
| 7 | `floonoc_mesh_smoke_test` | full smoke sequence (RM1-RM8) |
| 8 | `floonoc_mesh_hotspot_test +hs_mode=ring +hs_fill` | hotspot ring with Eject backpressure (RM10) |
| 9 | `floonoc_mesh_rung9_pkt2_test` | 2-flit packet, one hop: the packet is contiguous on the link and at Eject |
| 10 | `floonoc_mesh_rung10_pkt4_gap_test` | 4-flit packet, two hops, with an idle gap inside it: the gap is visible on each link (wire `gapped`) and the packet stays whole across it |
| 11 | `floonoc_mesh_rung11_contend_test` | two 4-flit packets from R(0,0) and R(1,0) share the North link of R(1,0). A's flit 1 has crossed, then A has an 8-cycle gap before flit 2; B's head is accepted inside that gap and waits behind A's lock. Checked: no interleave on the shared link, B's head accepted after A's flit 1 and before A's flit 2, B's head crosses after A's last flit, A's packet gapped. `C_BLOCKED_BY_OPEN_PACKET` must be hit (run_ladder.sh) |
| 12 | `floonoc_mesh_rung12_lying_body_test` | 4-flit packet over two hops whose body flits name other destinations: every hop follows the head's route (per-hop eff destination) |
| 13 | `floonoc_mesh_rung13_bp_mid_pkt_test` | 4-flit packet with the Eject sink held for 6 cycles mid-packet: the packet stays whole across the stall (no competitor, so this does not test the arbiter lock) |

**Passive smoke** (`make run-passive-mesh`, rung 6). Shaped like the system
bench of spec Section 9: `env.ep_0` is `UVM_PASSIVE` (monitor only), and
router 0's Eject port is driven by a plain SV stub in `tb_top_mesh` standing
in for a real NI. The stub sends one flit from R0 to every other router. No
virtual sequencer and no link tap are built (`has_vsqr = has_link_mon = 0`),
so the scoreboard runs without per-hop checks, and it prints
`hops not checked (no link monitor in this env)`. Tests that start a virtual
sequence (smoke, hotspot) need `has_vsqr = 1` and fatal otherwise; this test
sets `has_vsqr = 0` and starts its port sequences directly on each active
router's sequencer (`env.ep[r].sqr`, routers 1 to N-1), so it runs no virtual
sequence.

## Multi-flit packets (spec `docs/superpowers/specs/2026-11-15-multi-flit-packets-design.md`)

Requirements this part adds, each checked by the named tests. Router rungs are
named by their test (`floonoc_rung*`), the ladder position is in the table above.

| Requirement | Where it is checked |
|---|---|
| Route lock: body flits follow the head's route, not their own `dst_id` | router `floonoc_rung10_lying_body_test`, router N6, mesh rung 12, mesh NM8, unit rung 13 |
| Output atomicity: an output carries one packet at a time, no interleave | router `floonoc_rung9_contend_test`, mesh rung 11, tracker contiguity (unit rung 14; router and mesh trackers) |
| Lock across idle cycles and backpressure | router `floonoc_rung8_gap_lock_test` and `floonoc_rung11_backpressure_test`; mesh rung 11 (the one with a competitor), mesh rungs 10 and 13 only show that the packet survives a gap or a stall; wire `gapped` and `stretched` counters |
| Packet integrity: every packet ends with `last`, nothing dropped or left open | unit rung 11 (negative), router N5, mesh NM7 (closure at check_phase) |
| Multi-flit random traffic | router mixed smoke (`+max_pkt_len=4 +pkt_gap_pct=20`, seeds 1..3); mesh mixed smoke and hotspot at 2x2 and 5x5 |

Honest limits, found in two review rounds:

- **The per-hop path check cannot see a body-flit lock failure by itself.** RM8 derives each link's
  effective destination from that link's wire state, so a body flit re-routed by its own `dst_id` still
  looks like a legal hop. What catches it is the Eject "unexpected flit" check, the hop-count completeness
  check and the lying-body tests (unit rung 13, router `floonoc_rung10_lying_body_test`, mesh rung 12).
- **Only mesh rung 11 holds a lock against a competitor.** Mesh rungs 10 and 13 send a single packet, so they show
  that the packet survives an idle gap or a sink stall. They do not show the arbiter lock; rung 11 does.
- **The two-flit tests prove open and close only.** Router `floonoc_rung7_two_flit_test` and mesh rung 9
  show that a packet opens and closes the lock once. They do not show that the lock holds under contention;
  the contention and gap tests do that.
- **Lock covers are checked in named tests only.** Router `C_LOCK_STALL` is required by
  `floonoc_rung8_gap_lock_test`, `floonoc_rung9_contend_test` and `floonoc_rung11_backpressure_test`: a zero
  count fails them. Mesh `C_BLOCKED_BY_OPEN_PACKET` is required by mesh rung 11 through `scripts/run_ladder.sh`,
  and only at FIFO depth 2 (known_issues KI-14). No other test checks either cover.
- **The mesh cover is an input-FIFO-full proxy** (KI-14), not a direct observation of the lock.
- **The trackers see the wire, not the sequence.** A dropped `last` shows up as a stimulus mismatch (intent
  vs wire) and as a closure error at check_phase, not as a contiguity error.

## Deferred ideas (do not implement without spec backing)

- Output **data** stability under stall — upstream deliberately keeps the
  equivalent assertion commented out (`floo_router.sv:498`), and the
  output arbiter may legally switch payloads between competing inputs
  while valid is high.
- Cross-input arbitration fairness/ordering at one output — `rr_arb_tree`
  behavior, not documented as a router-level guarantee.
- Credit-counter range checks — credits are inert in `VcNaive`
  (`credit_o` constant 1); becomes meaningful only with `VcCredit`.
- Zero-latency/min-latency bounds — microarchitectural timing, not spec.

## Next-milestone candidates (smallest high-value expansion)

1. `NumVirtChannels = 2` (`VcNaive`): exercises the real VC arbiter path
   (`gen_single_phys` in `floo_vc_arbiter`), extends the interface to
   per-VC valid/ready — modest TB change, large new-RTL coverage.
2. `IdTable` routing config: exercises `addr_decode` path with a real
   route map.
