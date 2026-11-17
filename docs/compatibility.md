# Verilator 5.052 / FlooNoC Compatibility Report

Generated after the first fully passing smoke run (2026-07-12); updated
2026-07-13 with the coverage split, negative self-tests, measured FST
retry statistics, VCD fallback, and tracked lockfile. Re-verified 2026-09-09
on Verilator 5.052 (bumped from 5.050): lint, build, positive run, and all
three negative self-tests re-confirmed green with no bench changes.

## Tool and revision pins

| Item | Value |
|---|---|
| Verilator | `Verilator 5.052 2026-09-05 rev vUNKNOWN-built20260905` (Homebrew, macOS arm64); was `5.050 2026-07-01` before the 2026-09-09 bump |
| Bender | 0.32.1 |
| FlooNoC | `14c253c996fcdc78b793fe28ac18964769b768df` (tag `v0.8.4`), unmodified |
| common_cells | 1.39.0 @ `9ca8a7655f741e7dd5736669a20a301325194c28` (Bender.lock) |
| axi (axi_pkg.sv only) | 0.39.9 @ `a256a3b86394fedf19e361047fccfdd7f6ef83e4` (Bender.lock) |
| UVM | Accellera 1800.2-2017 1.0 kit (`UVM_HOME`), DPI-C regex/command-line helpers compiled in, HDL backdoor off (`UVM_HDL_NO_DPI`), unmodified — tested version; nothing 1.0-specific is used, so any compatible 1800.2 UVM should work |
| Other Bender deps (iDMA, cvfpu, atomics, ...) | fetched/pinned by Bender.lock, **not compiled** |

## Selected DUT and configuration

`floo_router`, 5 ports (N/E/S/W/Eject), `XYRouting` at (1,1), 1 virtual /
1 physical channel, `InFifoDepth=2`, `OutFifoDepth=2`, generic 64-bit
flit, collectives disabled. Full rationale: `docs/dut_scope.md`.

## Command lines

Key options (full `.f` in `config/verilator.f`, exact command preserved in
`build/build_cmd_fst.txt` / `build_cmd_vcd.txt` and
`logs/build_fst.log` / `logs/build_vcd.log`):

```
verilator --binary -j 0 -sv --timing --assert
  --coverage-user --coverage-line config/coverage_scope.vlt
  --trace-fst --trace-structs --x-initial 0 --x-assign 0
  +define+UVM_HDL_NO_DPI --vpi config/verilator_waivers.vlt
  -CFLAGS "-I<UVM>/src/dpi -I tb/dpi/include -Wno-deprecated-declarations"
  -CFLAGS -I<lz4>/include -LDFLAGS "-L<lz4>/lib -llz4"
  -f build/sources.f <uvm_pkg.sv> tb/dpi/uvm_dpi_nohdl.cc <tb sources> --top-module tb_top
```

(`--coverage-line` is scoped to the DUT closure by
`config/coverage_scope.vlt`; UVM and TB sources are excluded from code
coverage. A second flavor with `--trace-vcd` builds into
`build/obj_dir_vcd/` for the stable waveform fallback.)

Lint: `verilator --lint-only -sv --timing` on DUT + `lint_wrapper` (no UVM).
Run: `Vtb_top +UVM_TESTNAME=floonoc_smoke_test +UVM_NO_RELNOTES
+verilator+coverage+file+logs/coverage.dat [+trace]`.

## Results

| Stage | Result | Evidence |
|---|---|---|
| Lint (DUT + wrapper) | **PASS** — zero *unwaived* warnings; 8 waivers, each documented with observed message, reason, and revisit condition | `logs/lint.log`, `docs/waiver_register.md` |
| Compile (UVM smoke test, FST + VCD flavors) | **PASS** (~40 s wall each) | `logs/build_fst.log`, `logs/build_vcd.log` |
| Simulation | **PASS** — 52 flits accepted, 52 delivered, 52 matched, 0 mismatches, `UVM_ERROR: 0`, `*** TEST PASSED ***` (10 directed + 15 random + 8 concurrent rounds; the total is seed-dependent: seeds 1/2/3 gave 52/56/55) | `make run` (local baseline `logs/baseline/router_smoke_concurrent.log`, gitignored) |
| Coverage — functional (covergroup) | `flit_cg` **73.0%** (27/37 bins) over 52 samples (default seed; was 62.2% = 23/37 over 25 samples before the concurrent phase) — pure covergroup data, reported separately from code/assertion coverage | `make cov` § FUNCTIONAL, `logs/coverage_summary.log` |
| Coverage — assertion (SVA cover) | **100%** (3/3 cover points: in-handshake ×52, out-handshake ×52, backpressure ×11) | `make cov` § ASSERTION |
| Coverage — code (DUT line) | **48.9%** (44/90 points, DUT closure only — UVM/TB excluded via `config/coverage_scope.vlt`) | `make cov` § CODE, `logs/coverage_report/` |
| Negative self-tests (N1–N4) | **PASS**: payload corruption, wrong-route expectation, held backpressure and an x/y-swapped Eject encode (N4) each produced the required controlled failure with the expected diagnostic, so the checkers are proven non-vacuous. N4 is caught by the Eject agent's stimulus checker (`stimulus mismatch at port 4`) while the monitor-fed scoreboard reports `mismatched=0`; it was also shown to **pass** (0 `UVM_ERROR`) when the scoreboard was fed from the input monitor with no stimulus checker, which confirms the hole it guards was real | `make run-negative`, `logs/run_floonoc_neg_*.log` |
| FST waves | **PASS via automated retry (KI-1)** — measured 10/10 green, worst case attempt 2/5; ~23% raw writer-crash rate absorbed by retry (residual ≈ 0.1%) | `waves/tb_top.fst`, `docs/known_issues.md` |
| VCD waves (stable fallback) | **PASS deterministically** — separate `--trace-vcd` build, no retry needed | `make waves-vcd`, `waves/tb_top.vcd` |
| Reproducibility | **PASS** — `Bender.lock` tracked at repo root; `make setup` fails on any drift vs. the pinned checkout (drift path tested) | `Bender.lock`, `scripts/setup_deps.sh` |

### Shared-VIP migration (SP1, Verilator 5.052, 2026-10-31)

The single-router bench was rebuilt on the shared VIP (`floo_tb_common_pkg`,
`floonoc_vip_pkg`; five `floonoc_port_agent`s in `floonoc_router_env`). The
mesh bench was not touched (SP2).

| Stage | Result | Evidence |
|---|---|---|
| Behavior-neutral restructure | **PASS** — the 10-line transaction trace (`floonoc_trace_test`, directed flits, every output always ready) is identical before and after every step (`scripts/trace_gate.sh`) | `logs/baseline/router_trace.txt` |
| Mesh trace gate (`scripts/trace_gate.sh check mesh`) | diffs `floonoc_mesh_trace_test` (smoke phases A-C with `num_random = 0`, every Eject output always ready) against `logs/baseline/mesh_trace{,_sb}.txt` (15 trace lines at 2x2). Used to prove SP2 Tasks 1 and 3 behavior-neutral | `logs/baseline/mesh_trace.txt`, `scripts/trace_gate.sh` |
| Unit ladder | **PASS** — `[ladder] unit: all 8 rungs PASS` (tb_top_unit, no DUT) | `make ladder-unit` |
| Router ladder | **PASS** — `[ladder] router: all 7 rungs PASS` (rungs 1-6 + `floonoc_smoke_test`), then N1-N4 | `make ladder-router` |
| Smoke with concurrency | **PASS** — 52/52/52, `mismatched=0 pending=0`, `flit_cg` 73.0%; rung 4 asserts two inputs handshake in the same cycle, rung 5 three same-cycle input handshakes and three distinct Eject delivery cycles (both proven by mutation to fail when the sequence is serialised) | `make run` (local baseline `logs/baseline/router_smoke_concurrent.log`, gitignored) |
| Negative self-tests | **PASS** — N1-N4 caught (N4 by the stimulus checker) | `make run-negative` |
| Mesh bench untouched | **PASS** — `mesh run PASS`, 5/5 negatives caught, `[SB]/[LAT]/[COV]` lines identical to the local (gitignored) pre-SP1 baseline `logs/baseline/mesh_smoke.log` | `make run-mesh`, `make run-negative-mesh` |

Two Verilator 5.052 / bench limits found on the way are in
[known_issues.md](known_issues.md) (KI-10, KI-11).

## Results — mesh bench (`tb_top_mesh`, 2x2)

Second, independent bench: separate Verilator binary, separate top module,
separate object directory and coverage file (see
[known_issues.md](known_issues.md) KI-6). Numbers below are from the same
session as the single-router results above, Verilator 5.052.

| Stage | Result | Evidence |
|---|---|---|
| Lint (mesh RTL + wrapper, no UVM) | **PASS** — zero unwaived warnings, run with `-Wwarn-UNDRIVEN` on top of the single-router flag set; one waiver (W9), documented | `logs/lint_mesh.log`, `docs/waiver_register.md` |
| Compile (mesh UVM bench) | **PASS** (~45 s wall) | `logs/build_mesh.log` |
| Simulation | **PASS** — 30 flits accepted, 30 delivered, 30 matched, 0 mismatches, 0 pending, `UVM_ERROR: 0`, `UVM_FATAL: 0`, `*** TEST PASSED ***` at `@ 620000` (printed sim time), re-measured 2026-11-01 on the shared-VIP mesh | `logs/run_mesh.log` |
| Coverage — functional (covergroup) | **88.9%** (32/36 bins). `flit_cg` 85.7% (24/28, 30 real samples): all four coverpoints 100%, and `x_src_dst` 12/16 = 75%, at its structural ceiling (the 4 unhit bins are exactly the `src == dst` diagonal, which `c_legal_route` makes unreachable). `link_cg` 100% (8/8 links, 40 observed hops) | `make cov-mesh` § FUNCTIONAL, `logs/coverage_summary_mesh.log` |
| Coverage, assertion (SVA cover) | **75.0% (3/4)** (SP2, before the fifth cover): `C_IN_HANDSHAKE`, `C_OUT_HANDSHAKE`, `C_OUT_BACKPRESSURE` hit; **`C_IN_BACKPRESSURE` reads 0**, and that is a measured property of the configuration, not a stimulus accident. See the note below | `make cov-mesh` § ASSERTION |
| Coverage — code (DUT line) | **48.9%** (44/90 points, DUT closure only; re-measured 2026-11-01, was 47.8% = 43/90 before SP2) | `make cov-mesh` § CODE, `logs/coverage_report_mesh/` |
| Per-hop XY path check (RM8) | **PASS**: 40 link hops checked, 40 predicted by Σ `exp_hops()`, 0 path violations. Also verified with `+define+ASSERTS_OFF` (DUT's `XYDirectionNotAllowed` compiled out: 0 refs in generated C++): still 40 hops checked, and NM4 still caught | `logs/run_mesh.log` (`hops checked=` line) |
| Negative self-tests (NM1–NM6) | **PASS**: payload corruption, wrong-router expectation, held backpressure a perturbed XY-model hop direction (NM4, `path violation`), a hotspot source started one cycle late (NM5, `simultaneity violated: source R1 ...`), and router 0's first flit encoded with dst x/y swapped on the wire (NM6, `stimulus mismatch at port 0`, with the scoreboard still reporting `mismatched=0`) each produced the required controlled failure with the expected diagnostic | `make run-negative-mesh`, `logs/run_floonoc_mesh_neg_*.log` |
| Single-router bench unaffected by the mesh work | **PASS**: the mesh bench adds no dependency on single-router sources. (The single-router bench was since changed deliberately: the G1 checker fix, then the shared-VIP migration; see the SP1 section above for its current numbers) | `make lint && make build && make run && make run-negative` |

### Mesh size as a build parameter (smoke, Verilator 5.052, 2026-09-30)

`make build-mesh MESH_X=<n> MESH_Y=<n>`, `make run-mesh ... PLUSARGS=+mesh_num_random=60`.
Every size also passes NM1–NM5 (`make run-negative-mesh MESH_X=<n> MESH_Y=<n>`); the
SP2 table below has the current NM1–NM6 numbers at 2x2 and 5x5.

| Size | Flits (A + B + C + random) | Result | Link hops (= Σ exp_hops) | link_cg | Functional (all covergroups) | Assertion | DUT line |
|---|---|---|---|---|---|---|---|
| 2x2 | 8 + 4 + 3 + 15 = 30 | 30/30/30 | 40 | 8/8 | 88.9% | 75% (3/4) (SP2, before the fifth cover) | 47.8% |
| 3x3 | 24 + 4 + 3 + 60 = 91 | 91/91/91 | 161 | 24/24 | 69.0% (89/129) | 75% (3/4) (SP2, before the fifth cover) | 48.9% |
| 4x4 | 48 + 4 + 3 + 60 = 115 | 115/115/115 | 248 | 48/48 | 52.9% (182/344) | 75% (3/4) (SP2, before the fifth cover) | 48.9% |
| 5x5 | 80 + 4 + 3 + 60 = 147 | 147/147/147 | 324 | 80/80 | 35.0% (268/765) | 75% (3/4) (SP2, before the fifth cover) | 48.9% |

Functional coverage falls with size because the `x_src_dst` cross grows as
N²: 625 bins at 5x5 against 147 flits. It is a stimulus-volume number, not a
gap in any directed case, since every link is hit at every size. Run time is at
most 2 s at every size. The 2026-09-29 reference for a lone 2x2 build is about
50 s. The builds measured here ran 3 or 4 sizes in parallel on one machine and
took 164–435 s each, so those figures are contention-inflated rather than
per-size costs.

**Latency** (accept-to-deliver, driver input handshake to monitor output
handshake, printed by the scoreboard for every run). The smoke runs give about
2 cycles per router plus 2:

| hops | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 |
|---|---|---|---|---|---|---|---|---|
| avg cycles (5x5 smoke) | 4.2 | 6.4 | 8.6 | 10.3 | 12.0 | 16.0 | 16.2 | 18.6 |
| 2x2 smoke | 4.3 | 6.1 | | | | | | |

This matches the 2026-09-29 reference (1 hop 4.1, 2 hops 6.2, measured from
monitor in/out lines).

### Mesh on the shared VIP (SP2, Verilator 5.052, 2026-11-01)

The mesh bench now runs on the shared VIP: one `floonoc_port_agent` per router
Eject port (`env.ep_<r>`), a scoreboard fed by the endpoint monitors, and an
exact smoke flit count (`NumLinks + 7 + num_random`). Every number below was
measured in this session; none is copied from an expectation.

| Check | 2x2 | 5x5 | Evidence |
|---|---|---|---|
| Smoke (default `num_random`) | **30/30/30**, 0 mismatches, 0 pending; hops **40 = XY model**, 0 path violations; `link_cg` **100% (8 links)**; `flit_cg` 85.7% | **102/102/102**, 0 mismatches, 0 pending; hops **188 = XY model**, 0 path violations; `link_cg` **100% (80 links)**; `flit_cg` 22.9% (see the note below) | `logs/run_mesh.log`, `logs/run_mesh_5x5.log` |
| Hotspot ring + fill | 18/18/18, 0 mismatches, hops 18 = XY model | **104/104/104**, 0 mismatches, hops **208 = XY model**; `[LAT]` identical line-for-line to the pre-SP2 baseline `logs/baseline/mesh5_hotspot_ring_fill_sp2.log` (avg 71.5, min 36, max 115) | `logs/run_floonoc_mesh_hotspot_test.log`, `logs/run_floonoc_mesh_hotspot_test_5x5.log` |
| Passive smoke (`ep_0` passive, wire stub on router 0) | 6/6/6 matched | 48/48/48 matched | `make run-passive-mesh`, `logs/run_floonoc_mesh_passive_test_5x5.log` |
| Mesh ladder (`make ladder-mesh`) | **8/8 rungs PASS**, then NM1–NM6 **6/6 caught** | **8/8 rungs PASS**, then NM1–NM6 **6/6 caught** | 5x5: `logs/run_floonoc_mesh_*_5x5.log`; 2x2: `logs/run_floonoc_mesh_rung*_test.log` |
| Router side, rebuilt after the mesh work (2x2) | unit ladder **8/8**, router ladder **7/7** + N1–N4 **4/4 caught**, trace gate **IDENTICAL (10 lines)** | not run | `make ladder-unit`, `make ladder-router`, `scripts/trace_gate.sh check` |
| Functional / assertion / line coverage (`make cov-mesh`, smoke) | **88.9%** (32/36), `flit_cg` 85.7%, assertion **75% (3/4)** (SP2, before the fifth cover), DUT line **48.9% (44/90)** | not re-measured for SP2 | `logs/coverage_summary_mesh.log` |

**Latency moved with the new random stream (T3).** 2x2 smoke `[LAT]`:
1 hop avg 4.4 (was 4.3), 2 hops avg 7.0 (was 6.1). `flit_cg` and `link_cg`
did not move. 5x5 smoke `[LAT]` by hop count (avg cycles): 1: 4.2, 2: 6.2,
3: 8.0, 4: 10.0, 5: 12.0, 6: 15.0, 7: 16.0, 8: 18.3.

**5x5 smoke `flit_cg` is 22.9%.** That is Verilator's pooled figure, hit over
total across all 685 bins of the covergroup at 5x5. It is not an average of the
coverpoints, so it is not comparable to the 2x2 85.7% or to other simulators'
average-of-coverpoints figures.

### Hotspot test (`floonoc_mesh_hotspot_test`, Verilator 5.052, 2026-09-30)

`make run-mesh MESH_X=5 MESH_Y=5 TEST=floonoc_mesh_hotspot_test PLUSARGS="+hs_mode=ring +hs_fill"`.
T is the centre, the Eject output is held for H cycles and then released to 100%.
Every run PASSED (0 errors, 0 mismatches), and in every run all sources' first
flits hand-shook in the same cycle (t=85 ns).

| Size / mode | d | S | K | H | Flits | T inputs stalled together (cycles) | Per-input stall cov | Sources with Eject-input backpressure | Latency avg (min–max) |
|---|---|---|---|---|---|---|---|---|---|
| 2x2 axis local | 1 | 2 | 5 | 34 | 10 | 31 (both live inputs) | 50%, structural (2 live inputs) | none | 37.5 (35–40) |
| 2x2 axis fill | 1 | 2 | 9 | 42 | 18 | 39 | 50%, structural | **2/2** | 38.3 (9–50) |
| 3x3 axis local | 1 | 4 | 5 | 34 | 20 | 31 | 100% | none | 42.5 (35–50) |
| 3x3 axis fill | 1 | 4 | 9 | 42 | 36 | 39 | 100% | **4/4** (45–48 cyc, 2–3 hs) | 44.2 (22–61) |
| 4x4 axis local | 1 | 4 | 5 | 34 | 20 | 31 | 100% | none | 42.5 (35–50) |
| 4x4 axis fill | 1 | 4 | 9 | 42 | 36 | 39 | 100% | **4/4** | 44.2 (22–61) |
| 5x5 axis local | 2 | 4 | 5 | 38 | 20 | 33 | 100% | none | 46.5 (39–54) |
| 5x5 axis fill | 2 | 4 | 13 | 54 | 52 | 49 | 100% | **4/4** (55–58 cyc, 2–3 hs) | 64.0 (36–85) |
| 5x5 ring local | 2 | 8 | 5 | 38 | 40 | 33 | 100% | none | 56.5 (39–74) |
| 5x5 ring fill | 2 | 8 | 13 | 54 | 104 | 49 | 100% | **8/8** (51–108 cyc, 3–7 hs) | 71.5 (36–115) |

"All live inputs stalled" and "requesting-at-eject" are hit in every run. At
2x2 the per-input and requesting bins for the two missing directions are
structurally unreachable. In `local` mode no source is ever backpressured, as
expected: K fills only T's own buffers. **5x5 ring fill: assertion coverage
100% (4/4)**, meaning `C_IN_BACKPRESSURE` is non-zero and `A_IN_VALID_STABLE`
is no longer vacuous.

**Arbitration (a measurement; fairness is not assumed, A8-M).**
- *axis:* a strict rotation N→E→S→W at T's Eject after release (5x5:
  `22 14 2 10 22 14 2 10 ...`), exactly one flit per source per window of 4. No
  source waits behind more than 3 others.
- *2x2:* the first two ejections after release come from the same source (the
  Eject output FIFO had already taken two flits during the hold), then it
  alternates.
- *ring:* round-robin is fair **per input port, not per flow**. The single
  sources on E and W (R14, R10) get one slot in four and wait behind at most 3
  others. The three sources merged onto each of N and S share that port's
  slot: each waits behind up to 8 others, and they finish last, alternating
  N/S once E and W have drained.

**K deviation, measured.** With the handoff's local K = InFifoDepth + 1 = 3 at
5x5, only S and W ever stalled, "all inputs stalled" was 0 cycles, and
per-input stall coverage was 75%. T's shared Eject output FIFO absorbs two
flits during the hold. K = In + Out + 1 = 5 gives four-way stall in every run.

### Why mesh assertion coverage is 3/5 (60%) in default smoke and should stay that way

(This section is about the **smoke** test. The hotspot `+hs_fill` runs make
the assertion live and read 100%; see above.)

(Note from the multi-flit work: the mesh now has five covers, the SP2 four plus `C_BLOCKED_BY_OPEN_PACKET`.
A default smoke run hits the same three covers and reads 3/5 = 60%; the 75% above is 3 of the old 4. The
multi-flit results section has the current numbers.)

`A_IN_VALID_STABLE` (the TB must hold `valid_in` stable until the DUT takes
the flit) is **vacuous in the smoke configuration**. Its antecedent is input-side
backpressure, and the mesh cannot produce any at this traffic level:

- The mesh holds `NumRouters * NumPorts * (InFifoDepth + OutFifoDepth)` =
  4 x 5 x 4 = **80 flit slots**, the driver keeps at most one flit
  outstanding, and the test sends 30. No Eject input FIFO can fill.
- Measured, not assumed: forcing the driver's `ready_pct` to 10 took
  `C_OUT_BACKPRESSURE` from 3 to 200 while `C_IN_BACKPRESSURE` stayed 0.
  Forcing it to 0 stalled every flit in the mesh (`accepted=27 delivered=0
  pending=27`) and *still* all flits were accepted on the input side with
  `C_IN_BACKPRESSURE` = 0.

`C_IN_BACKPRESSURE` exists precisely to make that visible: it is the exact
antecedent of `A_IN_VALID_STABLE`, so a zero count is standing evidence that
the assertion is currently dead weight rather than a passing check. **Do not
delete the cover to make the percentage read 100%** — the assertion is a real
TB-side obligation and starts working the moment flits in flight exceed the
buffering. The single-router bench has the identical blind spot and reads
100% (3/3) only because it has no equivalent cover; retrofitting one there is
a candidate follow-up.

### Checker effectiveness beyond the negative tests

Two checks were additionally proven live by mutation rather than by argument:

- **Ordering (RM6).** Replacing the scoreboard's `pop_front` with `pop_back`
  fails the run (6 mismatches). With the random phase disabled entirely it
  still fails (4 mismatches on 15 directed flits), so the directed same-pair
  burst — not the random draw — is what gives the check something to order,
  at every seed.
- **The three SVA statements.** Each was mutated individually (Verilator
  aborts at the first failure) and each fired with its own message:
  `A_OUT_QUIET_IN_RESET` at t=5 ns, `A_OUT_VALID_STABLE` at t=145 ns,
  `A_IN_VALID_STABLE` at t=85 ns (antecedent mutated, since its natural
  antecedent never occurs — see above).

## Results: multi-flit packets (Verilator 5.052, 2026-11-15)

Branch `feat/multi-flit-packets` (not merged). Design: `docs/superpowers/specs/2026-11-15-multi-flit-packets-design.md`.
Every number here was measured on this tree, in the commands listed. Default runs use no new plusargs. Mixed runs use
`+max_pkt_len=4 +pkt_gap_pct=20`.

### Regression proof (default runs)

| Check | Result | Command |
|---|---|---|
| Trace gate, router | **IDENTICAL (10 lines)**; baseline not re-recorded | `./scripts/trace_gate.sh check router` |
| Trace gate, mesh | **IDENTICAL (15 lines)** | `./scripts/trace_gate.sh check mesh` |
| Router smoke | **52/52/52**, 0 mismatches, 0 UVM warnings, 0 errors | `make run` |
| Mesh 2x2 smoke | **30/30/30**, hops **40 = XY model**, 0 path violations, `link_cg` 100% (8 links), `flit_cg` 85.7% | `make run-mesh` |
| Mesh 5x5 smoke | **102/102/102**, hops **188 = XY model**, `link_cg` 100% (80 links), `flit_cg` 22.9% | `make run-mesh MESH_X=5 MESH_Y=5` |
| Mesh 5x5 hotspot ring + fill | **104/104/104**, 17 "compared nothing" warnings (KI-12), `[LAT]` (10 lines) identical to `logs/baseline/mesh5_hotspot_ring_fill_sp2.log` | `make run-mesh MESH_X=5 MESH_Y=5 TEST=floonoc_mesh_hotspot_test PLUSARGS="+hs_mode=ring +hs_fill"` |
| Passive mesh | **6/6** (2x2), **48/48** (5x5) matched | `make run-passive-mesh`, `make run-passive-mesh MESH_X=5 MESH_Y=5` |
| Lint | zero unwaived warnings, router and mesh | `make lint`, `make lint-mesh` |

The passive and hotspot checks were run again after the final edit. The passive counts were already measured on
the merged tree.

### Ladders and negatives

| Suite | Result | Command |
|---|---|---|
| Unit ladder | **14/14 rungs PASS** (rungs 9-14 new) | `make ladder-unit` |
| Router ladder | **12/12 rungs PASS**, then negatives **6/6 caught** (N5 dropped last, N6 lock ignored by the scoreboard) | `make ladder-router` |
| Mesh 2x2 ladder | **13/13 rungs PASS**, then negatives **8/8 caught** (NM7 dropped last, NM8 lock ignored) | `make ladder-mesh` |
| Mesh 5x5 ladder | **13/13 rungs PASS**, then negatives **8/8 caught** | `make ladder-mesh MESH_X=5 MESH_Y=5` |

Rung 11 (mesh, shared link contention) proves that the second packet's head is accepted during the first packet's
8-cycle idle gap. Its times, from `logs/run_floonoc_mesh_rung11_contend_test.log` (2x2) and
`logs/run_floonoc_mesh_rung11_contend_test_5x5.log` (5x5), are the same at both sizes:

| Event (shared link R(1,0).North or the router input) | Time (ps) |
|---|---|
| A's flit 1 crosses the shared link | 135000 |
| B's head accepted at the router (Eject input of R(1,0)) | 145000 |
| A's flit 2 crosses the shared link (after the 8-cycle gap) | 225000 |
| A's last flit crosses | 235000 |
| B's head crosses the shared link | 245000 |

B's head lands between A's flit 1 and flit 2, so it really waits behind A's lock. `scripts/run_ladder.sh` checks the `C_BLOCKED_BY_OPEN_PACKET` hit count for this rung (8 hits at both sizes, at input FIFO depth 2), not the rung itself.

### Mixed traffic (`+max_pkt_len=4 +pkt_gap_pct=20`)

Router (`make run PLUSARGS="+max_pkt_len=4 +pkt_gap_pct=20 +verilator+seed+N +verilator+rand+reset+2"`):

| Seed | Flits / packets (multi) | Matched | Hops | In-side gapped / stretched | Out-side gapped / stretched | `pkt_cg` | `flit_cg` |
|---|---|---|---|---|---|---|---|
| 1 | 129 / 51 (39) | 129/129 | n/a | 18 / 22 | 15 / 19 | 81.8% | 73.0% |
| 2 | 136 / 53 (40) | 136/136 | n/a | 15 / 19 | 8 / 23 | 78.8% | 73.0% |
| 3 | 129 / 52 (40) | 129/129 | n/a | 16 / 18 | 11 / 18 | 81.8% | 67.6% |

Mesh 2x2 (`make run-mesh PLUSARGS="+max_pkt_len=4 +pkt_gap_pct=20 +verilator+seed+N"`):

| Seed | Flits / Eject packets (multi) | Matched | Hops (= XY model) | Eject gapped / stretched | Link packets (multi), gapped | `pkt_cg` | `flit_cg` |
|---|---|---|---|---|---|---|---|
| 1 | 70 / 30 (20) | 70/70 | 93 | 6 / 11 | 40 (27), 10 | 83.3% | 85.7% |
| 2 | 66 / 30 (21) | 66/66 | 93 | 5 / 13 | 44 (30), 7 | 83.3% | 85.7% |
| 3 | 78 / 30 (22) | 78/78 | 105 | 5 / 14 | 40 (30), 9 | 83.3% | 85.7% |

Mesh 5x5:

| Seed | Flits / Eject packets (multi) | Matched | Hops (= XY model) | Eject gapped / stretched | `pkt_cg` | `flit_cg` |
|---|---|---|---|---|---|---|
| 1 | 242 / 102 (72) | 242/242 | 452 | 20 / 38 | 56.2% | 22.5% |
| 2 | 255 / 102 (79) | 255/255 | 464 | 20 / 39 | 52.1% | 21.9% |
| 3 | 259 / 102 (78) | 259/259 | 456 | 27 / 47 | 54.2% | 22.3% |

Hotspot ring + fill, mixed (`make run-mesh [MESH_X=5 MESH_Y=5] TEST=floonoc_mesh_hotspot_test PLUSARGS="+hs_mode=ring +hs_fill +max_pkt_len=4 +pkt_gap_pct=20"`):

| Size | Flits / packets (multi) | Matched | Hops | `[LAT]` per packet (head accept to last delivery) | Lock-cover hits |
|---|---|---|---|---|---|
| 2x2 | 18 / 9 (8) | 18/18 | 18 = XY | 1 hop: n=9, min 7, avg 43.7, max 53 | `C_BLOCKED` 5 |
| 5x5 | 104 / 49 (36) | 104/104 | 208 = XY | 2 hops: n=49, min 28, avg 76.2, max 128 | `C_BLOCKED` 332 |

The hotspot `[LAT]` is now per packet. With single-flit traffic it is the old per-flit number (see the
default hotspot row above).

### Lock covers and coverage, default vs mixed

Measured with `make run` / `make run-mesh` followed by `make cov` / `make cov-mesh` (`make cov` reads the last run's
coverage file). The mixed rows were run with the same commands and the plusargs above, seed 1 (router `+verilator+rand+reset+2`).
The mesh cov targets do not run the simulation: they report the coverage file of the last `run-mesh`.

| Measure | Router default | Router mixed | Mesh 2x2 default | Mesh 2x2 mixed | Mesh 5x5 default |
|---|---|---|---|---|---|
| Functional, `flit_cg` (headline) | 73.0% (52 flits) | 73.0% (129 flits) | 85.7% (30 flits) | 85.7% (70 flits) | 22.9% (102 flits) |
| Functional, pooled covergroups (`make cov`) | 73.0% (27/37) | 77.1% (54/70) | 88.9% (32/36) | 87.0% (47/54) | 31.0% (237/765) |
| Packet covergroup, `pkt_cg` | n/a (not instantiated, 52 single-flit pkts) | 81.8% (51 pkts, 39 multi) | n/a (single flit) | 83.3% (30 pkts, 20 multi) | n/a |
| Assertion covers (`make cov`) | 3/4 = 75% | 4/4 = 100% | 3/5 = 60% | 4/5 = 80% | 3/5 = 60% |
| Lock cover hits | `C_LOCK_STALL` 0 | `C_LOCK_STALL` 9 | `C_BLOCKED_BY_OPEN_PACKET` 0 | 1 | 0 |
| DUT line coverage (`make cov`) | 48.9% (44/90) | 48.9% (44/90) | 48.9% (44/90) | 48.9% (44/90) | not reported in this round |

Notes on the table:

- The router `C_LOCK_STALL` count is from the coverage file (the coverage record for `floonoc_router_sva.sv` line 90): 0 in the default
  run, 9 in the mixed seed 1 run. The router tests `floonoc_rung8_gap_lock_test`, `floonoc_rung9_contend_test` and `floonoc_rung11_backpressure_test` fail if it is 0 (see verification_plan).
- The mesh assertion headline dropped from the old 3/4 to 3/5 because `C_BLOCKED_BY_OPEN_PACKET` is now a fifth cover.
  Both headline numbers have `C_IN_BACKPRESSURE` at 0 by design (see the mesh assertion section above).
  The default 2x2 run hits `C_IN_HANDSHAKE`, `C_OUT_HANDSHAKE` and `C_OUT_BACKPRESSURE` only.
- The 2x2 `C_BLOCKED_BY_OPEN_PACKET` hits in the mixed smoke are 1 (seed 1), 0 (seed 2) and 1 (seed 3). Serial traffic rarely holds an input long enough. The directed rung 11 and the hotspot give the
  real witnesses (8 hits at both sizes in rung 11).
- Measured on the 5x5 default hotspot ring + fill run (`logs/coverage_mesh_5x5_floonoc_mesh_hotspot_test.dat`): the assertion covers read 4/5 (80%). The one at 0 is `C_BLOCKED_BY_OPEN_PACKET`, the lock cover.
- The 5x5 mixed smoke runs were not put through `make cov-mesh`; the 5x5 mixed numbers are the run-log numbers above.
- The router `pkt_cg` is built lazily, on the first packet longer than one flit (`tb/coverage/floonoc_pkt_cov.sv`), the same effect as the mesh's
  `cfg.max_pkt_len > 1` gate. A default single-flit run therefore no longer carries its 13 unreachable bins: the router default pooled figure
  moved from 57.1% (40/70) to 73.0% (27/37), now equal to `flit_cg`, and its log line reads "pkt_cg not instantiated". Earlier single-flit packets are
  replayed into the group on build, so the `len == 1` bins are not undercounted. Mixed runs are unchanged (81.8%, 54/70).
- `pkt_cg` and the functional totals are not comparable with each other: `make cov` pools every covergroup.

### Union coverage (`make cov-all`, `make cov-all-mesh`)

`make cov` / `make cov-mesh` report the LAST run only. `make cov-all` (router, needs `make build`) and `make cov-all-mesh` (size from
`MESH_X`/`MESH_Y`, needs `make build-mesh`) run a fixed set into their own files under `logs/cov_all/<bench>/` and merge them with
`verilator_coverage`: the ladder rungs plus three mixed multi-flit smoke runs (`+max_pkt_len=4 +pkt_gap_pct=20`, seeds 1 to 3; `SEEDS="..."`
overrides). The last-run files (`logs/coverage.dat`, `logs/coverage_mesh*.dat`) are not written, so one run can still be compared with the union.
The file set is rebuilt each time, the first failing run stops the script, and the previous headline is kept as `headline.prev.txt` and diffed.
(The mesh smoke run log `logs/run_mesh*.log` is overwritten by the cov-all runs, as by any `run-mesh`.)

| Bench | Runs | Functional (covergroups) | Assertion covers | DUT line |
|---|---|---|---|---|
| Router | 15 | 81.4% (57/70) | 4/4 = 100% | 48.9% (44/90) |
| Mesh 2x2 | 16 | 82.5% (52/63) | 5/5 = 100% | 48.9% (44/90) |

Measured 2026-11-17, Verilator 5.052. Both unions hit every assertion cover, including the two lock covers that the default run cannot reach.

## UVM features proven in this setup

| Feature | Status | Where |
|---|---|---|
| `uvm_config_db` | proven | `port_vif` set per port in `tb_top`, get in port driver/monitor |
| Virtual interfaces | proven | `virtual floonoc_port_if`, one per port, throughout the port agents |
| Phasing & objections | proven | `run_phase` raise/drop, clean shutdown via `run_test()` |
| Sequences/sequencer | proven | `floonoc_smoke_seq` (virtual sequence on `floonoc_router_vsequencer`) driving five port sequencers |
| TLM analysis ports | proven | port monitor `in_ap`/`out_ap` -> scoreboard imps + subscriber; driver `sent_ap` + `in_ap` -> stimulus checker |
| Constrained random | proven | `c_legal_route` implication constraints, 15 randomized items + the random rounds of the concurrent phase |
| SVA assertions | proven | 3 asserts + 3 covers execute (`--assert`); cover counts in coverage.dat (52/52/11) |
| Covergroups | proven (with workaround) | named bins + cross sample real transactions (52 at the default seed) |
| Factory/overrides | exercised implicitly | `type_id::create` everywhere; no override test yet |
| UVM DPI-C helpers (regex, command line, name check) | proven | `tb/dpi/uvm_dpi_nohdl.cc`; 0 UVM warnings |
| UVM RAL / HDL backdoor | out of scope / unavailable | `UVM_HDL_NO_DPI` |

## Unsupported constructs encountered

| # | Construct | Category | Error / warning | Workaround | Compromises project value? |
|---|---|---|---|---|---|
| 1 | Covergroup coverpoint referencing enclosing class member | local UVM scaffold | `COVERIGN ... ignoring covergroup` (tb/coverage/floonoc_cov.sv:21 in first draft) | `with function sample(...)` arguments | No — full covergroup function retained |
| 2 | fstcpp FST writer non-binary encoding path | tool (Verilator) | intermittent `FST_CHECK failed: enc == EncodingType::BINARY` / SIGTRAP at exit | `--x-initial 0 --x-assign 0` + bounded retry in `make waves`; upstream issue drafted (`docs/verilator_fst_issue.md`) | Minor — waves reliable via retry; sim correctness unaffected |
| 3 | UVM HDL backdoor (`uvm_hdl.c`) | upstream verification IP (UVM) | `#error "hdl vendor backend is missing"` (VCS/Questa/Xcelium only) | regex + command-line helpers compiled without it (`tb/dpi/uvm_dpi_nohdl.cc`), `+define+UVM_HDL_NO_DPI` | No — the bench does no backdoor access |
| 4 | `<lz4.h>` not found building `verilated_fst_c.cpp` | tool packaging (macOS/Homebrew) | fatal C++ compile error | explicit lz4 `-CFLAGS/-LDFLAGS` in run script | No |
| 5 | Width-style warnings in upstream RTL (rr_arb_tree assert, axi_pkg math, floo_router enum compare) | core DUT RTL + required dependency | `WIDTHTRUNC`/`WIDTHEXPAND`/`UNSIGNED` | per-file documented waivers (`config/verilator_waivers.vlt`) | No — semantically benign, each reviewed |

**Core FlooNoC DUT RTL: zero unsupported constructs.** Everything in the
router's elaboration closure (7 floo files + common_cells) compiles,
elaborates, simulates, and passes its own embedded SVA under Verilator
5.052 (and, before the 2026-09-09 bump, 5.050) without modification.

## Verdict

FlooNoC's router-level RTL **is usable as a DUT for a spec-driven UVM
project under Verilator 5.052**. The smoke milestone passes end-to-end,
and the checking path is proven non-vacuous by four negative self-tests
that each force a controlled failure. The only tool-level defect found
(KI-1) affects waveform writing, not simulation semantics; it is covered
by a measured automated retry plus a deterministic VCD fallback.
