# FlooNoC × Verilator 5.052 × UVM — Smoke-Test Workspace

Independent, reproducible UVM verification scaffold around the
[PULP FlooNoC](https://github.com/pulp-platform/FlooNoC) `floo_router`,
simulated with **Verilator 5.052** and the **Accellera UVM 1800.2-2017
1.0** library. This is a feasibility/scaffolding milestone: it proves the
RTL + toolchain + methodology stack end-to-end on the smallest meaningful
DUT — it does not verify the whole NoC.

**Status: PASSING** — both the single-router bench and the 2x2 mesh bench;
see `docs/compatibility.md` for the full report. The same unit, router and mesh
ladders (53 runs, negatives included) also pass on the 4-state
[xezim](https://github.com/aionhw/xezim) simulator (0.11.7).

## Architecture overview

`tb_top.sv` generates clock/reset, instantiates one `floo_router`
(5 ports, XY routing at (1,1), 1 virtual channel, generic 64-bit flit —
types built with FlooNoC's own `floo_noc/typedef.svh` macros) behind five
`floonoc_port_if`s (one per port), and publishes each virtual interface
through `uvm_config_db` before `run_test()`. Five `floonoc_port_agent`s
(shared VIP, `tb/vip/`) drive flit items (10 directed + 15
constrained-random, then rounds of 2-5 flits in flight at once, all
constrained to routes that are legal under the router's
`NoLoopback`/`XYRouteOpt` defaults) into the input ports and randomly
backpressure the outputs; a stimulus checker in each active agent compares
the sequence's intent with what reached the wire; each monitor publishes
every accepted/delivered handshake through analysis ports to a scoreboard (routing per the documented XY rule,
payload integrity, no loss/duplication, per input→output ordering) and
a covergroup subscriber (src/out/backpressure + src×out cross).
Interface-level SVA mirrors the DUT's own valid-stability contracts.
Upstream FlooNoC sources are a pinned, unmodified checkout; all
dependencies resolve through Bender at `Bender.lock` revisions.

## Prerequisites

- **Verilator 5.052 exactly** (build fails early on other versions;
  override with `REQUIRED_VERILATOR=` at your own risk)
- **Bender** ≥ 0.28 (`brew install bender`)
- **lz4** headers for FST tracing on macOS (`brew install lz4`)
- **A UVM 1800.2 library** the testbench and simulator both accept — point
  `UVM_HOME` at the kit's root (the directory containing `src/uvm_pkg.sv`).
  Developed and tested against the **Accellera 1800.2-2017 1.0** kit; nothing
  release-specific is used, so a compatible UVM should work. `UVM_HOME` is not
  version-gated — `make setup` only verifies `UVM_HOME/src/uvm_pkg.sv` exists.
- git, a C++17 compiler, GNU make

## Quick start

```sh
make setup         # clone/pin FlooNoC v0.8.4 + bender checkout + verify UVM
                   #   (verifies tracked ./Bender.lock matches the pinned checkout)
make sources       # generate build/sources.f (deterministic filelist)
make lint          # Verilator lint-only; zero unwaived warnings
                   #   (waivers documented in docs/waiver_register.md)
make build         # compile the UVM smoke test (~40 s)
make run           # execute; nonzero exit on any UVM error
make run-negative  # 6 fault-injection self-tests that MUST fail with the
                   #   expected diagnostic (proves checkers aren't vacuous)
make ladder-unit   # 14 unit rungs of the shared VIP (no DUT), stop at first failure
make ladder-router # 12 router rungs (+ run-negative), stop at first failure
make waves         # FST tracing -> waves/tb_top.fst (auto-retry, KI-1)
make waves-vcd     # deterministic VCD fallback -> waves/tb_top.vcd
make cov           # coverage report split into FUNCTIONAL / ASSERTION / CODE
make cov-all       # union coverage over the ladder rungs + mixed seeds (cov-all-mesh too)
make doctor        # print tool/pin/DUT status
make clean         # remove build outputs (keeps logs/)
```

Expected `make run` tail:

```
UVM_INFO ... [SB] accepted=52 delivered=52 matched=52 mismatched=0 pending=0
UVM_INFO ... [RESULT] *** TEST PASSED *** (52 flits accepted, 52 delivered, 52 matched, 0 mismatches)
UVM_ERROR :    0
[verilator] run PASS (log: logs/run.log, coverage: logs/coverage.dat)
```

### Mesh bench (MeshX x MeshY mesh of routers, 2x2 by default)

A second, independent bench over a `MeshX` x `MeshY` mesh of `floo_router`
instances (2x2 by default; `tb/top/floonoc_mesh_dut.sv`, driven by
`floonoc_mesh_tb_pkg` on the shared VIP). It shares the VIP and
`floo_tb_common_pkg` with the single-router bench but is never compiled with
it: it builds as a separate Verilator binary with its own top module, object
directory and coverage file, and the two must never be compiled into one
invocation (see `docs/known_issues.md`).

```sh
export UVM_HOME=/path/to/1800.2-2017-1.0
make sources
make lint-mesh          # UVM-free elaboration of the mesh RTL
make build-mesh         # compile tb_top_mesh + floonoc_mesh_tb_pkg
make run-mesh           # positive smoke test (expects TEST PASSED)
make run-negative-mesh  # 8 fault injections, each must be caught
make run-passive-mesh   # router 0's Eject port passive, wire-level stub drives it
make ladder-mesh        # 13 mesh rungs + run-negative-mesh, stop at first failure
make cov-mesh           # functional / assertion / code coverage split
```

Mesh size and FIFO depth are build parameters. Pass the same variables to
every mesh target; non-default values tag the obj dir, logs and coverage file
(`build/obj_dir_mesh_5x5`, `logs/coverage_mesh_5x5.dat`):

```sh
make build-mesh MESH_X=5 MESH_Y=5          # also MESH_IN_FIFO_DEPTH / MESH_OUT_FIFO_DEPTH
make run-mesh   MESH_X=5 MESH_Y=5 PLUSARGS=+mesh_num_random=60
make run-negative-mesh MESH_X=5 MESH_Y=5
```

Multi-flit packets (opt-in). By default every packet is one flit. Two plusargs
turn on packets, in the router and mesh smoke tests and in the hotspot:

- `+max_pkt_len=N`: each packet has 1..N flits (N in 1..64; out of range is a
  fatal error).
- `+pkt_gap_pct=P`: per body flit, a P% chance of a 1..3 cycle idle gap inside
  the packet (P in 0..100).

```sh
make run PLUSARGS="+max_pkt_len=4 +pkt_gap_pct=20 +verilator+seed+1"        # router
make run-mesh PLUSARGS="+max_pkt_len=4 +pkt_gap_pct=20 +verilator+seed+1"   # mesh 2x2
```

Hotspot test: S routers at distance d from a target T each send K flits to T
in the same cycle while T's Eject is stalled, then released. It reports
contention coverage, per-router backpressure, the arbitration order and
latency:

```sh
make run-mesh MESH_X=5 MESH_Y=5 TEST=floonoc_mesh_hotspot_test \
     PLUSARGS="+hs_mode=ring +hs_fill"   # also +hs_target= +hs_d= +hs_k= +hs_hold= +hs_hold_cycles=
make cov-mesh MESH_X=5 MESH_Y=5 TEST=floonoc_mesh_hotspot_test
```

Expected `make run-mesh` tail:

```
UVM_INFO ... [COV] sampled 30 flits, flit_cg coverage = 85.7%
UVM_INFO ... [COV] sampled 40 link hops, link_cg coverage = 100.0% (8 links)
UVM_INFO ... [SB] accepted=30 delivered=30 matched=30 mismatched=0 pending=0
UVM_INFO ... [SB] hops checked=40 (XY model predicts 40) path_violations=0
UVM_INFO ... [RESULT] *** TEST PASSED *** (30 flits accepted, 30 delivered, 30 matched, 0 mismatches)
[verilator] mesh run PASS (log: logs/run_mesh.log, coverage: logs/coverage_mesh.dat)
```

Endpoints are router indices, not port directions: the TB touches only each
router's Eject port, and North/East/South/West are inter-router links inside
the mesh DUT. Those links are *observed* read-only, via hierarchical references
into the wrapper, so the scoreboard can check every hop against the XY
routing model (RM8) independently of the DUT's own assertions. Traffic is generated from the topology helpers rather than a
literal table — every physical link in both directions, both mesh diagonals
(guaranteeing a full-diameter route), a same-pair burst that gives the
ordering check something to order at every seed, then constrained-random
legal flits.

Mesh size is set in `config/dut_config_mesh.svh`. The UVM layer derives every
bound from it (`NumRouters`, `MeshDiameter`), so no mesh dimension is
hardcoded above the config header — though only the sizes in
`docs/compatibility.md` are verified (2x2 and 5x5 on the current bench; 3x3
and 4x4 in the earlier sweep), and `floo_tb_mesh_pkg`'s elaboration-time `MeshCoordWidthGuard` is what
stops a coordinate width too narrow for the configured dimensions from
silently truncating.

## Pinned revisions

| Component | Revision |
|---|---|
| FlooNoC | `14c253c996fcdc78b793fe28ac18964769b768df` (`v0.8.4`) |
| HDL deps | `./Bender.lock` (version-controlled source of truth; `make setup` fails on drift vs. the pinned checkout) |
| UVM | Accellera 1800.2-2017 kit 1.0 (tested; not version-gated — any compatible 1800.2 UVM should work) |
| Verilator | 5.052 (enforced) |

## Layout

```
Bender.lock       tracked HDL dependency lockfile (source of truth)
config/           verilator.f, documented waivers, coverage scope, DUT config, filelist whitelist
rtl_or_vendor/    floonoc/ — pinned upstream checkout (never edited)
tb/               top/ interfaces/ pkg/ tests/ sequences/ agents/ env/ coverage/ assertions/
scripts/          setup_deps.sh, bender_sources.sh, run_verilator.sh, run_ladder.sh, cov_all.sh, trace_gate.sh
docs/             dut_scope, assumptions, verification_plan, uvm_coverage, waiver_register, compatibility, known_issues
build/ logs/ waves/   generated (gitignored)
```

## Known limitations

Full list with evidence: `docs/known_issues.md` (KI-n below).

- The intermittent FST-writer crash at exit on Verilator 5.050 (KI-1) has not
  reproduced on 5.052 in 43/43 traced runs, so it is treated as fixed.
  `make waves` keeps its retry and `make waves-vcd` stays as a fallback.
- Verilator is 2-state (and the bench builds with `--x-initial 0 --x-assign 0`),
  so it can hide X-propagation bugs, in the bench as well as the DUT. A 4-state
  simulator found one such bench bug in the mesh rung1 test (now fixed).
- Verilator blind spots: per-bit drivenness through the mesh generate wiring is
  not tracked (KI-7), and a `--timing` NBA ordering bug (KI-11) needed a bench
  workaround.
- UVM runs with its DPI-C regex and command-line helpers
  (`tb/dpi/uvm_dpi_nohdl.cc`); only the HDL backdoor is off
  (`UVM_HDL_NO_DPI`, KI-2).
- Covergroups require `with function sample(...)` style; array bins are
  aggregated in `coverage.dat` (KI-3).
- Pass/fail is enforced by `scripts/run_verilator.sh` grepping the UVM
  report summary (KI-4) — use the script, not the raw binary, in CI.
- Default smoke scope: single-flit packets only (multi-flit is opt-in via `+max_pkt_len`), 1 VC, no illegal-destination
  testing (unspecified upstream), no AXI chimneys.

## License

This testbench and its scaffolding (everything under `tb/`, `config/`,
`scripts/`, `docs/`, and the build files) are licensed under
**Apache-2.0** — see [`LICENSE`](LICENSE).

Upstream [PULP FlooNoC](https://github.com/pulp-platform/FlooNoC) RTL is
fetched unmodified at the pinned revision by `make setup` and remains under
its own licenses (Solderpad SHL-0.51 / Apache-2.0); it is not redistributed
in this repository. The Accellera UVM library is likewise obtained separately
under its own license and is not included here.
