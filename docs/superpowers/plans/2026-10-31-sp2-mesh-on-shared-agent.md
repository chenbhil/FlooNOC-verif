# SP2 — Mesh Bench on the Shared VIP — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Rebuild the mesh bench on SP1's shared VIP: `floo_tb_common_pkg` types, one `floonoc_port_agent` per router Eject port, the mesh item as a subclass of `floonoc_flit_item`, a monitor-fed scoreboard, passive-capable ports (`floonoc_mesh_env_cfg`), NM6, and a mesh ladder. Everything stays green on Verilator at 2x2 and 5x5.

**Architecture:** The mesh keeps its own non-UVM package (`floo_tb_mesh_pkg`: mesh size, router index <-> coordinates, topology, path model) on top of the bench-neutral `floo_tb_common_pkg`, which `config/dut_config_mesh.svh` now configures for the mesh. The mesh UVM package (`floonoc_mesh_tb_pkg`) imports `floonoc_vip_pkg`: the env builds N shared port agents (`ep_<r>`, `port_idx = r`), and a factory override swaps in `floonoc_mesh_port_driver`, which adds the shared Eject-ready control. Mesh code never reads router indices off item fields: `router_of()`, `id_in_mesh()` and `hops_between()` derive them from the wire IDs. Behavior-neutral steps are proven with an exact mesh trace diff; behavior changes use semantic gates.

**Tech Stack:** SystemVerilog, UVM 1800.2-2017-1.0, Verilator 5.052, make + `scripts/run_verilator.sh`.

**Spec:** `docs/superpowers/specs/2026-10-31-shared-vip-design.md` (Sections 3-6). **Verilator only**: no xezim steps (spec Section 4, xezim policy).

**Branch:** `refactor/sp2-mesh-shared-agent` off `main` `3e83ebf` (SP1 merged). It already exists and holds this plan. Work in the main checkout: the bench needs the gitignored `rtl_or_vendor/`, `build/` and `logs/baseline/`.

**Commit rule:** public repo. Commit messages carry NO `Claude-Session:` trailer and no claude.ai links.

**Before every make / script command:**
```bash
export UVM_HOME=/Users/chenbh/verification/uvm/1800.2-2017-1.0
cd /Users/chenbh/verification/FlooNOC-verif
unset MESH_X MESH_Y MESH_IN_FIFO_DEPTH MESH_OUT_FIFO_DEPTH   # 2x2 unless a step says otherwise
```

**Log-summary helper** (used by several gates). It keeps only the scoreboard, latency and coverage report lines, without the UVM prefix:
```bash
msum() { grep -E 'uvm_test_top.*\[(SB|LAT|COV)\]' "$1" | sed -E 's/.*\[(SB|LAT|COV)\]/[\1]/'; }
```

**The router bench must stay green.** Only Task 2 touches shared code (VIP), and its gate is the router trace gate plus both SP1 ladders.

---

## Deviations from the spec (decided while planning)

1. **No `rand_mode(0)` on base coordinates.** In SP1's base item, `src_id`/`dst_id` are not `rand` (only `payload` is), so there is nothing to switch off. The mesh item randomizes `src_router`/`dst_router`, and `prepare()` (called by `post_randomize()` and by the driver) derives the wire fields, exactly like the router item.
2. **Port labels.** In the mesh `port_idx` is a router index, so the VIP's `dir_name(port_idx)` labels would print "North" for router 0. The monitor gets an optional `port_name` config (default `dir_name(port_idx)`, so the router bench is unchanged). The base item carries the observed port's label and prints only the observed side.
3. **`hdr_malformed` is not re-added to any item.** The mesh scoreboard checks `id_in_mesh()` on both IDs before indexing (input and output side); coverage and the hotspot monitor skip out-of-mesh IDs. This is the "mesh-side out-of-mesh check" the hand-off table asked for.
4. **Mesh item unit checks live in the mesh ladder (rung 1), not the unit ladder.** `tb_top_unit` is built with the router config; the mesh item needs `floo_tb_mesh_pkg`.
5. **Ready control by subclass.** `floonoc_mesh_port_driver` overrides SP1's `ready_now()` hook. The mesh env installs it with an instance factory override (`ep_*.drv`). The spec's "no factory overrides" pitfall is about items, not drivers.
6. **Package names follow the spec:** `floo_tb_mesh_pkg` replaces `floo_tb_mesh_types_pkg`, and `floonoc_mesh_tb_pkg` replaces `floonoc_mesh_uvm_pkg`. `floonoc_mesh_send_seq` is replaced by the VIP's `floonoc_port_send_seq`.
7. **Exact flit count in the mesh smoke test.** The mesh smoke sequence is deterministic in count (`NumLinks + 7 + num_random`), so the test checks `n_sent` for equality. This carries SP1's floor check over to the mesh, and it also sets `exp_matched`.
8. **`run-neg-mesh` takes an optional second regex** (like the router's `run-neg`), so NM6 can assert that the scoreboard stayed blind.
9. **Hotspot runs print stimulus-checker idle warnings** for active routers that send nothing. That's expected (the router ladder already prints them); acceptance counts UVM_ERROR/UVM_FATAL, not these warnings.

---

## File structure

| File | Status | Responsibility |
|---|---|---|
| `config/dut_config_mesh.svh` | modify (T1) | Also defines the bench-neutral `FLOO_VERIF_*` names from the `FLOO_VERIF_MESH_*` inputs |
| `tb/pkg/floo_tb_common_pkg.sv` | modify (T1) | Header comment only (both benches configure it) |
| `tb/pkg/floo_tb_mesh_types_pkg.sv` → `tb/pkg/floo_tb_mesh_pkg.sv` | rename + rewrite (T1) | Mesh size, topology, path model, ID helpers; no types |
| `tb/interfaces/floonoc_mesh_if.sv`, `floonoc_mesh_link_if.sv`, `tb/top/floonoc_mesh_dut.sv`, `tb/top/lint_wrapper_mesh.sv`, `tb/assertions/floonoc_mesh_router_sva.sv` | modify (T1) | Import common + mesh packages |
| `tb/vip/floonoc_flit_item.sv`, `tb/vip/floonoc_port_monitor.sv` | modify (T2) | Port label (`port_name`) |
| `tb/tests/floonoc_unit_tests.sv` | modify (T2) | Copy rung also checks `port_name` |
| `tb/sequences/floonoc_mesh_flit_item.sv` | rewrite (T3) | Subclass of `floonoc_flit_item` |
| `tb/agents/floonoc_mesh_port_driver.sv` | create (T3) | Shared driver + `floonoc_mesh_ready_ctrl` |
| `tb/agents/floonoc_mesh_agent.sv`, `floonoc_mesh_driver.sv`, `floonoc_mesh_monitor.sv`, `tb/sequences/floonoc_mesh_send_seq.sv` | delete (T3) | Replaced by VIP classes |
| `tb/pkg/floonoc_mesh_uvm_pkg.sv` → `tb/pkg/floonoc_mesh_tb_pkg.sv` | rename + rewrite (T3) | Imports `floonoc_vip_pkg` |
| `tb/top/tb_top_mesh.sv` | modify (T3, T5) | `pif[NumRouters]` port interfaces; `rif` read-only tap; `+ep0_stub` (T5) |
| `tb/env/floonoc_mesh_env.sv`, `floonoc_mesh_scoreboard.sv`, `tb/coverage/floonoc_mesh_cov.sv`, `tb/agents/floonoc_mesh_hotspot_monitor.sv`, `tb/sequences/floonoc_mesh_vsequencer.sv`, `floonoc_mesh_smoke_seq.sv`, `floonoc_mesh_hotspot_seq.sv`, `tb/tests/floonoc_mesh_negative_tests.sv` | modify (T3, T4) | Shared agents, base-item consumers, knobs |
| `tb/env/floonoc_mesh_env_cfg.sv` | create (T4) | Per-port active/passive, `check_src_id`, `has_link_mon`, `has_vsqr` |
| `tb/tests/floonoc_mesh_smoke_test.sv` | modify (T4) | `exp_matched`, exact sequence count |
| `tb/tests/floonoc_mesh_trace_test.sv` | create (T0) | Deterministic mesh trace |
| `tb/tests/floonoc_mesh_passive_test.sv` | create (T5) | `ep_0` passive, stub-driven |
| `tb/tests/floonoc_mesh_ladder_tests.sv` | create (T6) | Mesh ladder rungs 1-5 |
| `scripts/trace_gate.sh` | modify (T0) | `router` or `mesh` |
| `scripts/run_verilator.sh` | modify (T1, T3, T4, T6) | Source lists, `run-neg-mesh` 2nd regex, `run-mesh-test` |
| `scripts/run_ladder.sh`, `Makefile` | modify (T4-T6) | NM6, `run-passive-mesh`, `ladder-mesh` |
| `docs/*`, spec, `README.md` | modify (T7) | Paths, rows, numbers, deviations |

---

### Task 0: Mesh trace gate + baselines (on the CURRENT mesh bench)

Proves later restructures exactly: a deterministic mesh test (directed phases only, every Eject output always ready) whose per-flit trace must stay byte-identical.

**Files:**
- Modify: `tb/env/floonoc_mesh_scoreboard.sv` (trace knob), `tb/pkg/floonoc_mesh_uvm_pkg.sv` (include), `scripts/trace_gate.sh`
- Create: `tb/tests/floonoc_mesh_trace_test.sv`

- [ ] **Step 1: Confirm the branch**

Run: `git branch --show-current && git log --oneline -1`
Expected: `refactor/sp2-mesh-shared-agent`, and the head commit is this plan's commit (on top of `3e83ebf`).

- [ ] **Step 2: Add the trace knob to the scoreboard**

In `tb/env/floonoc_mesh_scoreboard.sv`, after the line `int corrupt_hop_idx     = -1;` add:

```systemverilog

  // Trace gate (floonoc_mesh_trace_test only): one [TRACE] line per matched
  // flit, integers only, so the text survives the item-class change in SP2.
  bit trace_en = 1'b0;
```

In `build_phase`, after the `corrupt_hop_idx` get, add:

```systemverilog
    void'(uvm_config_db#(bit)::get(this, "", "trace_en", trace_en));
```

In `write_mesh_out`, replace

```systemverilog
    n_matched++;
    record_latency(exp, t);
```

with

```systemverilog
    n_matched++;
    if (trace_en) begin
      `uvm_info("TRACE", $sformatf("t=%0t src=R%0d dst=R%0d out=R%0d acc=%0t payload=0x%016h",
                t.obs_time, t.src_router, t.dst_router, t.out_router, exp.accept_time, t.payload), UVM_LOW)
    end
    record_latency(exp, t);
```

- [ ] **Step 3: Create `tb/tests/floonoc_mesh_trace_test.sv`**

```systemverilog
// -----------------------------------------------------------------------------
// Mesh trace gate test: the smoke sequence's directed phases only (no random
// phase), every Eject output ready every cycle, and a [TRACE] line per
// matched flit (delivery time, src, dst, exit router, accept time, payload).
// Deterministic by construction, so `scripts/trace_gate.sh check mesh` can
// diff it exactly against logs/baseline/mesh_trace.txt to prove a refactor
// changed nothing.
// -----------------------------------------------------------------------------
class floonoc_mesh_trace_test extends floonoc_mesh_smoke_test;

  `uvm_component_utils(floonoc_mesh_trace_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    uvm_config_db#(bit)::set(this, "env.sb", "trace_en", 1'b1);
    uvm_config_db#(int)::set(this, "env.agent.drv_*", "ready_pct", 100);
  endfunction

  virtual task run_stimulus();
    floonoc_mesh_smoke_seq seq;
    seq = floonoc_mesh_smoke_seq::type_id::create("seq");
    seq.num_random = 0;
    seq.start(env.vsqr);
  endtask

endclass : floonoc_mesh_trace_test
```

In `tb/pkg/floonoc_mesh_uvm_pkg.sv`, after `` `include "floonoc_mesh_negative_tests.sv" `` add `` `include "floonoc_mesh_trace_test.sv" ``.

- [ ] **Step 4: Generalize `scripts/trace_gate.sh`**

Replace the whole file with:

```bash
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
```

- [ ] **Step 5: Build the mesh and record the mesh trace baseline**

Run: `make build-mesh && grep -c '%Warning' logs/build_mesh.log; ./scripts/trace_gate.sh record mesh && ./scripts/trace_gate.sh check mesh`
Expected:
- The warning count prints (note it; later builds must not exceed it).
- `[trace_gate] mesh: recorded 15 trace lines`: 8 links + 4 diagonal + 3 burst at 2x2.
- `mesh: IDENTICAL (15 lines)`, which proves the test is deterministic.
- `cat logs/baseline/mesh_trace_sb.txt` shows `accepted=15 delivered=15 matched=15 mismatched=0 pending=0` and a `hops checked=` line.

- [ ] **Step 6: The router gate still works with the new script**

Run: `make build && ./scripts/trace_gate.sh check`
Expected: `[trace_gate] router: IDENTICAL (10 lines)`.

- [ ] **Step 7: Smoke baselines (2x2 and 5x5)**

Run:
```bash
make run-mesh && cp logs/run_mesh.log logs/baseline/mesh_smoke_sp2.log
diff <(msum logs/baseline/mesh_smoke.log) <(msum logs/baseline/mesh_smoke_sp2.log) && echo SAME-AS-PRE-SP1
make run-negative-mesh
make build-mesh MESH_X=5 MESH_Y=5 && make run-mesh MESH_X=5 MESH_Y=5 && cp logs/run_mesh_5x5.log logs/baseline/mesh5_smoke_sp2.log
make run-mesh MESH_X=5 MESH_Y=5 TEST=floonoc_mesh_hotspot_test PLUSARGS="+hs_mode=ring +hs_fill" \
  && cp logs/run_floonoc_mesh_hotspot_test_5x5.log logs/baseline/mesh5_hotspot_ring_fill_sp2.log
```
Expected:
- `SAME-AS-PRE-SP1` (the trace knob defaults off).
- `all 5 fault injections were caught`.
- 5x5 smoke `accepted=102 delivered=102 matched=102`, `hops checked=188 (XY model predicts 188)`.
- Hotspot `TEST PASSED`, `matched=104`, and a `[LAT]` line with `max=115`.

- [ ] **Step 8: Commit**

```bash
git add tb/env/floonoc_mesh_scoreboard.sv tb/tests/floonoc_mesh_trace_test.sv tb/pkg/floonoc_mesh_uvm_pkg.sv scripts/trace_gate.sh
git commit -m "test(mesh): deterministic mesh trace test and exact-diff gate

trace_gate.sh takes router|mesh. floonoc_mesh_trace_test runs the smoke
sequence's directed phases with every Eject output ready; the scoreboard
prints one [TRACE] line per matched flit. Baselines in logs/baseline/."
```

---

### Task 1: Mesh on `floo_tb_common_pkg` + `floo_tb_mesh_pkg` (behavior-neutral)

Only types and helpers move. Gate: mesh trace IDENTICAL and 2x2 smoke summary identical to `mesh_smoke_sp2.log`.

**Files:**
- Modify: `config/dut_config_mesh.svh`, `tb/pkg/floo_tb_common_pkg.sv` (comment), `tb/interfaces/floonoc_mesh_if.sv`, `tb/interfaces/floonoc_mesh_link_if.sv`, `tb/top/floonoc_mesh_dut.sv`, `tb/top/lint_wrapper_mesh.sv`, `tb/assertions/floonoc_mesh_router_sva.sv`, `tb/top/tb_top_mesh.sv`, `tb/pkg/floonoc_mesh_uvm_pkg.sv`, `tb/env/floonoc_mesh_scoreboard.sv`, `scripts/run_verilator.sh`
- Rename: `tb/pkg/floo_tb_mesh_types_pkg.sv` → `tb/pkg/floo_tb_mesh_pkg.sv`

- [ ] **Step 1: Map the common names in `config/dut_config_mesh.svh`**

Replace the comment block that starts `// Every macro below is deliberately in the FLOO_VERIF_MESH_* namespace.` and ends `// impossible instead of merely unlikely.` with:

```systemverilog
// Two layers of names. The FLOO_VERIF_MESH_* macros below are this bench's
// INPUTS: they size the mesh, and +define+ overrides (MESH_X/MESH_Y in
// scripts/run_verilator.sh) set them. At the end of this file they are mapped
// onto the bench-neutral names (FLOO_VERIF_NUM_PORTS, _FLIT_DATA_W, _X_BITS,
// _Y_BITS, _PORT_ID_BITS) that floo_tb_common_pkg reads; config/dut_config.svh
// defines the same neutral names for the router bench. The two benches never
// share a compile (separate source lists in scripts/run_verilator.sh). If both
// headers ever met in one compile, the duplicate neutral names would be a macro
// redefinition, reported by the compiler, not a silent mix.
```

Right before the final `` `endif // FLOO_VERIF_DUT_CONFIG_MESH_SVH_ `` add:

```systemverilog
// Bench-neutral names read by floo_tb_common_pkg (see the note at the top).
`define FLOO_VERIF_NUM_PORTS    `FLOO_VERIF_MESH_NUM_PORTS
`define FLOO_VERIF_FLIT_DATA_W  `FLOO_VERIF_MESH_FLIT_DATA_W
`define FLOO_VERIF_X_BITS       `FLOO_VERIF_MESH_X_BITS
`define FLOO_VERIF_Y_BITS       `FLOO_VERIF_MESH_Y_BITS
`define FLOO_VERIF_PORT_ID_BITS `FLOO_VERIF_MESH_PORT_ID_BITS

```

- [ ] **Step 2: Common package comment**

In `tb/pkg/floo_tb_common_pkg.sv`, replace `before this file is compiled (the router bench lists config/dut_config.svh` and the line after it, which continues `first in its source list).`, with:

```systemverilog
// before this file is compiled: each bench lists its own config header first
// (config/dut_config.svh for the router, config/dut_config_mesh.svh for the
// mesh).
```
(Keep the sentence that follows, "The benches never share a compile ...", unchanged.)

- [ ] **Step 3: Rename and rewrite the mesh package**

Run: `git mv tb/pkg/floo_tb_mesh_types_pkg.sv tb/pkg/floo_tb_mesh_pkg.sv`

Replace the whole file with:

```systemverilog
// -----------------------------------------------------------------------------
// Mesh-only (non-UVM) constants and helpers: mesh size, router index <->
// coordinates, topology (neighbors, links), the multi-hop path model and the
// ID helpers mesh code uses instead of stored router indices.
//
// Everything bench-neutral (flit/header/ID types, NumPorts, xy_out_port,
// dir_name) lives in floo_tb_common_pkg, which config/dut_config_mesh.svh
// configures for the mesh (it is first in the mesh source list). Import both.
// -----------------------------------------------------------------------------
`include "dut_config_mesh.svh"

package floo_tb_mesh_pkg;

  import floo_pkg::*;
  import floo_tb_common_pkg::*;

  localparam int unsigned MeshX        = `FLOO_VERIF_MESH_X;
  localparam int unsigned MeshY        = `FLOO_VERIF_MESH_Y;
  localparam int unsigned NumRouters   = MeshX * MeshY;
  localparam int unsigned InFifoDepth  = `FLOO_VERIF_MESH_IN_FIFO_DEPTH;
  localparam int unsigned OutFifoDepth = `FLOO_VERIF_MESH_OUT_FIFO_DEPTH;

  // Longest possible route under dimension-order XY routing: (MeshX-1) X hops
  // plus (MeshY-1) Y hops. Drain budget and hop-count coverage bins.
  localparam int unsigned MeshDiameter = MeshX + MeshY - 2;

  // Elaboration-time guard: the coordinate widths must represent the mesh.
  // config/dut_config_mesh.svh DERIVES FLOO_VERIF_MESH_X_BITS/_Y_BITS by
  // default but still lets them be overridden independently of MESH_X/MESH_Y,
  // and a too-narrow width silently truncates every coordinate (measured:
  // MeshX=3 with X_BITS=1 sends routers 2 and 5 to the wrong destination).
  // $error inside a constant function called from a localparam initializer
  // fails Verilator at elaboration, under --lint-only and a full build alike.
  // A package cannot hold an initial block, and a run-time check would only
  // fire after lint had passed.
  function automatic bit mesh_coord_width_guard();
    if (!((2 ** `FLOO_VERIF_X_BITS) >= MeshX)) begin
      $error("floo_tb_mesh_pkg: FLOO_VERIF_X_BITS=%0d cannot represent MeshX=%0d (2**X_BITS=%0d < MeshX)",
             `FLOO_VERIF_X_BITS, MeshX, 2 ** `FLOO_VERIF_X_BITS);
    end
    if (!((2 ** `FLOO_VERIF_Y_BITS) >= MeshY)) begin
      $error("floo_tb_mesh_pkg: FLOO_VERIF_Y_BITS=%0d cannot represent MeshY=%0d (2**Y_BITS=%0d < MeshY)",
             `FLOO_VERIF_Y_BITS, MeshY, 2 ** `FLOO_VERIF_Y_BITS);
    end
    return 1'b0;
  endfunction

  localparam bit MeshCoordWidthGuard = mesh_coord_width_guard();

  // Router index <-> (x,y). Row-major: router r sits at (r % MeshX, r / MeshX).
  // Matches the instantiation order in floonoc_mesh_dut.
  function automatic int unsigned router_x(int unsigned r);
    return r % MeshX;
  endfunction

  function automatic int unsigned router_y(int unsigned r);
    return r / MeshX;
  endfunction

  function automatic int unsigned router_idx(int unsigned x, int unsigned y);
    return y * MeshX + x;
  endfunction

  // ---- ID helpers: router indices are FUNCTIONS of the wire IDs -----------
  // Port agents' monitors build base floonoc_flit_items; mesh code derives
  // router indices from src_id/dst_id with these, never from item fields.

  // The node ID of router r's Eject endpoint (port_id 0).
  function automatic xy_id_t router_id(int unsigned r);
    xy_id_t id;
    id.x       = x_bits_t'(router_x(r));
    id.y       = y_bits_t'(router_y(r));
    id.port_id = '0;
    return id;
  endfunction

  // Router index named by an ID. Only meaningful when id_in_mesh(id).
  function automatic int unsigned router_of(xy_id_t id);
    return router_idx(32'(id.x), 32'(id.y));
  endfunction

  // Whether an ID names an endpoint of this mesh. The check is on the
  // COORDINATES, not on the composed index: at a non-power-of-two mesh some
  // out-of-range (x,y) patterns compose back into [0, NumRouters) (3x3 with
  // 2-bit coordinates: (3,0) -> 3, (3,1) -> 6). port_id must be 0: there is
  // one endpoint per router (Eject + port_id would select a port that does
  // not exist).
  function automatic bit id_in_mesh(xy_id_t id);
    return 32'(id.x) < MeshX && 32'(id.y) < MeshY && id.port_id == '0;
  endfunction

  // ---- Topology -------------------------------------------------------------
  // North/South and East/West are opposite ends of the same physical link
  // (floo_pkg.sv: North=0, East=1, South=2, West=3).
  function automatic route_direction_e opposite_dir(route_direction_e d);
    case (d)
      North: return South;
      South: return North;
      East:  return West;
      West:  return East;
      default: return Eject; // unreachable for N/E/S/W callers
    endcase
  endfunction

  function automatic bit has_neighbor(int unsigned r, route_direction_e dir);
    int unsigned x, y;
    x = router_x(r);
    y = router_y(r);
    case (dir)
      North: return y + 1 < MeshY;
      South: return y > 0;
      East:  return x + 1 < MeshX;
      West:  return x > 0;
      default: return 1'b0; // Eject has no mesh neighbor
    endcase
  endfunction

  // Caller must check has_neighbor(r, dir) first.
  function automatic int unsigned neighbor_idx(int unsigned r, route_direction_e dir);
    int unsigned x, y;
    x = router_x(r);
    y = router_y(r);
    case (dir)
      North: return router_idx(x, y + 1);
      South: return router_idx(x, y - 1);
      East:  return router_idx(x + 1, y);
      West:  return router_idx(x - 1, y);
      default: return r; // unreachable for N/E/S/W callers
    endcase
  endfunction

  // Directed router-to-router links: every (router, N/E/S/W) pair that has a
  // neighbor (8 at 2x2: 2*(MeshX-1)*MeshY + 2*MeshX*(MeshY-1)).
  function automatic int unsigned num_links();
    int unsigned n = 0;
    for (int unsigned r = 0; r < NumRouters; r++) begin
      for (int unsigned d = 0; d < 4; d++) begin
        if (has_neighbor(r, route_direction_e'(d))) n++;
      end
    end
    return n;
  endfunction

  localparam int unsigned NumLinks = num_links();

  // Dense index in [0, NumLinks) of the link leaving router r toward `dir`, in
  // (router, direction) row-major order. Caller must check has_neighbor first.
  function automatic int unsigned link_index(int unsigned r, route_direction_e dir);
    int unsigned n = 0;
    for (int unsigned rr = 0; rr < NumRouters; rr++) begin
      for (int unsigned d = 0; d < 4; d++) begin
        if (rr == r && d == 32'(dir)) return n;
        if (has_neighbor(rr, route_direction_e'(d))) n++;
      end
    end
    return n;
  endfunction

  // ---- Path model -----------------------------------------------------------
  // Ordered router indices a flit entering at (src_x, src_y) for `dst`
  // traverses, ending at the ejecting router. One hop at a time through the
  // shared XY model floo_tb_common_pkg::xy_out_port. Terminates for any finite
  // destination (each step moves one coordinate toward dst).
  function automatic void exp_path(
      input  int unsigned src_x, input int unsigned src_y, input xy_id_t dst,
      output int unsigned path[$]);
    int unsigned cx, cy;
    route_direction_e dir;
    cx = src_x;
    cy = src_y;
    path.delete();
    path.push_back(router_idx(cx, cy));
    forever begin
      dir = xy_out_port(cx, cy, dst);
      if (dir == Eject) return;
      case (dir)
        North: cy++;
        South: cy--;
        East:  cx++;
        West:  cx--;
        default: ; // unreachable
      endcase
      path.push_back(router_idx(cx, cy));
    end
  endfunction

  // Router-to-router links a flit from `src` to `dst` crosses (path size - 1).
  function automatic int unsigned hops_between(xy_id_t src, xy_id_t dst);
    int unsigned path[$];
    exp_path(32'(src.x), 32'(src.y), dst, path);
    return path.size() - 1;
  endfunction

endpackage : floo_tb_mesh_pkg
```

- [ ] **Step 4: Switch every importer**

Run:
```bash
perl -0pi -e 's/^([ \t]*)import floo_tb_mesh_types_pkg::\*;/$1import floo_tb_common_pkg::*;\n$1import floo_tb_mesh_pkg::*;/mg' \
  tb/interfaces/floonoc_mesh_if.sv tb/interfaces/floonoc_mesh_link_if.sv tb/top/floonoc_mesh_dut.sv \
  tb/top/lint_wrapper_mesh.sv tb/assertions/floonoc_mesh_router_sva.sv tb/top/tb_top_mesh.sv tb/pkg/floonoc_mesh_uvm_pkg.sv
grep -rn 'floo_tb_mesh_types_pkg' tb config scripts
```
Expected: the grep prints only comment lines (in `floonoc_mesh_dut.sv`, `tb_top_mesh.sv`, `floonoc_mesh_uvm_pkg.sv`, `floonoc_mesh_flit_item.sv` and similar). Edit each remaining comment to say `floo_tb_mesh_pkg`, or `floo_tb_common_pkg` where it talks about types. Then rerun the grep; expected: no output.

In `tb/env/floonoc_mesh_scoreboard.sv`, replace `exp_out_port_at(router_x(h.router), router_y(h.router), h.dst_id)` with `xy_out_port(router_x(h.router), router_y(h.router), h.dst_id)`, and in the header comment replace `exp_out_port_at(router x, router y, hdr.dst_id) predicts.` with `xy_out_port(router x, router y, hdr.dst_id) predicts.`. In the comments of `tb/sequences/floonoc_mesh_flit_item.sv` and `tb/sequences/floonoc_mesh_hop_item.sv`, replace `exp_out_port_at` with `xy_out_port`.

Run: `grep -rn 'exp_out_port_at' tb` — Expected: no output.

- [ ] **Step 5: Mesh source lists** (`scripts/run_verilator.sh`)

In `TB_MESH_SOURCES`, replace the line `  tb/pkg/floo_tb_mesh_types_pkg.sv` with:
```bash
  config/dut_config_mesh.svh
  tb/pkg/floo_tb_common_pkg.sv
  tb/pkg/floo_tb_mesh_pkg.sv
```
In the `lint-mesh)` and `lint-mesh-uvm)` commands, replace `        tb/pkg/floo_tb_mesh_types_pkg.sv \` with:
```bash
        config/dut_config_mesh.svh \
        tb/pkg/floo_tb_common_pkg.sv \
        tb/pkg/floo_tb_mesh_pkg.sv \
```

- [ ] **Step 6: Lint and build**

Run: `make lint-mesh && make lint-mesh-uvm && make build-mesh && grep -c '%Warning' logs/build_mesh.log`
Expected: both lints PASS, the build completes, and the warning count equals Task 0's.

- [ ] **Step 7: Exact gates**

Run:
```bash
./scripts/trace_gate.sh check mesh
make run-mesh && diff <(msum logs/baseline/mesh_smoke_sp2.log) <(msum logs/run_mesh.log) && echo SMOKE-IDENTICAL
make run-negative-mesh
```
Expected: `mesh: IDENTICAL (15 lines)`, `SMOKE-IDENTICAL`, and `all 5 fault injections were caught`. A diff here means the package split changed behavior: stop and report it, and don't adjust a baseline.

- [ ] **Step 8: 5x5 still builds** (the width guard and the derived macros at 3 bits)

Run: `make build-mesh MESH_X=5 MESH_Y=5 && make run-mesh MESH_X=5 MESH_Y=5 && diff <(msum logs/baseline/mesh5_smoke_sp2.log) <(msum logs/run_mesh_5x5.log) && echo 5x5-IDENTICAL`
Expected: `5x5-IDENTICAL`.

- [ ] **Step 9: Commit**

```bash
git add -A config/dut_config_mesh.svh tb/pkg tb/interfaces tb/top tb/assertions tb/env/floonoc_mesh_scoreboard.sv \
  tb/sequences/floonoc_mesh_flit_item.sv tb/sequences/floonoc_mesh_hop_item.sv scripts/run_verilator.sh
git commit -m "refactor(mesh): floo_tb_common_pkg + floo_tb_mesh_pkg replace the mesh types package

dut_config_mesh.svh maps the FLOO_VERIF_MESH_* inputs onto the neutral
FLOO_VERIF_* names the common package reads. floo_tb_mesh_pkg keeps only the
mesh size, topology and path model (now on xy_out_port) and adds router_id,
router_of, id_in_mesh and hops_between. Mesh trace and 2x2/5x5 smoke
summaries identical."
```

---

### Task 2: VIP port labels (router-neutral)

Settles hand-off row "VIP messages name the port by direction". The router bench must not change.

**Files:**
- Modify: `tb/vip/floonoc_flit_item.sv`, `tb/vip/floonoc_port_monitor.sv`, `tb/tests/floonoc_unit_tests.sv`

- [ ] **Step 1: Unit rung 2 checks the new field (fails to compile until Step 2)**

In `tb/tests/floonoc_unit_tests.sv`, `floonoc_unit_item_copy_test::checks`, replace

```systemverilog
    a.accept_time = 120; a.obs_time = 170;
```
with
```systemverilog
    a.accept_time = 120; a.obs_time = 170; a.port_name = "R7";
```
and after the line `check(ac.accept_time == 120 && ac.obs_time == 170, "base clone keeps timestamps");` add:
```systemverilog
    check(ac.port_name == "R7", "base clone keeps the observed port's label");
```

- [ ] **Step 2: Base item** (`tb/vip/floonoc_flit_item.sv`)

In the header comment, after the `out_port ... output-side observation: the port it left on` line, add:
```systemverilog
//   port_name                   label of the observed port, set by the
//                               monitor ("" = use dir_name(); the mesh sets
//                               "R<r>" because its port index is a router)
```
After `realtime     obs_time;      // output handshake edge` add:
```systemverilog
  string       port_name;     // observed port's label ("" = dir_name)
```
In `do_copy`, after `obs_time      = rhs_.obs_time;` add `    port_name     = rhs_.port_name;`.

Replace `from_flit` and `convert2string` with:

```systemverilog
  // Decode an observed flit. `port` is the physical port it was seen on,
  // `name` its label (the monitor's "port_name").
  function void from_flit(flit_t f, int unsigned port, bit is_output, bit bp, string name = "");
    src_id        = f.hdr.src_id;
    dst_id        = f.hdr.dst_id;
    payload       = f.payload;
    backpressured = bp;
    is_output_obs = is_output;
    port_name     = name;
    if (is_output) out_port = port;
    else           in_port  = port;
  endfunction

  protected function string port_label(int unsigned p);
    return (port_name != "") ? port_name : dir_name(p);
  endfunction

  // Prints only the side this item describes: an output observation never
  // filled in_port, so printing it would name a port the flit was not seen on.
  virtual function string convert2string();
    string side;
    if (is_output_obs) side = $sformatf("out=%0d(%s)", out_port, port_label(out_port));
    else               side = $sformatf("in=%0d(%s)", in_port, port_label(in_port));
    return $sformatf("%s src_id=(%0d,%0d,%0d) dst=(%0d,%0d) payload=0x%016h%s",
                     side, src_id.x, src_id.y, src_id.port_id, dst_id.x, dst_id.y,
                     payload, backpressured ? string'(" [bp]") : string'(""));
  endfunction
```

- [ ] **Step 3: Monitor** (`tb/vip/floonoc_port_monitor.sv`)

Header comment, after the `check_src_id` sentence, add:
```systemverilog
// "port_name" (string, optional) labels this port in messages and on the items
// it publishes; default dir_name(port_idx). The mesh sets "R<r>".
```
After `xy_id_t                 exp_src_id;` add `  string                  port_name;`.
In `build_phase`, after the `port_idx` get block, add:
```systemverilog
    if (!uvm_config_db#(string)::get(this, "", "port_name", port_name)) port_name = dir_name(port_idx);
```
Replace both occurrences of `port_idx, dir_name(port_idx)` (the `MON_HDR` and `MON` messages) with `port_idx, port_name`. Replace the two `from_flit` calls:
```systemverilog
        item.from_flit(f, port_idx, /*is_output*/ 1'b0, in_bp, port_name);
```
```systemverilog
        item.from_flit(vif.data_out, port_idx, /*is_output*/ 1'b1, out_bp, port_name);
```

- [ ] **Step 4: Unit ladder**

Run: `grep -n 'convert2string' tb/tests/floonoc_unit_tests.sv; make ladder-unit`
Expected:
- The grep finds no check that compares `convert2string()` text. If it finds one, update its expected string to the new format before running.
- `[ladder] unit: all 8 rungs PASS`.

- [ ] **Step 5: Router bench unchanged**

Run: `make build && ./scripts/trace_gate.sh check && make ladder-router`
Expected: `router: IDENTICAL (10 lines)`, `[ladder] router: all 7 rungs PASS`, and `all 4 fault injections were caught`.

- [ ] **Step 6: Commit**

```bash
git add tb/vip/floonoc_flit_item.sv tb/vip/floonoc_port_monitor.sv tb/tests/floonoc_unit_tests.sv
git commit -m "feat(vip): per-port label in monitor messages and observed items

Optional config_db port_name (default dir_name(port_idx)) so the mesh can
label ports by router. convert2string prints only the observed side.
Router trace gate identical; unit and router ladders pass."
```

---

### Task 3: Mesh bench on the shared port agents (exact trace gate)

The structural change. Intermediate states don't compile, so build only at Step 14. The scoreboard is fed from the monitors from the start (the VIP agent already has the stimulus checker). Gates:
- **Exact:** the mesh trace, same flits at the same times with the same accept stamps.
- **Semantic:** the random smoke. Its random stream may change (new component names and process order), so `[LAT]`/`[COV]` may differ.

**Files:**
- Create: `tb/agents/floonoc_mesh_port_driver.sv`
- Rewrite: `tb/sequences/floonoc_mesh_flit_item.sv`, `tb/env/floonoc_mesh_env.sv`, `tb/sequences/floonoc_mesh_vsequencer.sv`
- Rename + rewrite: `tb/pkg/floonoc_mesh_uvm_pkg.sv` → `tb/pkg/floonoc_mesh_tb_pkg.sv`
- Delete: `tb/agents/floonoc_mesh_agent.sv`, `tb/agents/floonoc_mesh_driver.sv`, `tb/agents/floonoc_mesh_monitor.sv`, `tb/sequences/floonoc_mesh_send_seq.sv`
- Modify: `tb/top/tb_top_mesh.sv`, `tb/env/floonoc_mesh_scoreboard.sv`, `tb/coverage/floonoc_mesh_cov.sv`, `tb/agents/floonoc_mesh_hotspot_monitor.sv`, `tb/sequences/floonoc_mesh_smoke_seq.sv`, `tb/sequences/floonoc_mesh_hotspot_seq.sv`, `tb/tests/floonoc_mesh_negative_tests.sv`, `tb/tests/floonoc_mesh_trace_test.sv`, `scripts/run_verilator.sh`, `Makefile` (comment)

- [ ] **Step 1: Rewrite `tb/sequences/floonoc_mesh_flit_item.sv`**

```systemverilog
// -----------------------------------------------------------------------------
// Mesh stimulus item: one single-flit packet (hdr.last = 1, docs/assumptions.md
// A2) injected at router src_router's Eject port for router dst_router.
//
// Extends the shared wire-level floonoc_flit_item. The stimulus fields are
// router INDICES (the constraint stays solver-trivial: no % or / in the
// solver). prepare() derives the wire fields from them: src_id/dst_id = the
// routers' node IDs (port_id 0) and in_port = src_router, because in the mesh
// a port agent's port_idx IS its router index. The driver calls prepare()
// before encoding; post_randomize() calls it too.
//
// Observed items are BASE items built by the port monitors. Mesh code never
// reads router indices off item fields: it derives them from the wire IDs
// (floo_tb_mesh_pkg::router_of / id_in_mesh / hops_between), so an observed
// item never needs a $cast (spec Section 6).
//
// Intermediate hops stay legal automatically. floo_router ties off the
// N/S-input -> E/W-output crossbar cells under XYRouteOpt
// (hw/floo_router.sv:349-353) and asserts XYDirectionNotAllowed on them
// (:515). Dimension-order XY routing resolves X completely before it ever
// turns in Y, so a flit that arrived from North or South always has
// dst.x == cur.x and can only leave North, South or Eject. NoLoopback holds
// for the same reason: XY routing never sends a flit back out the port it
// arrived on.
// -----------------------------------------------------------------------------
class floonoc_mesh_flit_item extends floonoc_flit_item;

  rand int unsigned src_router;   // injection router (its Eject input)
  rand int unsigned dst_router;   // destination router (its Eject output)

  `uvm_object_utils(floonoc_mesh_flit_item)

  // The whole legality rule: two range bounds and one inequality.
  constraint c_legal_route {
    src_router < NumRouters;
    dst_router < NumRouters;
    dst_router != src_router;
  }

  function new(string name = "floonoc_mesh_flit_item");
    super.new(name);
  endfunction

  // Wire fields from the stimulus fields. Idempotent (the driver calls it
  // again on an item post_randomize already prepared).
  virtual function void prepare();
    src_id  = router_id(src_router);
    dst_id  = router_id(dst_router);
    in_port = src_router;
  endfunction

  function void post_randomize();
    super.post_randomize();
    prepare();
  endfunction

  virtual function void do_copy(uvm_object rhs);
    floonoc_mesh_flit_item rhs_;
    if (!$cast(rhs_, rhs)) begin
      `uvm_fatal("DO_COPY", "floonoc_mesh_flit_item::do_copy: $cast of rhs failed")
    end
    super.do_copy(rhs);
    src_router = rhs_.src_router;
    dst_router = rhs_.dst_router;
  endfunction

  function int unsigned exp_hops();
    return hops_between(router_id(src_router), router_id(dst_router));
  endfunction

  virtual function string convert2string();
    return $sformatf("src=R%0d(%0d,%0d) dst=R%0d(%0d,%0d) hops=%0d payload=0x%016h",
                     src_router, router_x(src_router), router_y(src_router),
                     dst_router, router_x(dst_router), router_y(dst_router),
                     exp_hops(), payload);
  endfunction

endclass : floonoc_mesh_flit_item
```

- [ ] **Step 2: Create `tb/agents/floonoc_mesh_port_driver.sv`**

```systemverilog
// -----------------------------------------------------------------------------
// Mesh flavour of the shared port driver: same handshake and sink, plus the
// shared floonoc_mesh_ready_ctrl on the Eject OUTPUT ready. Precedence per
// cycle (unchanged from the old mesh driver): hold -> 0; pct_override >= 0 ->
// random at that %; otherwise the driver's ready_pct. floonoc_mesh_env
// installs it for every endpoint agent by an instance factory override, so
// the shared agent does not know it exists. port_idx is the router index.
// -----------------------------------------------------------------------------
class floonoc_mesh_port_driver extends floonoc_port_driver;

  `uvm_component_utils(floonoc_mesh_port_driver)

  floonoc_mesh_ready_ctrl ready_ctrl;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (port_idx >= NumRouters) begin
      `uvm_fatal("DRV", $sformatf("port_idx %0d outside a %0d-router mesh", port_idx, NumRouters))
    end
    if (!uvm_config_db#(floonoc_mesh_ready_ctrl)::get(this, "", "ready_ctrl", ready_ctrl)) begin
      `uvm_fatal("DRV", "ready_ctrl not found in config_db")
    end
  endfunction

  virtual function bit ready_now();
    if (ready_ctrl.hold[port_idx]) return 1'b0;
    if (ready_ctrl.pct_override[port_idx] >= 0) begin
      return bit'($urandom_range(99) < unsigned'(ready_ctrl.pct_override[port_idx]));
    end
    return super.ready_now();
  endfunction

endclass : floonoc_mesh_port_driver
```

- [ ] **Step 3: Delete the replaced classes**

Run: `git rm tb/agents/floonoc_mesh_agent.sv tb/agents/floonoc_mesh_driver.sv tb/agents/floonoc_mesh_monitor.sv tb/sequences/floonoc_mesh_send_seq.sv`

- [ ] **Step 4: Rename and rewrite the UVM package**

Run: `git mv tb/pkg/floonoc_mesh_uvm_pkg.sv tb/pkg/floonoc_mesh_tb_pkg.sv`, then replace the whole file with:

```systemverilog
// -----------------------------------------------------------------------------
// UVM package of the FlooNoC mesh bench: the mesh stimulus item, mesh driver
// flavour, link/hotspot monitors, scoreboard, coverage, env, sequences and
// tests. The port agent, base item and stimulus checker come from the shared
// floonoc_vip_pkg (also used by the router bench).
//
// Never compiled together with the router bench (KI-6): both build
// floo_tb_common_pkg from their own config header.
// -----------------------------------------------------------------------------
`include "uvm_macros.svh"
`include "dut_config_mesh.svh"

package floonoc_mesh_tb_pkg;

  import uvm_pkg::*;
  import floo_tb_common_pkg::*;
  import floo_tb_mesh_pkg::*;
  import floonoc_vip_pkg::*;

  `include "floonoc_mesh_flit_item.sv"
  `include "floonoc_mesh_hop_item.sv"
  `include "floonoc_mesh_ready_ctrl.sv"
  `include "floonoc_mesh_port_driver.sv"
  `include "floonoc_mesh_link_monitor.sv"
  `include "floonoc_mesh_hotspot_monitor.sv"
  `include "floonoc_mesh_vsequencer.sv"
  `include "floonoc_mesh_smoke_seq.sv"
  `include "floonoc_mesh_hotspot_seq.sv"
  `include "floonoc_mesh_scoreboard.sv"
  `include "floonoc_mesh_cov.sv"
  `include "floonoc_mesh_link_cov.sv"
  `include "floonoc_mesh_env.sv"
  `include "floonoc_mesh_smoke_test.sv"
  `include "floonoc_mesh_hotspot_test.sv"
  `include "floonoc_mesh_negative_tests.sv"
  `include "floonoc_mesh_trace_test.sv"

endpackage : floonoc_mesh_tb_pkg
```

- [ ] **Step 5: Virtual sequencer** (replace `tb/sequences/floonoc_mesh_vsequencer.sv`)

```systemverilog
// -----------------------------------------------------------------------------
// Virtual sequencer: handles to every endpoint agent's sequencer (null for a
// passive port), the shared Eject-ready control, and the read-only all-routers
// tap floonoc_mesh_if (clock/reset for clock-aligned waits; config_db
// "mesh_vif"). Filled in by floonoc_mesh_env::connect_phase.
// -----------------------------------------------------------------------------
class floonoc_mesh_vsequencer extends uvm_sequencer;

  `uvm_component_utils(floonoc_mesh_vsequencer)

  floonoc_port_sequencer  sqr [NumRouters];
  floonoc_mesh_ready_ctrl ready_ctrl;
  virtual floonoc_mesh_if vif;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(virtual floonoc_mesh_if)::get(this, "", "mesh_vif", vif)) begin
      `uvm_fatal("VSQR", "mesh_vif (read-only floonoc_mesh_if tap) not found in config_db")
    end
  endfunction

endclass : floonoc_mesh_vsequencer
```

- [ ] **Step 6: Env** (replace `tb/env/floonoc_mesh_env.sv`)

```systemverilog
// -----------------------------------------------------------------------------
// Mesh environment: one shared floonoc_port_agent per router Eject port
// (ep_<r>, port_idx = r), the end-to-end mesh scoreboard (+ RM8 per-hop check
// fed by the link monitor), coverage, an optional hotspot monitor and the
// virtual sequencer.
//
// The scoreboard's expectation side is fed by every endpoint MONITOR's in_ap:
// what the DUT actually accepted. That is the only feed that also works when
// an endpoint agent is passive (a real NI drives the port). The A8 protection
// against a self-certifying driver encode bug lives in each ACTIVE agent's
// floonoc_stim_checker (driver intent vs wire), inside the shared agent.
//
// Every ep_<r>.drv is a floonoc_mesh_port_driver (instance factory override
// below): the shared driver plus the shared floonoc_mesh_ready_ctrl.
//
// link_mon is a passive monitor over the inter-router links
// (floonoc_mesh_link_if, config_db "link_vif"). Its hops feed the RM8 check
// and link coverage.
// -----------------------------------------------------------------------------
class floonoc_mesh_env extends uvm_env;

  `uvm_component_utils(floonoc_mesh_env)

  floonoc_port_agent           ep [NumRouters];
  floonoc_mesh_scoreboard      sb;
  floonoc_mesh_cov             cov;
  floonoc_mesh_link_monitor    link_mon;
  floonoc_mesh_link_cov        link_cov;
  floonoc_mesh_vsequencer      vsqr;
  floonoc_mesh_ready_ctrl      ready_ctrl;
  floonoc_mesh_hotspot_monitor hs_mon;   // only when "hotspot_target" is set

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    floonoc_port_driver::type_id::set_inst_override(
        floonoc_mesh_port_driver::get_type(), "ep_*.drv", this);
    ready_ctrl = floonoc_mesh_ready_ctrl::type_id::create("ready_ctrl");
    uvm_config_db#(floonoc_mesh_ready_ctrl)::set(this, "ep_*.drv", "ready_ctrl", ready_ctrl);
    for (int unsigned r = 0; r < NumRouters; r++) begin
      string n = $sformatf("ep_%0d", r);
      uvm_config_db#(int unsigned)::set(this, n, "port_idx", r);
      uvm_config_db#(uvm_active_passive_enum)::set(this, n, "is_active", UVM_ACTIVE);
      uvm_config_db#(xy_id_t)::set(this, {n, ".mon"}, "exp_src_id", router_id(r));
      uvm_config_db#(string)::set(this, {n, ".mon"}, "port_name", $sformatf("R%0d", r));
      ep[r] = floonoc_port_agent::type_id::create(n, this);
    end
    vsqr = floonoc_mesh_vsequencer::type_id::create("vsqr", this);
    begin
      int t;
      if (uvm_config_db#(int)::get(this, "", "hotspot_target", t)) begin
        uvm_config_db#(int)::set(this, "hs_mon", "hotspot_target", t);
        uvm_config_db#(floonoc_mesh_ready_ctrl)::set(this, "hs_mon", "ready_ctrl", ready_ctrl);
        hs_mon = floonoc_mesh_hotspot_monitor::type_id::create("hs_mon", this);
      end
    end
    sb       = floonoc_mesh_scoreboard::type_id::create("sb", this);
    cov      = floonoc_mesh_cov::type_id::create("cov", this);
    link_mon = floonoc_mesh_link_monitor::type_id::create("link_mon", this);
    link_cov = floonoc_mesh_link_cov::type_id::create("link_cov", this);
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    for (int unsigned r = 0; r < NumRouters; r++) begin
      ep[r].mon.in_ap.connect(sb.in_imp);
      ep[r].mon.out_ap.connect(sb.out_imp);
      ep[r].mon.out_ap.connect(cov.analysis_export);
      if (hs_mon != null) ep[r].mon.in_ap.connect(hs_mon.in_imp);
      vsqr.sqr[r] = ep[r].sqr;
    end
    vsqr.ready_ctrl = ready_ctrl;
    link_mon.hop_ap.connect(sb.hop_imp);
    link_mon.hop_ap.connect(link_cov.analysis_export);
  endfunction

endclass : floonoc_mesh_env
```

- [ ] **Step 7: Scoreboard on base items** (`tb/env/floonoc_mesh_scoreboard.sv`)

(a) Header comment:
- Replace the paragraph that starts `// The expectation side is fed by the DRIVER's analysis port` and ends `// plan's amendment A8.` with:
  ```systemverilog
  // The expectation side is fed by the endpoint MONITORS' in_ap (what the DUT
  // accepted), so the scoreboard works on passive ports too. A driver-side
  // encode bug cannot self-certify on an ACTIVE port: each active agent's
  // floonoc_stim_checker compares the driver's intent with the wire (A8, NM6).
  // Router indices are derived from the wire IDs (router_of, id_in_mesh),
  // never read from item fields: every item here is a base floonoc_flit_item.
  ```
- In the R1 paragraph, replace `is the destination by definition, so exp_out_router()` with `is the destination by definition, so router_of(hdr.dst_id)`.

(b) Imp and FIFO types: replace `floonoc_mesh_flit_item` with `floonoc_flit_item` on the `in_imp`, `out_imp` and `expected` declarations.

(c) Replace `write_mesh_in` (the whole function, including its comment block) with:

```systemverilog
  // Input handshake accepted by the DUT (an endpoint monitor's in_ap) ->
  // file an expectation under (source router, destination router).
  //
  // `t` is cloned before anything is stored or mutated: an analysis port hands
  // the SAME handle to every subscriber, so mutating it here (N1) would leak
  // into the hotspot monitor or a stimulus checker.
  virtual function void write_mesh_in(floonoc_flit_item orig);
    floonoc_flit_item t;
    int unsigned      src, eo;
    if (!$cast(t, orig.clone())) begin
      `uvm_fatal("SB", "floonoc_mesh_scoreboard::write_mesh_in: $cast of clone() failed")
    end
    // R5 guard: both IDs must name endpoints of this mesh before they index
    // the FIFOs (an out-of-range index is SILENTLY discarded in SV, and the
    // expectation would resurface as a misleading "unexpected flit").
    if (!id_in_mesh(t.src_id) || !id_in_mesh(t.dst_id)) begin
      n_mismatched++;
      `uvm_error("SB", $sformatf("accepted flit with an ID outside the %0dx%0d mesh: %s",
                                 MeshX, MeshY, t.convert2string()))
      return;
    end
    src = router_of(t.src_id);
    eo  = router_of(t.dst_id);   // XY routing ejects at the destination (D6)
    if (int'(n_accepted) == corrupt_payload_idx) begin
      t.payload = t.payload ^ payload_t'(1);
      `uvm_info("SB_NEG", $sformatf("injected payload corruption on accepted flit #%0d",
                                    n_accepted), UVM_LOW)
    end
    if (int'(n_accepted) == corrupt_route_idx) begin
      eo = wrong_router(src, eo);
      `uvm_info("SB_NEG", $sformatf("injected wrong-router expectation (R%0d) on accepted flit #%0d",
                                    eo, n_accepted), UVM_LOW)
    end
    n_accepted++;
    // RM8 completeness, from the TRUE IDs (before any N2 corruption of eo):
    // the flit on the wire still follows its real path.
    exp_hop_sum += hops_between(t.src_id, t.dst_id);
    expected[src][eo].push_back(t);
  endfunction
```

(d) Replace `write_mesh_out` (whole function) with:

```systemverilog
  // Output handshake delivered by the DUT -> match the oldest expectation.
  virtual function void write_mesh_out(floonoc_flit_item t);
    floonoc_flit_item exp;
    int unsigned      src, dst;
    n_delivered++;

    // R5: an ID outside the mesh must never be used as a FIFO index.
    if (!id_in_mesh(t.src_id) || !id_in_mesh(t.dst_id)) begin
      n_mismatched++;
      `uvm_error("SB", $sformatf("malformed output flit at router %0d (ID outside the %0dx%0d mesh): %s",
                                 t.out_port, MeshX, MeshY, t.convert2string()))
      return;
    end
    src = router_of(t.src_id);
    dst = router_of(t.dst_id);

    // R1: the flit must eject at the router its own header names. Checked
    // FIRST, before the expectation lookup: a misrouted flit usually lands
    // where nothing is pending ("unexpected flit": the right count, the wrong
    // story), and testing after the pop could consume an innocent expectation.
    if (dst != t.out_port) begin
      n_mismatched++;
      `uvm_error("SB", $sformatf(
        "routing violation: flit for router %0d(%0d,%0d) ejected at router %0d(%0d,%0d)",
        dst, router_x(dst), router_y(dst),
        t.out_port, router_x(t.out_port), router_y(t.out_port)))
      return;
    end

    // R5: spurious flit, nothing pending for this (src, exit) pair
    if (expected[src][t.out_port].size() == 0) begin
      n_mismatched++;
      `uvm_error("SB", $sformatf(
        "unexpected flit at router %0d (nothing pending from input router %0d): %s",
        t.out_port, src, t.convert2string()))
      return;
    end

    // R6: per-pair ordering, the oldest pending flit must be this one
    exp = expected[src][t.out_port].pop_front();

    // R2: payload integrity. Destination integrity is enforced by the FIFO
    // KEY (a corrupted destination lands where nothing is filed), not by a
    // comparison that could never fail.
    if (t.payload !== exp.payload) begin
      n_mismatched++;
      `uvm_error("SB", $sformatf("integrity/order mismatch:\n  expected: %s\n  observed: %s",
                                 exp.convert2string(), t.convert2string()))
      return;
    end

    n_matched++;
    if (trace_en) begin
      `uvm_info("TRACE", $sformatf("t=%0t src=R%0d dst=R%0d out=R%0d acc=%0t payload=0x%016h",
                t.obs_time, src, dst, t.out_port, exp.accept_time, t.payload), UVM_LOW)
    end
    record_latency(exp, t);
  endfunction
```

(e) Replace `record_latency` with:

```systemverilog
  protected function void record_latency(floonoc_flit_item exp, floonoc_flit_item obs);
    int unsigned c   = int'((obs.obs_time - exp.accept_time) / 10ns);
    int unsigned h   = hops_between(exp.src_id, exp.dst_id);
    int unsigned src = router_of(exp.src_id);
    if (!lat_by_hops.exists(h))  lat_by_hops[h] = new();
    if (!lat_by_src.exists(src)) lat_by_src[src] = new();
    lat_by_hops[h].add(c);
    lat_by_src[src].add(c);
  endfunction
```
In the comment above `lat_by_hops`, replace `from the driver's accept_time` with `from the input monitor's accept_time`.

- [ ] **Step 8: Coverage on base items** (`tb/coverage/floonoc_mesh_cov.sv`)

Replace `uvm_subscriber #(floonoc_mesh_flit_item)` with `uvm_subscriber #(floonoc_flit_item)`, and the `write` function with:

```systemverilog
  // Observed items are base items: router indices come from the wire IDs.
  // An ID outside the mesh is the scoreboard's error to report; it is not
  // sampled (it would land outside every bin).
  virtual function void write(floonoc_flit_item t);
    if (!id_in_mesh(t.src_id) || !id_in_mesh(t.dst_id)) return;
    flit_cg.sample(router_of(t.src_id), t.out_port, hops_between(t.src_id, t.dst_id), t.backpressured);
    n_sampled++;
  endfunction
```

- [ ] **Step 9: Hotspot monitor** (`tb/agents/floonoc_mesh_hotspot_monitor.sv`)

- On the `uvm_analysis_imp_mesh_hs_in` declaration, replace `#(floonoc_mesh_flit_item,` with `#(floonoc_flit_item,`.
- In `build_phase`, replace `get(this, "", "vif", vif))` with `get(this, "", "mesh_vif", vif))` and `"vif not found in config_db"` with `"mesh_vif not found in config_db"`.
- Replace `write_mesh_hs_in` with:
  ```systemverilog
  virtual function void write_mesh_hs_in(floonoc_flit_item t);
    if (t.backpressured && id_in_mesh(t.src_id)) in_bp_handshakes[router_of(t.src_id)]++;
  endfunction
  ```

- [ ] **Step 10: Sequences**

`tb/sequences/floonoc_mesh_smoke_seq.sv`, replace `send_item` with:

```systemverilog
  // Send one prepared item on its source router's sequencer, blocking until
  // the input handshake. A passive port has no sequencer (null).
  task send_item(floonoc_mesh_flit_item item);
    floonoc_port_send_seq s;
    if (p_sequencer.sqr[item.src_router] == null) begin
      `uvm_fatal("SEQ", $sformatf("router %0d is passive in this env; it cannot inject", item.src_router))
    end
    s = floonoc_port_send_seq::type_id::create($sformatf("send_%0d", n_sent));
    s.items.push_back(item);
    s.start(p_sequencer.sqr[item.src_router], this);
  endtask
```

`tb/sequences/floonoc_mesh_hotspot_seq.sv`:
- Replace `floonoc_mesh_send_seq     s[$];` with `floonoc_port_send_seq     s[$];`.
- Replace `s.push_back(floonoc_mesh_send_seq::type_id::create(` with `s.push_back(floonoc_port_send_seq::type_id::create(`.
- As the first statement inside the `foreach (sources[i]) begin` loop that pushes to `s`, add:
  ```systemverilog
      if (p_sequencer.sqr[sources[i]] == null) begin
        `uvm_fatal("HOTSPOT", $sformatf("source router %0d is passive in this env; it cannot inject", sources[i]))
      end
  ```

- [ ] **Step 11: Tests**

- `tb/tests/floonoc_mesh_negative_tests.sv` (NM3): replace `"env.agent.drv_*"` with `"env.ep_*.drv"`.
- `tb/tests/floonoc_mesh_trace_test.sv`: replace `"env.agent.drv_*"` with `"env.ep_*.drv"`.

- [ ] **Step 12: Top** (`tb/top/tb_top_mesh.sv`)

- Replace `  import floonoc_mesh_uvm_pkg::*;` with `  import floonoc_mesh_tb_pkg::*;`, and the comment block under it (from `// Deliberately no` to `// not something to do.`) with:
  ```systemverilog
  // Never import the router bench's packages here: both benches build
  // floo_tb_common_pkg from their own config header and never share a compile.
  ```
- Replace the section from the comment line `// Interface (Eject ports only) + mesh DUT` down to and including `assign rif.data_out  = mesh_data_out;` with:

```systemverilog
  // Endpoint ports + mesh DUT
  //
  // One floonoc_port_if per router Eject port (pif[r]); endpoint agent
  // env.ep_<r> drives or observes exactly one. floonoc_mesh_if (rif) stays as
  // a READ-ONLY all-routers tap (SVA, hotspot monitor, virtual sequencer clock
  // waits): every field is a continuous assign from the nets below. The mesh
  // RTL lives in tb/top/floonoc_mesh_dut.sv so it can be linted with no TB.
  // ---------------------------------------------------------------------------
  floonoc_mesh_if rif (.clk(clk), .rst_n(rst_n));
  floonoc_port_if pif [NumRouters] (.clk(clk), .rst_n(rst_n));

  logic  [NumRouters-1:0] mesh_valid_in, mesh_ready_in, mesh_valid_out, mesh_ready_out;
  flit_t [NumRouters-1:0] mesh_data_in, mesh_data_out;

  for (genvar r = 0; r < NumRouters; r++) begin : gen_ep
    assign mesh_valid_in[r]  = pif[r].valid_in;
    assign mesh_data_in[r]   = pif[r].data_in;
    assign mesh_ready_out[r] = pif[r].ready_out;
    assign pif[r].ready_in   = mesh_ready_in[r];
    assign pif[r].valid_out  = mesh_valid_out[r];
    assign pif[r].data_out   = mesh_data_out[r];
    // Time-0 initial, no delay before the set: it runs before UVM's build
    // phase. Exact "ep_<r>.*" path: "ep_1*" would also match ep_10..ep_19.
    initial uvm_config_db#(virtual floonoc_port_if)::set(
        null, $sformatf("uvm_test_top.env.ep_%0d.*", r), "port_vif", pif[r]);
  end

  floonoc_mesh_dut i_mesh (
    .clk_i   ( clk            ),
    .rst_ni  ( rst_n          ),
    .valid_i ( mesh_valid_in  ),
    .ready_o ( mesh_ready_in  ),
    .data_i  ( mesh_data_in   ),
    .valid_o ( mesh_valid_out ),
    .ready_i ( mesh_ready_out ),
    .data_o  ( mesh_data_out  )
  );

  assign rif.valid_in  = mesh_valid_in;
  assign rif.ready_in  = mesh_ready_in;
  assign rif.data_in   = mesh_data_in;
  assign rif.valid_out = mesh_valid_out;
  assign rif.ready_out = mesh_ready_out;
  assign rif.data_out  = mesh_data_out;
```
  (Keep the `// ----` rule line that sat above the replaced comment.)
- In the UVM entry `initial`, replace `uvm_config_db#(virtual floonoc_mesh_if)::set(null, "*", "vif", rif);` with `uvm_config_db#(virtual floonoc_mesh_if)::set(null, "*", "mesh_vif", rif);`.
- File header: replace `instance, purpose-built interface, config_db publication of the virtual` / `interface, run_test() and a global watchdog.` with `instance, one floonoc_port_if per router Eject port plus a read-only` / `all-routers tap (floonoc_mesh_if), config_db publication, run_test() and a global watchdog.`. Also replace the paragraph that starts `// New, independent top-level` (it names `floo_tb_types_pkg`, `floonoc_router_if`) with:
  ```systemverilog
  // Independent top-level: never compiled together with tb_top.sv (the
  // single-router bench); see TB_SOURCES vs TB_MESH_SOURCES in
  // scripts/run_verilator.sh. Both benches use the shared VIP
  // (floonoc_vip_pkg) on their own build of floo_tb_common_pkg.
  ```

- [ ] **Step 13: Source lists and stale names**

`scripts/run_verilator.sh`: make `TB_MESH_SOURCES` exactly:
```bash
TB_MESH_SOURCES=(
  config/dut_config_mesh.svh
  tb/pkg/floo_tb_common_pkg.sv
  tb/pkg/floo_tb_mesh_pkg.sv
  tb/interfaces/floonoc_port_if.sv
  tb/interfaces/floonoc_mesh_if.sv
  tb/interfaces/floonoc_mesh_link_if.sv
  tb/top/floonoc_mesh_dut.sv
  tb/assertions/floonoc_mesh_router_sva.sv
  tb/vip/floonoc_vip_pkg.sv
  tb/pkg/floonoc_mesh_tb_pkg.sv
  tb/top/tb_top_mesh.sv
)
```
In the `lint-mesh-uvm)` command, insert `        tb/interfaces/floonoc_port_if.sv \` after the `floo_tb_mesh_pkg.sv` line, and replace `        tb/pkg/floonoc_mesh_uvm_pkg.sv \` with:
```bash
        tb/vip/floonoc_vip_pkg.sv \
        tb/pkg/floonoc_mesh_tb_pkg.sv \
```
and in its echo line replace `floonoc_mesh_uvm_pkg (incl. floonoc_mesh_flit_item)` with `floonoc_mesh_tb_pkg (on floonoc_vip_pkg)`.
`Makefile`: in the `lint-mesh-uvm` comment, replace `(floonoc_mesh_uvm_pkg)` with `(floonoc_mesh_tb_pkg)`.

Run: `grep -rn -E 'floonoc_mesh_uvm_pkg|floonoc_mesh_agent|floonoc_mesh_driver\b|floonoc_mesh_monitor\b|floonoc_mesh_send_seq' tb scripts Makefile; grep -rln '"vif"' tb | grep mesh`
Expected: no output from either grep. Mesh components use `port_vif`, `mesh_vif` or `link_vif` now.

Run: `grep -rln 'floonoc_mesh_flit_item' tb`
Expected: only `tb/sequences/floonoc_mesh_flit_item.sv`, `floonoc_mesh_smoke_seq.sv` and `floonoc_mesh_hotspot_seq.sv`. The scoreboard, coverage and hotspot monitor must not name it.

- [ ] **Step 14: Lint and build**

Run: `make lint-mesh && make lint-mesh-uvm && make build-mesh && grep -c '%Warning' logs/build_mesh.log`
Expected: PASS, and the warning count is no higher than Task 0's. If a driver or monitor fatals at run time with `port_vif ... not found`, the generate-initial config_db race happened (not expected on Verilator): stop and report it; don't work around it.

- [ ] **Step 15: Exact gate**

Run: `./scripts/trace_gate.sh check mesh`
Expected: `mesh: IDENTICAL (15 lines)`. Same flits, same delivery times, same accept stamps: the monitor stamps `accept_time` on the same edge the old driver did.

- [ ] **Step 16: Semantic gates**

Run:
```bash
make run-mesh PLUSARGS=+UVM_VERBOSITY=UVM_MEDIUM && msum logs/run_mesh.log | head -3
grep -c 'STIM.*checked=' logs/run_mesh.log; grep 'STIM.*checked=' logs/run_mesh.log | sed -E 's/.*checked=([0-9]+).*/\1/' | paste -sd+ - | bc
make run-negative-mesh
cp logs/run_mesh.log logs/baseline/mesh_smoke_sp2_t3.log
diff <(msum logs/baseline/mesh_smoke_sp2.log) <(msum logs/baseline/mesh_smoke_sp2_t3.log) || true
```
Expected:
- `[SB] accepted=30 delivered=30 matched=30 mismatched=0 pending=0`, `hops checked=40 (XY model predicts 40) path_violations=0`, and `link_cg coverage = 100.0% (8 links)`.
- 4 STIM lines whose `checked=` values sum to 30, all `mismatched=0`.
- `all 5 fault injections were caught`.
- The last diff may show `[LAT]`/`flit_cg` changes (new random stream). Report it; it isn't a gate.

- [ ] **Step 17: Commit**

```bash
git add -A tb scripts/run_verilator.sh Makefile
git commit -m "refactor(mesh): endpoint agents are the shared floonoc_port_agent

One floonoc_port_agent per router Eject port (ep_<r>, port_idx = router),
floonoc_mesh_port_driver (shared driver + ready_ctrl) by factory override,
mesh item is a floonoc_flit_item subclass, scoreboard/coverage/hotspot
monitor work on base items via router_of/id_in_mesh/hops_between and are fed
from the monitors. floonoc_mesh_if is a read-only tap. Mesh trace identical;
smoke 30/30, hops 40/40, NM1-NM5 caught."
```

---

### Task 4: Env config, exact smoke count, NM6

**Files:**
- Create: `tb/env/floonoc_mesh_env_cfg.sv`
- Modify: `tb/env/floonoc_mesh_env.sv`, `tb/env/floonoc_mesh_scoreboard.sv`, `tb/sequences/floonoc_mesh_smoke_seq.sv`, `tb/tests/floonoc_mesh_smoke_test.sv`, `tb/tests/floonoc_mesh_trace_test.sv`, `tb/tests/floonoc_mesh_negative_tests.sv`, `tb/pkg/floonoc_mesh_tb_pkg.sv`, `scripts/run_verilator.sh`, `Makefile`

- [ ] **Step 1: Write NM6** (append to `tb/tests/floonoc_mesh_negative_tests.sv`; in the file header replace `rows NM1-NM5` with `rows NM1-NM6`)

```systemverilog


// NM6: drive router 0's first flit with dst x/y swapped on the wire while the
// driver's sent_ap publishes the true intent -> the endpoint agent's stimulus
// checker must report it. The scoreboard alone CANNOT: it learns expectations
// from the wire (monitor in_ap) and the DUT routes the swapped header
// faithfully, so it reports mismatched=0 (`make run-negative-mesh` asserts
// that with a second regex). Router 0 is (0,0); its first directed flit
// (phase A) goes to its North neighbour (0,1), so the swap always changes the
// destination (needs MeshY >= 2 and MeshX >= 2, true for every size we run).
class floonoc_mesh_neg_encode_test extends floonoc_mesh_smoke_test;

  `uvm_component_utils(floonoc_mesh_neg_encode_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    uvm_config_db#(int)::set(this, "env.ep_0.drv", "corrupt_encode_idx", 0);
  endfunction

endclass : floonoc_mesh_neg_encode_test
```

- [ ] **Step 2: `run-neg-mesh` takes an optional second regex** (`scripts/run_verilator.sh`, `run-neg-mesh)` case)

Replace
```bash
    shift 3
    do_sim_mesh "$TESTNAME" "$NEG_LOG" "$@" || {
```
with
```bash
    # Optional 4th argument: a second regex that must ALSO match (a "+..."
    # argument is a plusarg instead, passed to the simulator).
    EXPECT_RE2=""
    if [ $# -ge 4 ] && [ "${4#+}" = "$4" ]; then EXPECT_RE2="$4"; fi
    shift 3
    if [ -n "$EXPECT_RE2" ]; then shift; fi
    do_sim_mesh "$TESTNAME" "$NEG_LOG" "$@" || {
```
and replace the final echo of that case with:
```bash
    if [ -n "$EXPECT_RE2" ] && ! grep -Eq "$EXPECT_RE2" "$NEG_LOG"; then
      echo "[verilator] run-neg-mesh FAILED: $TESTNAME did not also report /$EXPECT_RE2/" >&2
      exit 1
    fi
    echo "[verilator] run-neg-mesh PASS: $TESTNAME failed as intended with /$EXPECT_RE/${EXPECT_RE2:+ and /$EXPECT_RE2/} (log: $NEG_LOG)"
```

`Makefile`, `run-negative-mesh`: after the `floonoc_mesh_neg_simul_test` line add
```make
	./scripts/run_verilator.sh run-neg-mesh floonoc_mesh_neg_encode_test  'stimulus mismatch at port 0' 'matched=[0-9]+ mismatched=0 pending=0'
```
and change the echo to `all 6 fault injections were caught — mesh checkers are effective`.

- [ ] **Step 3: NM6 is caught, and the scoreboard alone is blind**

Run: `make build-mesh && ./scripts/run_verilator.sh run-neg-mesh floonoc_mesh_neg_encode_test 'stimulus mismatch at port 0' 'matched=[0-9]+ mismatched=0 pending=0' && grep -E 'DRV_NEG|\[STIM\] stimulus mismatch' logs/run_floonoc_mesh_neg_encode_test.log`
Expected: `run-neg-mesh PASS`. The log shows one `DRV_NEG` line whose intent is `dst=(0,1)`, and one `[STIM] stimulus mismatch at port 0` line. The `[SB]` line shows `mismatched=0`: without the stimulus checker this run would pass. That's the A8 hole, closed only by the checker.

- [ ] **Step 4: Exact smoke count: test first**

In `tb/tests/floonoc_mesh_smoke_test.sv`, after `int unsigned drain_per_hop_cycles = 500;` add:

```systemverilog

  // Expected matched-flit count. -1: derived from the smoke sequence's
  // n_sent. A ladder rung sets it in new() (0 = a rung with no traffic).
  int exp_matched = -1;
```

Replace `run_stimulus` with:

```systemverilog
  // Start a smoke sequence and check it sent exactly what its knobs promise:
  // the scoreboard only checks what was accepted, so a sequence that silently
  // sent fewer flits would otherwise still pass.
  task run_smoke_seq(floonoc_mesh_smoke_seq seq);
    seq.start(env.vsqr);
    if (seq.n_sent != seq.expected_sends()) begin
      `uvm_error("TEST", $sformatf("smoke sequence sent %0d flits, expected %0d",
                                   seq.n_sent, seq.expected_sends()))
    end
    if (exp_matched < 0) exp_matched = int'(seq.n_sent);
  endtask

  // The stimulus. Derived tests (hotspot, rungs) override only this; the
  // watchdogs, drain and PASS criteria below are shared.
  virtual task run_stimulus();
    floonoc_mesh_smoke_seq seq;
    seq = floonoc_mesh_smoke_seq::type_id::create("seq");
    // +mesh_num_random=N resizes the random phase (default 15).
    void'($value$plusargs("mesh_num_random=%d", seq.num_random));
    run_smoke_seq(seq);
  endtask
```

In `report_phase`, replace `(env.sb.n_matched == 0) || (env.sb.n_mismatched > 0);` with:
```systemverilog
               (exp_matched < 0 && env.sb.n_matched == 0) || (env.sb.n_mismatched > 0) ||
               (exp_matched >= 0 && int'(env.sb.n_matched) != exp_matched);
```

`tb/tests/floonoc_mesh_trace_test.sv`: replace `    seq.start(env.vsqr);` with `    run_smoke_seq(seq);`.

Run: `make build-mesh 2>&1 | tail -3`
Expected: the build FAILS on `n_sent` (protected) / `expected_sends` (missing). That's the red step.

- [ ] **Step 5: Sequence count + `links_only`** (`tb/sequences/floonoc_mesh_smoke_seq.sv`)

Replace
```systemverilog
  // Running index, used for the directed payload signature.
  protected int unsigned n_sent = 0;
```
with
```systemverilog
  // Phase A only (every link once): mesh ladder rung 4.
  bit links_only = 1'b0;

  // Flits handed to a driver; also the directed payload signature index.
  int unsigned n_sent = 0;

  // What body() sends with the current knobs: NumLinks (phase A), then
  // 4 (two diagonals, both directions) + 3 (ordering burst) + num_random.
  // On a 1x1 mesh phases B and C send nothing.
  function int unsigned expected_sends();
    if (links_only) return NumLinks;
    return NumLinks + ((NumRouters > 1) ? 7 : 0) + num_random;
  endfunction
```
In `body()`, right after the phase-A loop's closing `end` (before the `// --- Directed phase B` comment), add:
```systemverilog
    if (links_only) return;
```

- [ ] **Step 6: Mutation check of the count**

Temporarily change `return NumLinks + ((NumRouters > 1) ? 7 : 0) + num_random;` to `... + num_random + 1;`.
Run: `make build-mesh && make run-mesh; grep 'smoke sequence sent' logs/run_mesh.log`
Expected: `mesh run FAILED`, with `smoke sequence sent 30 flits, expected 31`. Revert the `+ 1`.

- [ ] **Step 7: Create `tb/env/floonoc_mesh_env_cfg.sv`**

```systemverilog
// -----------------------------------------------------------------------------
// Configuration of floonoc_mesh_env. Defaults reproduce the standalone bench
// (every port active, every check on). A system-level testbench sets it under
// "cfg" at the env's path before the env is built, e.g. to make every Eject
// port passive because real NIs drive them (spec Section 9).
// -----------------------------------------------------------------------------
class floonoc_mesh_env_cfg extends uvm_object;

  `uvm_object_utils(floonoc_mesh_env_cfg)

  uvm_active_passive_enum ep_active    [NumRouters];  // per Eject port
  bit                     check_src_id [NumRouters];  // monitor: hdr.src_id == router_id(r)
  // Link tap (RM8 per-hop check, link coverage, hotspot monitor). Needs
  // floonoc_mesh_link_if, which reads our own floonoc_mesh_dut by hierarchical
  // reference: a system bench without that wrapper turns it off.
  bit                     has_link_mon = 1'b1;
  // Virtual sequencer (stimulus). Pointless when every port is passive.
  bit                     has_vsqr     = 1'b1;

  function new(string name = "floonoc_mesh_env_cfg");
    super.new(name);
    foreach (ep_active[r])    ep_active[r]    = UVM_ACTIVE;
    foreach (check_src_id[r]) check_src_id[r] = 1'b1;
  endfunction

endclass : floonoc_mesh_env_cfg
```
In `tb/pkg/floonoc_mesh_tb_pkg.sv`, add `` `include "floonoc_mesh_env_cfg.sv" `` right before `` `include "floonoc_mesh_scoreboard.sv" ``.

- [ ] **Step 8: Env reads the cfg** (`tb/env/floonoc_mesh_env.sv`)

Add the member `floonoc_mesh_env_cfg         cfg;` above `floonoc_port_agent           ep [NumRouters];`. In the header comment, add the paragraph:
```systemverilog
// Configuration: floonoc_mesh_env_cfg under "cfg" (defaults = standalone
// bench): per-port active/passive and src_id check, optional link tap and
// virtual sequencer.
```

In `build_phase`, right after `super.build_phase(phase);` add:
```systemverilog
    if (!uvm_config_db#(floonoc_mesh_env_cfg)::get(this, "", "cfg", cfg)) begin
      cfg = floonoc_mesh_env_cfg::type_id::create("cfg");
    end
```
In the `ep` loop, replace `uvm_config_db#(uvm_active_passive_enum)::set(this, n, "is_active", UVM_ACTIVE);` with:
```systemverilog
      uvm_config_db#(uvm_active_passive_enum)::set(this, n, "is_active", cfg.ep_active[r]);
      uvm_config_db#(bit)::set(this, {n, ".mon"}, "check_src_id", cfg.check_src_id[r]);
```
Replace `    vsqr = floonoc_mesh_vsequencer::type_id::create("vsqr", this);` with:
```systemverilog
    if (cfg.has_vsqr) vsqr = floonoc_mesh_vsequencer::type_id::create("vsqr", this);
```
Inside the `hotspot_target` branch, before `hs_mon = ...create`, add:
```systemverilog
        if (!cfg.has_link_mon) begin
          `uvm_fatal("ENV", "the hotspot monitor reads the link tap: it needs cfg.has_link_mon = 1")
        end
```
Replace the last four creates with:
```systemverilog
    uvm_config_db#(bit)::set(this, "sb", "check_hops", cfg.has_link_mon);
    sb  = floonoc_mesh_scoreboard::type_id::create("sb", this);
    cov = floonoc_mesh_cov::type_id::create("cov", this);
    if (cfg.has_link_mon) begin
      link_mon = floonoc_mesh_link_monitor::type_id::create("link_mon", this);
      link_cov = floonoc_mesh_link_cov::type_id::create("link_cov", this);
    end
```
Replace the body of `connect_phase` after `super.connect_phase(phase);` with:
```systemverilog
    for (int unsigned r = 0; r < NumRouters; r++) begin
      ep[r].mon.in_ap.connect(sb.in_imp);
      ep[r].mon.out_ap.connect(sb.out_imp);
      ep[r].mon.out_ap.connect(cov.analysis_export);
      if (hs_mon != null) ep[r].mon.in_ap.connect(hs_mon.in_imp);
      if (vsqr != null)   vsqr.sqr[r] = ep[r].sqr;   // null for a passive port
    end
    if (vsqr != null) vsqr.ready_ctrl = ready_ctrl;
    if (link_mon != null) begin
      link_mon.hop_ap.connect(sb.hop_imp);
      link_mon.hop_ap.connect(link_cov.analysis_export);
    end
```

- [ ] **Step 9: Scoreboard `check_hops`** (`tb/env/floonoc_mesh_scoreboard.sv`)

After `bit trace_en = 1'b0;` add:
```systemverilog

  // RM8 completeness needs the link monitor; off when the env has none.
  bit check_hops = 1'b1;
```
In `build_phase`, add `    void'(uvm_config_db#(bit)::get(this, "", "check_hops", check_hops));`.
In `check_phase`, replace `if (pending_count() == 0 && n_delivered == n_accepted) begin` with `if (check_hops && pending_count() == 0 && n_delivered == n_accepted) begin`.
In `report_phase`, replace the `hops checked=` `uvm_info` (the whole statement) with:
```systemverilog
    if (check_hops) begin
      `uvm_info("SB", $sformatf(
        "hops checked=%0d (XY model predicts %0d) path_violations=%0d",
        n_hops, exp_hop_sum, n_path_violations), UVM_LOW)
    end else begin
      `uvm_info("SB", "hops not checked (no link monitor in this env)", UVM_LOW)
    end
```

- [ ] **Step 10: Gates**

Run:
```bash
make lint-mesh-uvm && make build-mesh && ./scripts/trace_gate.sh check mesh
make run-mesh && msum logs/run_mesh.log | head -2
make run-negative-mesh
```
Expected: `mesh: IDENTICAL (15 lines)`, smoke `matched=30` and `hops checked=40`, and `all 6 fault injections were caught`.

- [ ] **Step 11: Commit**

```bash
git add tb/env/floonoc_mesh_env_cfg.sv tb/env/floonoc_mesh_env.sv tb/env/floonoc_mesh_scoreboard.sv \
  tb/sequences/floonoc_mesh_smoke_seq.sv tb/tests/floonoc_mesh_smoke_test.sv tb/tests/floonoc_mesh_trace_test.sv \
  tb/tests/floonoc_mesh_negative_tests.sv tb/pkg/floonoc_mesh_tb_pkg.sv scripts/run_verilator.sh Makefile
git commit -m "feat(mesh): env cfg (passive ports, optional link tap/vsqr), exact smoke count, NM6

floonoc_mesh_env_cfg selects active/passive and the src_id check per port,
and the link monitor (RM8 completeness follows it) and virtual sequencer.
The smoke test requires n_sent == NumLinks + 7 + num_random and sets
exp_matched from it. NM6 swaps router 0's first dst x/y on the wire: caught
by the stimulus checker while the scoreboard reports mismatched=0."
```

---

### Task 5: Passive smoke (router 0 driven by a wire-level stub)

**Files:**
- Create: `tb/tests/floonoc_mesh_passive_test.sv`
- Modify: `tb/top/tb_top_mesh.sv`, `tb/pkg/floonoc_mesh_tb_pkg.sv`, `Makefile`

- [ ] **Step 1: Write the test** (`tb/tests/floonoc_mesh_passive_test.sv`)

```systemverilog
// -----------------------------------------------------------------------------
// Passive-port smoke, shaped like the system bench of spec Section 9:
// env.ep_0 is UVM_PASSIVE (monitor only) and router 0's Eject port is driven
// by a plain SV stub in tb_top_mesh (+ep0_stub), standing in for a real NI.
// No virtual sequencer and no link tap either (has_vsqr = has_link_mon = 0).
// The stub sends one flit from R0 to every other router; each active port
// sends one flit to R0. The scoreboard must match all 2*(N-1), which proves
// the expectation side works with no driver on a port.
//
// Run: make run-passive-mesh   (= run-mesh TEST=floonoc_mesh_passive_test PLUSARGS=+ep0_stub)
// -----------------------------------------------------------------------------
class floonoc_mesh_passive_test extends floonoc_mesh_smoke_test;

  `uvm_component_utils(floonoc_mesh_passive_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
    exp_matched = int'(2 * (NumRouters - 1));
  endfunction

  virtual function void build_phase(uvm_phase phase);
    floonoc_mesh_env_cfg cfg;
    if (!$test$plusargs("ep0_stub")) begin
      `uvm_fatal("TEST", "floonoc_mesh_passive_test needs +ep0_stub (the tb_top_mesh stub drives router 0)")
    end
    cfg = floonoc_mesh_env_cfg::type_id::create("cfg");
    cfg.ep_active[0] = UVM_PASSIVE;
    cfg.has_vsqr     = 1'b0;
    cfg.has_link_mon = 1'b0;
    uvm_config_db#(floonoc_mesh_env_cfg)::set(this, "env", "cfg", cfg);
    super.build_phase(phase);   // creates env
  endfunction

  virtual task run_stimulus();
    floonoc_port_send_seq  s;
    floonoc_mesh_flit_item item;
    for (int unsigned r = 1; r < NumRouters; r++) begin
      s    = floonoc_port_send_seq::type_id::create($sformatf("to_r0_from_%0d", r));
      item = floonoc_mesh_flit_item::type_id::create($sformatf("p_%0d", r));
      item.src_router = r;
      item.dst_router = 0;
      item.payload    = payload_t'(64'hA5A5_0000_0000_0000 + 64'(r));
      s.items.push_back(item);
      s.start(env.ep[r].sqr);
    end
    // The stub runs on its own; wait until its flits were accepted too.
    wait (env.sb.n_accepted >= unsigned'(exp_matched));
  endtask

  virtual function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    if (env.ep[0].drv != null || env.ep[0].sqr != null || env.ep[0].stim_chk != null) begin
      `uvm_error("TEST", "env.ep_0 is configured passive but built a driver, sequencer or stimulus checker")
    end
    if (env.vsqr != null || env.link_mon != null) begin
      `uvm_error("TEST", "has_vsqr = 0 / has_link_mon = 0 were ignored by the env")
    end
  endfunction

endclass : floonoc_mesh_passive_test
```
Add `` `include "floonoc_mesh_passive_test.sv" `` to `tb/pkg/floonoc_mesh_tb_pkg.sv` after the trace test include. In `Makefile`, after `run-negative-mesh`'s echo line, add:
```make

# Passive-port smoke: env.ep_0 passive, router 0 driven by the tb_top_mesh stub.
run-passive-mesh:
	$(MAKE) run-mesh TEST=floonoc_mesh_passive_test PLUSARGS=+ep0_stub
```

- [ ] **Step 2: Run it with no stub in the top: it must fail**

Run: `make build-mesh && make run-passive-mesh; echo rc=$?`
Expected: `rc` is non-zero and the log has `TEST FAILED`. Nothing drives router 0's input pins, so only N-1 flits are ever accepted and the sequence watchdog reports `forward progress stopped`.

- [ ] **Step 3: Add the stub** (`tb/top/tb_top_mesh.sv`, right after the `gen_ep` loop)

```systemverilog
  // ---------------------------------------------------------------------------
  // +ep0_stub: a wire-level stand-in for a real NI on router 0's Eject port,
  // only for floonoc_mesh_passive_test (which makes env.ep_0 passive, so no
  // UVM driver writes these pins). Sends one flit from R0 to every other
  // router back to back, holding valid/data until ready, and is an always-
  // ready sink. valid_in is set once per flit at the top of the loop and
  // cleared once after it: the same shape as tb_top's eject stub, which stays
  // clear of KI-11 (two NBAs to one variable across a loop back-edge).
  // ---------------------------------------------------------------------------
  initial begin : ep0_stub
    floonoc_mesh_flit_item it;
    if ($test$plusargs("ep0_stub")) begin
      string tn;
      if (!$value$plusargs("UVM_TESTNAME=%s", tn) || tn != "floonoc_mesh_passive_test") begin
        $fatal(1, "+ep0_stub drives router 0's Eject pins and is only valid with +UVM_TESTNAME=floonoc_mesh_passive_test (got '%s')", tn);
      end
      pif[0].valid_in  = 1'b0;
      pif[0].data_in   = '0;
      pif[0].ready_out = 1'b1;
      wait (rst_n === 1'b1);
      @(posedge clk);
      for (int unsigned d = 1; d < NumRouters; d++) begin
        it = new($sformatf("stub_%0d", d));
        it.src_router = 0;
        it.dst_router = d;
        it.payload    = payload_t'(64'h5700_0000_0000_0000 + 64'(d));
        it.prepare();
        pif[0].valid_in <= 1'b1;
        pif[0].data_in  <= it.as_flit();
        do @(posedge clk); while (!(pif[0].valid_in === 1'b1 && pif[0].ready_in === 1'b1));
      end
      pif[0].valid_in <= 1'b0;
    end
  end
```

- [ ] **Step 4: Passive smoke passes**

Run: `make build-mesh && make run-passive-mesh && msum logs/run_floonoc_mesh_passive_test.log | head -2`
Expected: `mesh run PASS`, `[SB] accepted=6 delivered=6 matched=6 mismatched=0 pending=0`, and `[SB] hops not checked (no link monitor in this env)`.

- [ ] **Step 5: Everything else still green**

Run: `make run-mesh && make run-negative-mesh && ./scripts/trace_gate.sh check mesh`
Expected: PASS, `all 6 fault injections were caught`, and `mesh: IDENTICAL (15 lines)`.

- [ ] **Step 6: Commit**

```bash
git add tb/tests/floonoc_mesh_passive_test.sv tb/top/tb_top_mesh.sv tb/pkg/floonoc_mesh_tb_pkg.sv Makefile
git commit -m "test(mesh): passive-port smoke with a wire-level stub on router 0

env.ep_0 passive, no virtual sequencer, no link tap (the system-bench
shape); a plain SV injector drives router 0. The scoreboard matches all
2*(N-1) flits with no driver on that port."
```

---

### Task 6: Mesh ladder

Spec Section 5: one new shape per rung, stop at the first failure.

**Files:**
- Create: `tb/tests/floonoc_mesh_ladder_tests.sv`
- Modify: `tb/pkg/floonoc_mesh_tb_pkg.sv`, `scripts/run_verilator.sh`, `scripts/run_ladder.sh`, `Makefile`

- [ ] **Step 1: Write the rungs** (`tb/tests/floonoc_mesh_ladder_tests.sv`)

```systemverilog
// -----------------------------------------------------------------------------
// Mesh ladder (tb_top_mesh). Each rung adds one shape over the rung below;
// scripts/run_ladder.sh mesh runs them in order and stops at the first
// failure. Rungs 6-8 are existing tests (passive smoke, smoke, hotspot
// ring+fill), then NM1-NM6. Every rung sets exp_matched, so "passed with
// fewer flits than intended" is a failure.
// -----------------------------------------------------------------------------
class floonoc_mesh_rung_base extends floonoc_mesh_smoke_test;

  `uvm_component_utils(floonoc_mesh_rung_base)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  protected function floonoc_mesh_flit_item mk(int unsigned src, int unsigned dst, int unsigned k);
    floonoc_mesh_flit_item it = floonoc_mesh_flit_item::type_id::create($sformatf("rung_%0d", k));
    it.src_router = src;
    it.dst_router = dst;
    it.payload    = payload_t'(64'hBEEF_0000_0000_0000 + 64'(k));
    return it;
  endfunction

  // One item on its source router's agent, blocking until accepted.
  protected task send(floonoc_mesh_flit_item it);
    floonoc_port_send_seq s = floonoc_port_send_seq::type_id::create({"send_", it.get_name()});
    s.items.push_back(it);
    s.start(env.ep[it.src_router].sqr);
  endtask

  protected function void expect_hops(int unsigned n);
    if (env.sb.n_hops != n) begin
      `uvm_error("RUNG", $sformatf("observed %0d link hops, expected %0d", env.sb.n_hops, n))
    end
  endfunction

endclass : floonoc_mesh_rung_base


// Rung 1: the mesh item and the ID helpers, no traffic. Shapes: subclass of
// the VIP item, post_randomize -> prepare, inherited do_copy, package helpers.
class floonoc_mesh_rung1_item_test extends floonoc_mesh_rung_base;

  `uvm_component_utils(floonoc_mesh_rung1_item_test)

  int unsigned n_checks;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    exp_matched = 0;
  endfunction

  function void check(bit ok, string what);
    n_checks++;
    if (!ok) `uvm_error("RUNG", {"check failed: ", what})
  endfunction

  virtual task run_stimulus();
    floonoc_mesh_flit_item it, d, c;
    floonoc_flit_item      b;
    uvm_object             o;
    xy_id_t                id;
    // Randomized items: constraint holds and wire fields follow.
    it = floonoc_mesh_flit_item::type_id::create("it");
    for (int k = 0; k < 200; k++) begin
      if (!it.randomize()) `uvm_fatal("RUNG", "randomize() failed")
      check(it.src_router < NumRouters && it.dst_router < NumRouters && it.src_router != it.dst_router,
            "c_legal_route holds");
      check(it.src_id == router_id(it.src_router) && it.dst_id == router_id(it.dst_router),
            "post_randomize fills src_id/dst_id");
      check(it.in_port == it.src_router, "in_port is the source router (port_idx in the mesh)");
      check(id_in_mesh(it.src_id) && id_in_mesh(it.dst_id), "randomized IDs are inside the mesh");
    end
    // Directed item: prepare() fills it, twice is harmless.
    d = floonoc_mesh_flit_item::type_id::create("d");
    d.src_router = NumRouters - 1;
    d.dst_router = 0;
    d.prepare();
    d.prepare();
    check(d.src_id == router_id(NumRouters - 1) && d.dst_id == router_id(0) && d.in_port == NumRouters - 1,
          "prepare() is idempotent and fills the wire fields");
    // Clone keeps both layers; identity is same_flit, across types too.
    o = d.clone();
    check($cast(c, o), "clone of a mesh item is a mesh item");
    if (c != null) begin
      check(c.src_router == d.src_router && c.dst_router == d.dst_router, "clone keeps src/dst_router");
      check(c.same_flit(d) && c.in_port == d.in_port, "clone keeps the base fields");
    end
    b = floonoc_flit_item::type_id::create("b");
    b.from_flit(d.as_flit(), d.src_router, 1'b0, 1'b0, "R?");
    check(d.same_flit(b), "an observed base item of the same flit is same_flit");
    // Helpers.
    for (int unsigned r = 0; r < NumRouters; r++) begin
      check(router_of(router_id(r)) == r, $sformatf("router_of(router_id(%0d))", r));
      check(hops_between(router_id(r), router_id(r)) == 0, "zero hops to itself");
    end
    check(hops_between(router_id(0), router_id(NumRouters - 1)) == MeshDiameter,
          "corner to corner is the diameter");
    id = router_id(0);
    id.port_id = 1'b1;
    check(!id_in_mesh(id), "port_id 1 is not an endpoint (one endpoint per router)");
    `uvm_info("RUNG", $sformatf("%0d item/helper checks", n_checks), UVM_LOW)
  endtask

endclass : floonoc_mesh_rung1_item_test


// Rung 2: one flit, one hop (R(0,0) -> R(1,0), East).
class floonoc_mesh_rung2_one_hop_test extends floonoc_mesh_rung_base;
  `uvm_component_utils(floonoc_mesh_rung2_one_hop_test)
  function new(string name, uvm_component parent); super.new(name, parent); exp_matched = 1; endfunction
  virtual task run_stimulus();
    send(mk(router_idx(0, 0), router_idx(1, 0), 0));
  endtask
  virtual function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    expect_hops(1);
  endfunction
endclass : floonoc_mesh_rung2_one_hop_test


// Rung 3: one flit, two hops with an X-then-Y turn (R(0,0) -> R(1,1)).
class floonoc_mesh_rung3_two_hops_test extends floonoc_mesh_rung_base;
  `uvm_component_utils(floonoc_mesh_rung3_two_hops_test)
  function new(string name, uvm_component parent); super.new(name, parent); exp_matched = 1; endfunction
  virtual task run_stimulus();
    send(mk(router_idx(0, 0), router_idx(1, 1), 0));
  endtask
  virtual function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    expect_hops(2);
  endfunction
endclass : floonoc_mesh_rung3_two_hops_test


// Rung 4: every directed link once (smoke phase A only), serial.
class floonoc_mesh_rung4_every_link_test extends floonoc_mesh_rung_base;
  `uvm_component_utils(floonoc_mesh_rung4_every_link_test)
  function new(string name, uvm_component parent); super.new(name, parent); exp_matched = int'(NumLinks); endfunction
  virtual task run_stimulus();
    floonoc_mesh_smoke_seq seq = floonoc_mesh_smoke_seq::type_id::create("seq");
    seq.links_only = 1'b1;
    run_smoke_seq(seq);
  endtask
  virtual function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    expect_hops(NumLinks);
  endfunction
endclass : floonoc_mesh_rung4_every_link_test


// Rung 5: two routers inject in the same cycle on disjoint paths
// (R(0,0) -> R(1,0) and R(X-1,Y-1) -> R(X-2,Y-1)); both must be accepted on
// the same clock edge.
class floonoc_mesh_rung5_parallel_test extends floonoc_mesh_rung_base;
  `uvm_component_utils(floonoc_mesh_rung5_parallel_test)
  function new(string name, uvm_component parent); super.new(name, parent); exp_matched = 2; endfunction
  virtual task run_stimulus();
    floonoc_mesh_flit_item a = mk(router_idx(0, 0), router_idx(1, 0), 0);
    floonoc_mesh_flit_item b = mk(router_idx(MeshX - 1, MeshY - 1), router_idx(MeshX - 2, MeshY - 1), 1);
    // After reset every driver is idle in get_next_item; align to an edge.
    wait (env.vsqr.vif.rst_n === 1'b1);
    repeat (3) @(posedge env.vsqr.vif.clk);
    fork
      send(a);
      send(b);
    join
    if (a.accept_time != b.accept_time) begin
      `uvm_error("RUNG", $sformatf("started in the same cycle but accepted at t=%0t and t=%0t",
                                   a.accept_time, b.accept_time))
    end else begin
      `uvm_info("RUNG", $sformatf("both accepted at t=%0t", a.accept_time), UVM_LOW)
    end
  endtask
endclass : floonoc_mesh_rung5_parallel_test
```
Add `` `include "floonoc_mesh_ladder_tests.sv" `` to `tb/pkg/floonoc_mesh_tb_pkg.sv` after the passive test include.

- [ ] **Step 2: `run-mesh-test` helper** (`scripts/run_verilator.sh`, a new case right after `run-mesh)` ... `;;`)

```bash
  run-mesh-test)
    # Ladder helper: run-mesh for the test named on the command line.
    MESH_TEST="${2:?usage: run-mesh-test <test> [+plusargs]}"
    export MESH_TEST
    shift 2
    exec "$0" run-mesh "$@"
    ;;
```
Add `#   run_verilator.sh run-mesh-test <test> [+plusargs] - run-mesh for one named test (ladder)` to the usage comment block at the top.

- [ ] **Step 3: Ladder runner** (`scripts/run_ladder.sh`)

In the header comment add `#   run_ladder.sh mesh     - tb_top_mesh (size from MESH_X/MESH_Y, default 2x2)`. Replace both `unit|router` usage strings with `unit|router|mesh`. Before the `*)` case add:

```bash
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
      "floonoc_mesh_hotspot_test:+hs_mode=ring +hs_fill"
    make run-negative-mesh
    ;;
```
(`$plus` is passed unquoted by `run_rungs`, so `+hs_mode=ring +hs_fill` becomes two plusargs.)

`Makefile`, after `ladder-router`:
```make

ladder-mesh:
	./scripts/run_ladder.sh mesh
```

- [ ] **Step 4: Run the ladder**

Run: `make ladder-mesh`
Expected: `[ladder] mesh: all 8 rungs PASS`, then `all 6 fault injections were caught`.
- Rung 1 logs its check count, and its active ports print `stimulus checker compared nothing` warnings (no traffic, expected).
- Rung 5 logs `both accepted at t=`.
- The hotspot rung prints idle-checker warnings for routers that are not sources.

- [ ] **Step 5: Each traffic rung really checks its shape** (mutation)

Temporarily change rung 3's `expect_hops(2)` to `expect_hops(3)`.
Run: `make build-mesh && ./scripts/run_verilator.sh run-mesh-test floonoc_mesh_rung3_two_hops_test; grep 'observed 2 link hops, expected 3' logs/run_floonoc_mesh_rung3_two_hops_test.log`
Expected: `mesh run FAILED`, and the grep matches. Revert the change. Then temporarily make rung 5's `b` start one cycle late: add `@(posedge env.vsqr.vif.clk);` as the first statement of a `begin ... end` around `send(b)`. Rebuild and run it.
Expected: `started in the same cycle but accepted at`. Revert, then run `make build-mesh`.

- [ ] **Step 6: Commit**

```bash
git add tb/tests/floonoc_mesh_ladder_tests.sv tb/pkg/floonoc_mesh_tb_pkg.sv scripts/run_verilator.sh scripts/run_ladder.sh Makefile
git commit -m "test(mesh): mesh ladder, 8 rungs + NM1-NM6

Item/helper checks, one hop, two hops, every link, two routers in the same
cycle, passive port, smoke, hotspot ring+fill. make ladder-mesh; stops at
the first failing rung."
```

---

### Task 7: 5x5, docs, spec sync

**Files:**
- Modify: `docs/verification_plan.md`, `docs/uvm_coverage.md`, `docs/known_issues.md`, `docs/compatibility.md`, `README.md`, `docs/superpowers/specs/2026-10-31-shared-vip-design.md`

- [ ] **Step 1: 5x5 acceptance**

Run:
```bash
make ladder-mesh MESH_X=5 MESH_Y=5
msum logs/run_mesh_5x5.log | head -3
diff <(grep 'uvm_test_top.*\[LAT\]' logs/baseline/mesh5_hotspot_ring_fill_sp2.log | sed 's/.*\[LAT\]//') \
     <(grep 'uvm_test_top.*\[LAT\]' logs/run_floonoc_mesh_hotspot_test_5x5.log | sed 's/.*\[LAT\]//') && echo HOTSPOT-LAT-IDENTICAL
msum logs/run_floonoc_mesh_passive_test_5x5.log | head -1
```
Expected:
- `all 8 rungs PASS` and `all 6 fault injections were caught` at 5x5.
- Smoke `accepted=102 delivered=102 matched=102`, `hops checked=188 (XY model predicts 188)`, and `link_cg coverage = 100.0% (80 links)`.
- `HOTSPOT-LAT-IDENTICAL`: only the target ejects and its ready is held, then 100%, so the hotspot latency doesn't depend on the drivers' random stream. A difference here is a real behavior change: stop and report it.
- Passive `matched=48`.

Then rebuild the 2x2 default and re-check the router side, which SP2 touched only in Task 2:
`make build-mesh && make ladder-mesh && make ladder-unit && make ladder-router && ./scripts/trace_gate.sh check`
Expected: mesh 8/8 + 6/6, unit 8/8, router 7/7 + 4/4, and `router: IDENTICAL (10 lines)`.

- [ ] **Step 2: Docs**

Find every stale mention: `grep -rn -E 'floonoc_mesh_uvm_pkg|floo_tb_mesh_types_pkg|floonoc_mesh_agent|env\.agent|drv_<r>|sqr_<r>|NM1–NM5|NM1-NM5|5 fault' README.md docs/*.md`. Fix each hit:
- `README.md` mesh section: the package is `floonoc_mesh_tb_pkg` on the shared VIP; `make run-negative-mesh` now has 6 fault injections; add `make run-passive-mesh` (passive port + stub) and `make ladder-mesh` (8 rungs + NM1-NM6).
- `docs/verification_plan.md`:
  - The mesh agent paragraph (~line 127): one shared `floonoc_port_agent` per router (`env.ep_<r>`: `.sqr`, `.drv`, `.mon`, `.stim_chk`) under a virtual sequencer.
  - NM3 row: `env.ep_*.drv`.
  - Add the NM6 row after NM5:
    `| NM6 | Router 0's first flit driven with dst x/y swapped while sent_ap publishes the intent | corrupt_encode_idx (config_db, env.ep_0.drv) | per-agent stimulus checker (intent vs wire); the scoreboard stays blind | stimulus mismatch at port 0 + matched=N mismatched=0 | **passing** (caught) |`
  - Add a requirement row after RM10:
    `| RM11 | What each active endpoint drove equals what its sequence intended (A8 on monitor-fed scoreboards) | every flit on every active port | floonoc_stim_checker in each ep_<r> | NM6 |`
  - Add a "Mesh ladder" table (the 8 rungs of Task 6 with one line each) after the mesh negative tests, plus one line for the passive smoke (`floonoc_mesh_passive_test`).
- `docs/uvm_coverage.md`: replace the rows at ~159-166 that name `floonoc_mesh_agent`, `drv_<r>`, `env.agent.drv_*` and `drv_<r>.sent_ap → sb.in_imp` with:
  - `| shared per-port agent (is_active) | floonoc_port_agent ep_<r> (port_idx = router) | reuse under a system TB; passive builds the monitor only |`
  - `| uvm_config_db per instance | env → ep_<r> port_idx, exp_src_id, port_name | identical components, per-port identity |`
  - `| config_db glob (env.ep_*.drv) | NM3 ready_pct, ready_ctrl | one knob reaching every endpoint driver |`
  - `| instance factory override | floonoc_port_driver → floonoc_mesh_port_driver at ep_*.drv | bench flavour of a shared component |`
  - `| several analysis ports into one imp | every ep_<r>.mon.in_ap → sb.in_imp | expectations from the wire |`
  - `| uvm_agent is_active via config_db enum | floonoc_mesh_env_cfg.ep_active | floonoc_mesh_passive_test |`
- `docs/known_issues.md` KI-9: change "The single-router env (`floonoc_router_env_cfg`) can run any port passive" to name both envs (`floonoc_router_env_cfg.port_active`, `floonoc_mesh_env_cfg.ep_active`), and add: "Mesh: NM6 proves the active case; `floonoc_mesh_passive_test` runs `ep_0` passive with a wire-level stub."
- `docs/compatibility.md` mesh section: replace the numbers with this run's results:
  - 2x2 smoke, plus the T3 note that `[LAT]`/`flit_cg` moved with the new random stream;
  - 5x5 smoke and hotspot;
  - NM1-NM6;
  - passive 6/6 (2x2) and 48/48 (5x5);
  - the mesh ladder.

  Re-run `make cov-mesh` for the functional/assertion/line numbers you quote.

- [ ] **Step 3: Spec sync** (`docs/superpowers/specs/2026-10-31-shared-vip-design.md`)

- Section 3 "Mesh bench": replace `(\`docs/superpowers/plans/2026-10-31-sp2-mesh-on-shared-agent.md, placeholder\`) rebased onto the shared package.` with `implemented by \`docs/superpowers/plans/2026-10-31-sp2-mesh-on-shared-agent.md\`.`
- Section 4 SP2: replace `Plan status: **placeholder only, not planned, not implemented** —` and the parenthesis up to `after SP1 is merged).` with `Plan: \`docs/superpowers/plans/2026-10-31-sp2-mesh-on-shared-agent.md\` (implemented).`
- Section 5 unit ladder item 3: replace `(Deferred to SP2, which creates the mesh item; SP1's rung 3 tests the router item instead.)` with `(The mesh item's checks run as mesh ladder rung 1: the unit top is built with the router config. SP1's unit rung 3 tests the router item.)`
- Append a section `## SP2 deviations` after `## SP1 deviations`, listing deviations 1-9 from the top of this plan in one line each, with the pointer: "authoritative list: the 'Deviations from the spec' section of the SP2 plan".

- [ ] **Step 4: Commit**

```bash
git add README.md docs/verification_plan.md docs/uvm_coverage.md docs/known_issues.md docs/compatibility.md \
  docs/superpowers/specs/2026-10-31-shared-vip-design.md
git commit -m "docs: mesh on the shared VIP; NM6, passive smoke, mesh ladder; SP2 deviations"
```

- [ ] **Step 5: Local notes (not committed)**

Add a dated block at the top of `CLAUDE.md`:
- SP2 is done on `refactor/sp2-mesh-shared-agent` (commit list), not merged;
- the Verilator numbers (2x2, 5x5, hotspot, passive, ladder);
- the baselines in `logs/baseline/` (`mesh_trace*`, `mesh_smoke_sp2*`, `mesh5_*_sp2`);
- `local-notes/run_xezim_mesh.sh` has a stale file list: rebuild it from `TB_MESH_SOURCES` before the xezim bug hunt;
- next is the xezim bug hunt per spec Section 4: unit, router, then mesh ladder, bottom-up.

---

## Self-review (done while writing)

- **Spec coverage (SP2 items):**
  - common package configured for the mesh (T1);
  - mesh item as a subclass with router indices as functions of the IDs (T1 helpers, T3 item and consumers);
  - shared port agent per Eject port with `port_vif` at `ep_<r>.*` (T3);
  - monitor-fed scoreboard (T3);
  - RM8 on `xy_out_port` (T1);
  - stimulus checker on active ports plus NM6, with the scoreboard shown blind (T3 agent, T4 test);
  - env cfg (per-port active/passive, `check_src_id`, `has_link_mon`, `has_vsqr`) (T4);
  - passive smoke with `+ep0_stub` (T5);
  - mesh ladder per Section 5 (T6);
  - 5x5 and hotspot ring+fill (T6, T7);
  - known limits of passive ports (T7, KI-9).
- **Hand-off table rows:**
  - `floonoc_port_if` / `floonoc_port_agent` / stim checker / `port_vif` (T3);
  - subclass item (T3);
  - `floo_tb_common_pkg` + mesh package (T1);
  - `xy_out_port` in RM8 (T1);
  - stim checker wired, NM6 (T3, T4);
  - baselines in `logs/baseline/` (T0);
  - `src_id`/`dst_id` as wire fields with router indices derived (T1, T3);
  - `ready_now()` subclass (T3);
  - `hdr_malformed` as a mesh-side check (T3, deviation 3);
  - `exp_src_id` = `router_id(r)` (T3);
  - `MON_HDR`: no knob needed, since mesh items drive exactly `as_flit()`'s fields; a real NI bench adds `check_hdr` (spec Section 9, not SP2);
  - mesh ladder (T6);
  - Verilator only (whole plan);
  - `dir_name(port_idx)` labels (T2);
  - driver `in_port == port_idx` (T3 `prepare()`).
- **Placeholder scan:** no TBD/TODO. Docs steps give the exact rows to add and a grep to find every stale line.
- **Names used consistently:**
  - packages: `floo_tb_mesh_pkg` (`router_id`, `router_of`, `id_in_mesh`, `hops_between`, `exp_path`, `NumLinks`, `MeshDiameter`) and `floonoc_mesh_tb_pkg`;
  - `floonoc_mesh_flit_item` (`src_router`, `dst_router`, `prepare`, `exp_hops`);
  - `floonoc_mesh_port_driver` (`ready_ctrl`, `ready_now`);
  - `floonoc_mesh_env` (`cfg`, `ep[]`, `sb`, `cov`, `link_mon`, `link_cov`, `vsqr`, `ready_ctrl`, `hs_mon`);
  - `floonoc_mesh_env_cfg` (`ep_active`, `check_src_id`, `has_link_mon`, `has_vsqr`);
  - scoreboard knobs `trace_en`, `check_hops`;
  - smoke sequence `n_sent`, `links_only`, `expected_sends()`;
  - smoke test `exp_matched`, `run_smoke_seq()`;
  - config keys `port_vif`, `port_idx`, `is_active`, `exp_src_id`, `check_src_id`, `port_name`, `ready_ctrl`, `mesh_vif`, `link_vif`, `hotspot_target`, `trace_en`, `check_hops`, `corrupt_encode_idx`, `ready_pct`;
  - agent paths `env.ep_<r>`;
  - scripts `trace_gate.sh record|check [router|mesh]`, `run-mesh-test`, `run-neg-mesh <test> <re> [<re2>]`, `run_ladder.sh mesh`;
  - make targets `run-passive-mesh`, `ladder-mesh`.
- **Risk notes for the implementer:**
  - T3 is one large commit because no intermediate state compiles; the exact mesh trace gate is its safety net.
  - T3's random-smoke `[LAT]`/`[COV]` may move (new component names change process seeding). That's reported, not gated.
  - The 5x5 hotspot `[LAT]` is deterministic and IS gated (T7 Step 1).
