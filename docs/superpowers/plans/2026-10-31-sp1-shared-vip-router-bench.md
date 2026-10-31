# SP1 — Shared VIP Foundation + Router Bench Migration — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build the shared VIP (common types package, flit item family, XY model, per-port agent with stimulus checker) and rebuild the single-router bench on it, with multiple flits in flight, a unit ladder and a router ladder — all green on Verilator.

**Architecture:** `floo_tb_common_pkg` (types + `xy_out_port`) and `floonoc_vip_pkg` (item, port interface, driver, monitor, agent, stimulus checker, send sequence) are bench-neutral. The router bench becomes `floonoc_router_env` = 5 `floonoc_port_agent`s + monitor-fed scoreboard + coverage + virtual sequencer. A behavior-neutral restructure is proven first with an exact transaction-trace diff; concurrency is added afterwards with semantic gates.

**Tech Stack:** SystemVerilog, UVM 1800.2-2017-1.0, Verilator 5.052, make + `scripts/run_verilator.sh`.

**Spec:** `docs/superpowers/specs/2026-10-31-shared-vip-design.md` (approved). **Verilator only** — no xezim steps (spec Section 4, xezim policy).

**Branch:** `refactor/mesh-endpoint-agents` (already holds the spec commits). Work in the main checkout (the bench needs gitignored `rtl_or_vendor/`, `build/`).

**Commit rule:** public repo — commit messages carry NO `Claude-Session:` trailer and no claude.ai links.

**Before every make / script command:**
```bash
export UVM_HOME=/Users/chenbh/verification/uvm/1800.2-2017-1.0
cd /Users/chenbh/verification/FlooNOC-verif
```

**The mesh bench is NOT touched in SP1** (it keeps `floo_tb_mesh_types_pkg` and its own agent until SP2). It must still pass at the end (Task 6).

---

## Deviations from the spec (decided while planning, recorded here and in Task 6's spec update)

1. **Base item carries raw wire IDs** (`src_id`, `dst_id` of type `xy_id_t`), not "src x/y". The router bench puts the source *port number* in `hdr.src_id`; the mesh puts *coordinates* there. Each bench interprets `src_id`; the base class does not.
2. **Identity is `same_flit()`, not `compare()`.** UVM's default comparer has `check_type = 1`, so `compare()` between a router-subclass intent and a base-class monitor item always miscompares (`uvm_comparer.svh` ~475). The stimulus checker and scoreboard call `same_flit()`.
3. **Monitor source check is data-driven:** config `exp_src_id` (+ `check_src_id`) instead of a bench-specific rule.
4. **`hdr_malformed` is not in the base item** (YAGNI for the router bench, where every 2-bit coordinate is legal). SP2 re-adds an out-of-mesh check on the mesh side.
5. **Router position stays the package constants** `RouterX/RouterY`; no `my_x/my_y` config (only needed by the deferred vertical reuse).
6. **Driver hook for SP2:** `ready_now()` virtual function (default: `$urandom_range(99) < ready_pct`) so SP2's mesh driver can add the hold/override control by subclassing.

## File structure

| File | Status | Responsibility |
|---|---|---|
| `tb/pkg/floo_tb_common_pkg.sv` | create | Bench-neutral types (`flit_t`, `xy_id_t`, ...), `NumPorts`, `xy_out_port`, `dir_name` |
| `tb/pkg/floo_tb_router_pkg.sv` | create | Router-only constants (`RouterX/Y`, FIFO depths), `exp_out_port`, `port_tag`/`tag_port`, `port_agent_name` |
| `tb/pkg/floo_tb_types_pkg.sv` | delete | Replaced by the two above |
| `tb/interfaces/floonoc_port_if.sv` | create | One port, both directions, no index |
| `tb/interfaces/floonoc_router_if.sv` | delete | Replaced by 5 `floonoc_port_if`s |
| `tb/vip/floonoc_flit_item.sv` | create | Base item: wire fields, `as_flit`/`from_flit`, `same_flit`, copy |
| `tb/vip/floonoc_port_driver.sv` | create | Drives one port; `sent_ap`; N4 knob; `ready_now()` hook |
| `tb/vip/floonoc_port_monitor.sv` | create | Watches one port; `in_ap`/`out_ap`; stamps times; `exp_src_id` check |
| `tb/vip/floonoc_stim_checker.sv` | create | Intent vs wire, in order, both sides queued |
| `tb/vip/floonoc_port_agent.sv` | create | Monitor always; sqr+drv+stim_chk when active |
| `tb/vip/floonoc_port_send_seq.sv` | create | Sends a list of items on one port sequencer |
| `tb/vip/floonoc_vip_pkg.sv` | create | Package including the above |
| `tb/sequences/floonoc_router_flit_item.sv` | create | Router stimulus subclass (rand `src_port`, `dst_x/y`, legality) |
| `tb/sequences/floonoc_flit_item.sv` | delete | Replaced by base + router subclass |
| `tb/agents/floonoc_driver.sv`, `floonoc_monitor.sv`, `floonoc_agent.sv` | delete | Replaced by VIP |
| `tb/sequences/floonoc_router_vsequencer.sv` | create | 5 port sequencers + clock vif |
| `tb/sequences/floonoc_smoke_seq.sv` | rewrite | Virtual sequence: directed, random, (Task 5) concurrent |
| `tb/env/floonoc_router_env_cfg.sv` | create | Per-port active/passive |
| `tb/env/floonoc_env.sv` | delete | Replaced by `floonoc_router_env.sv` |
| `tb/env/floonoc_router_env.sv` | create | 5 port agents + sb + cov + vsqr |
| `tb/env/floonoc_scoreboard.sv` | modify | Monitor-fed; port from `in_port` / `tag_port(src_id)`; trace knob |
| `tb/coverage/floonoc_cov.sv` | modify | Samples the base item |
| `tb/tests/floonoc_smoke_test.sv` | modify | `run_stimulus()`, `exp_matched`, router env |
| `tb/tests/floonoc_negative_tests.sv` | modify | Paths; N4 caught by the stim checker |
| `tb/tests/floonoc_trace_test.sv` | create (Task 0) | Deterministic transaction trace for the exact-diff gate |
| `tb/tests/floonoc_router_ladder_tests.sv` | create | Router ladder rungs 1–6 |
| `tb/pkg/floonoc_uvm_pkg.sv` → `tb/pkg/floonoc_router_tb_pkg.sv` | rename + modify | Router bench package |
| `tb/pkg/floonoc_unit_tb_pkg.sv`, `tb/tests/floonoc_unit_tests.sv`, `tb/top/tb_top_unit.sv` | create | Unit ladder (no DUT) |
| `tb/top/tb_top.sv`, `tb/top/lint_wrapper.sv`, `tb/assertions/floonoc_router_sva.sv` | modify | New packages / port interfaces |
| `config/verilator.f` | modify | `+incdir+tb/vip` |
| `scripts/run_verilator.sh`, `Makefile` | modify | Source lists, `run-test`, `build-unit`/`run-unit`, ladder targets, N4 regex |
| `scripts/trace_gate.sh`, `scripts/run_ladder.sh` | create | Exact-diff gate; ladder runner |
| docs (`verification_plan.md`, `uvm_coverage.md`, `known_issues.md`, `compatibility.md`), spec | modify | Task 6 |

---

### Task 0: Deterministic trace gate + baselines (on the CURRENT bench)

Adds a trace test to today's bench so the restructure can be proven behavior-neutral by an exact diff. Directed flits only, every output always ready → no randomness.

**Files:**
- Modify: `tb/env/floonoc_scoreboard.sv`, `tb/tests/floonoc_smoke_test.sv`, `tb/pkg/floonoc_uvm_pkg.sv`, `scripts/run_verilator.sh`
- Create: `tb/tests/floonoc_trace_test.sv`, `scripts/trace_gate.sh`

- [ ] **Step 1: Scoreboard trace knob** (`tb/env/floonoc_scoreboard.sv`)

Add after `int corrupt_route_idx   = -1;`:
```systemverilog
  // Trace gate (floonoc_trace_test only): one [TRACE] line per matched flit,
  // in a format that does not depend on the item class, so the trace before
  // and after a refactor can be diffed exactly (scripts/trace_gate.sh).
  bit trace_en = 1'b0;
```
In `build_phase`, after the two `corrupt_*` gets:
```systemverilog
    void'(uvm_config_db#(bit)::get(this, "", "trace_en", trace_en));
```
In `write_out`, replace the final `n_matched++;` with:
```systemverilog
    if (trace_en) begin
      `uvm_info("TRACE", $sformatf("t=%0t in=%0d out=%0d dst=(%0d,%0d) payload=0x%016h",
                $time, t.src_port, t.out_port, t.dst_x, t.dst_y, t.payload), UVM_LOW)
    end
    n_matched++;
```

- [ ] **Step 2: `run_stimulus()` hook in the smoke test** (`tb/tests/floonoc_smoke_test.sv`)

Add before `run_phase`:
```systemverilog
  // The stimulus. Derived tests override only this; watchdogs, drain and the
  // PASS criteria in run_phase/report_phase are shared.
  virtual task run_stimulus();
    floonoc_smoke_seq seq;
    seq = floonoc_smoke_seq::type_id::create("seq");
    seq.start(env.agent.sqr);
  endtask
```
In `run_phase`: delete the `floonoc_smoke_seq seq;` declaration and the line `seq = floonoc_smoke_seq::type_id::create("seq");`, and replace `seq.start(env.agent.sqr);` with `run_stimulus();`.

- [ ] **Step 3: Create `tb/tests/floonoc_trace_test.sv`**

```systemverilog
// -----------------------------------------------------------------------------
// Trace gate test: directed flits only, every output ready every cycle, and a
// [TRACE] line per matched flit (time, input, output, destination, payload).
// Deterministic by construction, so scripts/trace_gate.sh can diff it exactly
// against logs/baseline/router_trace.txt to prove a refactor changed nothing.
// -----------------------------------------------------------------------------
class floonoc_trace_test extends floonoc_smoke_test;

  `uvm_component_utils(floonoc_trace_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    uvm_config_db#(bit)::set(this, "env.sb", "trace_en", 1'b1);
    uvm_config_db#(int)::set(this, "env.agent.drv", "ready_pct", 100);
  endfunction

  virtual task run_stimulus();
    floonoc_smoke_seq seq;
    seq = floonoc_smoke_seq::type_id::create("seq");
    seq.num_random = 0;
    seq.start(env.agent.sqr);
  endtask

endclass : floonoc_trace_test
```
In `tb/pkg/floonoc_uvm_pkg.sv` add `` `include "floonoc_trace_test.sv" `` after `` `include "floonoc_negative_tests.sv" ``.

- [ ] **Step 4: `run-test` case in `scripts/run_verilator.sh`**

Add to the header comment list: `#   run_verilator.sh run-test <test> [+plusargs] - run any positive router test (expects PASS)`.
Add this case right after the `run)` case (before `run-neg)`):
```bash
  run-test)
    TESTNAME="${2:?usage: run-test <testname> [+plusargs]}"
    shift 2
    RUN_LOG="logs/run_$TESTNAME.log"
    export COV_FILE="logs/coverage_$TESTNAME.dat"
    if do_sim fst "$TESTNAME" "$RUN_LOG" "$@"; then :; else
      echo "[verilator] run-test FAILED (simulator exit $?, log: $RUN_LOG)" >&2
      exit 1
    fi
    if ! grep -q '^UVM_ERROR :    0$' "$RUN_LOG" || \
       ! grep -q '^UVM_FATAL :    0$' "$RUN_LOG" || \
       ! grep -q 'TEST PASSED' "$RUN_LOG"; then
      echo "[verilator] run-test FAILED: $TESTNAME has UVM errors or no PASS banner (log: $RUN_LOG)" >&2
      exit 1
    fi
    echo "[verilator] run-test PASS: $TESTNAME (log: $RUN_LOG)"
    ;;
```

- [ ] **Step 5: Create `scripts/trace_gate.sh`**

```bash
#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# Exact-diff gate for behavior-neutral refactors of the router bench.
#   trace_gate.sh record   - run floonoc_trace_test, save logs/baseline/router_trace.txt
#   trace_gate.sh check    - run it again and diff against the baseline
# Lines are sorted so that same-timestep events reported by different monitor
# processes cannot reorder the file; every line carries its own timestamp, so
# sorting loses no information.
# -----------------------------------------------------------------------------
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
mode="${1:?usage: trace_gate.sh record|check}"
./scripts/run_verilator.sh run-test floonoc_trace_test
extract() { grep '\[TRACE\]' logs/run_floonoc_trace_test.log | sed 's/.*\[TRACE\] //' | sort; }
mkdir -p logs/baseline
case "$mode" in
  record)
    extract > logs/baseline/router_trace.txt
    grep '\[SB\] accepted' logs/run_floonoc_trace_test.log | sed 's/.*\[SB\] //' > logs/baseline/router_trace_sb.txt
    echo "[trace_gate] recorded $(wc -l < logs/baseline/router_trace.txt) trace lines"
    ;;
  check)
    extract > logs/trace_now.txt
    grep '\[SB\] accepted' logs/run_floonoc_trace_test.log | sed 's/.*\[SB\] //' > logs/trace_now_sb.txt
    if diff logs/baseline/router_trace.txt logs/trace_now.txt && \
       diff logs/baseline/router_trace_sb.txt logs/trace_now_sb.txt; then
      echo "[trace_gate] IDENTICAL ($(wc -l < logs/trace_now.txt) lines)"
    else
      echo "[trace_gate] DIFFERENT — the change is not behavior-neutral" >&2
      exit 1
    fi
    ;;
  *) echo "usage: trace_gate.sh record|check" >&2; exit 2 ;;
esac
```
Run: `chmod +x scripts/trace_gate.sh`

- [ ] **Step 6: Build and record baselines**

Run:
```bash
make sources && make build && make run && make run-negative && ./scripts/trace_gate.sh record
mkdir -p logs/baseline && cp logs/run.log logs/baseline/router_smoke.log
grep -E '\[SB\] accepted|\[COV\]' logs/run.log
```
Expected: `run PASS`; `all 4 fault injections were caught`; `[trace_gate] recorded 10 trace lines`; `[SB] accepted=25 delivered=25 matched=25 mismatched=0 pending=0`.

- [ ] **Step 7: Mesh baseline (to prove SP1 leaves it alone)**

Run:
```bash
make build-mesh && make run-mesh && make run-negative-mesh && cp logs/run_mesh.log logs/baseline/mesh_smoke.log
grep -E '\[SB\] accepted|hops checked|link_cg' logs/baseline/mesh_smoke.log
```
Expected: `30/30`, `hops checked=40 (XY model predicts 40)`, `link_cg coverage = 100.0% (8 links)`, `all 5 fault injections were caught`.

- [ ] **Step 8: Commit**
```bash
git add tb/env/floonoc_scoreboard.sv tb/tests/floonoc_smoke_test.sv tb/tests/floonoc_trace_test.sv \
  tb/pkg/floonoc_uvm_pkg.sv scripts/run_verilator.sh scripts/trace_gate.sh
git commit -m "test(router): deterministic trace test and exact-diff gate

floonoc_trace_test runs the directed flits with every output always ready
and prints one [TRACE] line per matched flit. scripts/trace_gate.sh records
and checks it, so a refactor can be proven behavior-neutral. Adds a generic
run-test target."
```

---

### Task 1: Split the types package (common + router), old bench unchanged otherwise

**Files:**
- Create: `tb/pkg/floo_tb_common_pkg.sv`, `tb/pkg/floo_tb_router_pkg.sv`
- Delete: `tb/pkg/floo_tb_types_pkg.sv`
- Modify: `tb/pkg/floonoc_uvm_pkg.sv:11`, `tb/top/tb_top.sv:12`, `tb/top/lint_wrapper.sv:8-10`, `tb/assertions/floonoc_router_sva.sv:22`, `scripts/run_verilator.sh` (TB_SOURCES, `lint` case)

- [ ] **Step 1: Create `tb/pkg/floo_tb_common_pkg.sv`**

```systemverilog
// -----------------------------------------------------------------------------
// Bench-neutral (non-UVM) types shared by every FlooNoC bench: the concrete
// flit/header/ID types built from FlooNoC's own typedef macros, and the XY
// routing reference model.
//
// Values come from the FLOO_VERIF_* config macros, which the BENCH defines
// before this file is compiled (the router bench lists config/dut_config.svh
// first in its source list). The benches never share a compile (KI-6), so one
// package with different values per build is safe. An undefined macro is a
// loud compile error, never a silent default.
// -----------------------------------------------------------------------------
`include "floo_noc/typedef.svh"

package floo_tb_common_pkg;

  import floo_pkg::*;

  localparam int unsigned NumPorts  = `FLOO_VERIF_NUM_PORTS;
  localparam int unsigned FlitDataW = `FLOO_VERIF_FLIT_DATA_W;

  typedef logic [`FLOO_VERIF_X_BITS-1:0]       x_bits_t;
  typedef logic [`FLOO_VERIF_Y_BITS-1:0]       y_bits_t;
  typedef logic [`FLOO_VERIF_PORT_ID_BITS-1:0] port_id_t;
  typedef logic [FlitDataW-1:0]                payload_t;

  // Concrete DUT types from FlooNoC's own macros (hw/include/floo_noc/typedef.svh).
  // xy_id_t is struct packed {x, y, port_id}: port_id is the low bits.
  `FLOO_TYPEDEF_XY_NODE_ID_T(xy_id_t, x_bits_t, y_bits_t, port_id_t)
  `FLOO_TYPEDEF_HDR_T(hdr_t, xy_id_t, xy_id_t, logic, logic)
  `FLOO_TYPEDEF_GENERIC_FLIT_T(req, hdr_t, payload_t)

  typedef floo_req_generic_flit_t flit_t;

  // Reference model of the DUT's XY routing rule for a router at (cur_x,
  // cur_y). Source: hw/floo_route_select.sv (gen_xy_routing) and the
  // direction enum in hw/floo_pkg.sv (North=0, East=1, South=2, West=3,
  // Eject=4). X is resolved first, then Y, then eject. The one model both
  // benches use: the router scoreboard at its own position, the mesh's RM8
  // check at every hop (SP2).
  function automatic route_direction_e xy_out_port(int unsigned cur_x, int unsigned cur_y,
                                                   xy_id_t dst);
    if (32'(dst.x) == cur_x && 32'(dst.y) == cur_y) begin
      return Eject;
    end else if (32'(dst.x) != cur_x) begin
      return (32'(dst.x) < cur_x) ? West : East;
    end else begin
      return (32'(dst.y) < cur_y) ? South : North;
    end
  endfunction

  function automatic string dir_name(int unsigned p);
    case (p)
      32'(North): return "North";
      32'(East):  return "East";
      32'(South): return "South";
      32'(West):  return "West";
      32'(Eject): return "Eject";
      default:    return $sformatf("port%0d", p);
    endcase
  endfunction

endpackage : floo_tb_common_pkg
```

- [ ] **Step 2: Create `tb/pkg/floo_tb_router_pkg.sv`**

```systemverilog
// -----------------------------------------------------------------------------
// Router-bench-only (non-UVM) constants and helpers. Everything a single
// floo_router bench knows that a mesh does not: the router's fixed position,
// its FIFO depths, and how this bench tags a flit's source.
//
// Source tag: this bench puts the INPUT PORT NUMBER in hdr.src_id (the router
// never reads src_id under XY routing). port_tag()/tag_port() are the only
// place that encoding is written down.
// -----------------------------------------------------------------------------
package floo_tb_router_pkg;

  import floo_pkg::*;
  import floo_tb_common_pkg::*;

  localparam int unsigned RouterX      = `FLOO_VERIF_ROUTER_X;
  localparam int unsigned RouterY      = `FLOO_VERIF_ROUTER_Y;
  localparam int unsigned InFifoDepth  = `FLOO_VERIF_IN_FIFO_DEPTH;
  localparam int unsigned OutFifoDepth = `FLOO_VERIF_OUT_FIFO_DEPTH;

  // XY model at this bench's router position.
  function automatic route_direction_e exp_out_port(xy_id_t dst);
    return xy_out_port(RouterX, RouterY, dst);
  endfunction

  function automatic xy_id_t port_tag(int unsigned p);
    return xy_id_t'($bits(xy_id_t)'(p));
  endfunction

  function automatic int unsigned tag_port(xy_id_t id);
    return 32'($bits(xy_id_t)'(id));
  endfunction

  // UVM instance name of port p's agent inside the router env: "port_north",
  // ... "port_eject". tb_top builds the same name for its config_db paths.
  function automatic string port_agent_name(int unsigned p);
    string s;
    s = dir_name(p);
    return {"port_", s.tolower()};
  endfunction

endpackage : floo_tb_router_pkg
```

- [ ] **Step 3: Point the old bench at the new packages**

- `tb/pkg/floonoc_uvm_pkg.sv`: replace `import floo_tb_types_pkg::*;` with
  ```systemverilog
  import floo_tb_common_pkg::*;
  import floo_tb_router_pkg::*;
  ```
- `tb/top/tb_top.sv`: replace `import floo_tb_types_pkg::*;` with the same two lines.
- `tb/top/lint_wrapper.sv`: the module header has `import floo_pkg::*;` then `import floo_tb_types_pkg::*;` on
  separate lines. Replace the second line with the same two lines as above (keep `import floo_pkg::*;`).
- `tb/assertions/floonoc_router_sva.sv`: replace `import floo_tb_types_pkg::*;` with `import floo_tb_common_pkg::*;` (it only uses `NumPorts`).
- `git rm tb/pkg/floo_tb_types_pkg.sv`

- [ ] **Step 4: Source lists** (`scripts/run_verilator.sh`)

`TB_SOURCES` becomes:
```bash
TB_SOURCES=(
  config/dut_config.svh
  tb/pkg/floo_tb_common_pkg.sv
  tb/pkg/floo_tb_router_pkg.sv
  tb/interfaces/floonoc_router_if.sv
  tb/assertions/floonoc_router_sva.sv
  tb/pkg/floonoc_uvm_pkg.sv
  tb/top/tb_top.sv
)
```
In the `lint)` case, replace the line `tb/pkg/floo_tb_types_pkg.sv \` with:
```bash
        config/dut_config.svh \
        tb/pkg/floo_tb_common_pkg.sv \
        tb/pkg/floo_tb_router_pkg.sv \
```

- [ ] **Step 5: Gates**

Run: `make lint && make build && make run && make run-negative && ./scripts/trace_gate.sh check`
Expected: `lint PASS`, `run PASS`, `all 4 fault injections were caught`, `[trace_gate] IDENTICAL (10 lines)`.
If Verilator rejects `config/dut_config.svh` as a source file, instead add `` `include "dut_config.svh" `` as the first line of `tb/pkg/floo_tb_common_pkg.sv` (it is include-guarded) and remove `config/dut_config.svh` from both lists; note this in the commit message. SP2 must then handle the mesh's config differently.

- [ ] **Step 6: Commit**
```bash
git add -A tb/pkg tb/top/tb_top.sv tb/top/lint_wrapper.sv tb/assertions/floonoc_router_sva.sv scripts/run_verilator.sh
git commit -m "refactor(router): split types into floo_tb_common_pkg and floo_tb_router_pkg

The common package holds the bench-neutral flit types and the XY model
xy_out_port(cur_x, cur_y, dst); the router package holds the router's
position, FIFO depths and its port-number source tag. Trace gate identical."
```

---

### Task 2: Shared VIP + unit ladder (no DUT)

Each unit rung is written before the class it exercises; the build fails until the class exists.

**Files:**
- Create: `tb/vip/floonoc_flit_item.sv`, `tb/vip/floonoc_port_driver.sv`, `tb/vip/floonoc_port_monitor.sv`, `tb/vip/floonoc_stim_checker.sv`, `tb/vip/floonoc_port_agent.sv`, `tb/vip/floonoc_port_send_seq.sv`, `tb/vip/floonoc_vip_pkg.sv`, `tb/interfaces/floonoc_port_if.sv`, `tb/sequences/floonoc_router_flit_item.sv`, `tb/pkg/floonoc_unit_tb_pkg.sv`, `tb/tests/floonoc_unit_tests.sv`, `tb/top/tb_top_unit.sv`, `scripts/run_ladder.sh`
- Modify: `config/verilator.f`, `scripts/run_verilator.sh`, `Makefile`

- [ ] **Step 1: Include path** — `config/verilator.f`, after `+incdir+tb/tests` add:
```
+incdir+tb/vip
```

- [ ] **Step 2: Create `tb/interfaces/floonoc_port_if.sv`**

```systemverilog
// -----------------------------------------------------------------------------
// One router port seen from the endpoint (TB driver, or a real NI). No port or
// router index: an agent bound to this interface does not know where in the
// design it sits, which is what makes it reusable across benches.
// -----------------------------------------------------------------------------
interface floonoc_port_if
  import floo_tb_common_pkg::*;
(
  input logic clk,
  input logic rst_n
);

  // Into the router: endpoint drives valid/data, router drives ready.
  logic  valid_in;
  logic  ready_in;
  flit_t data_in;

  // Out of the router: router drives valid/data, endpoint drives ready.
  logic  valid_out;
  logic  ready_out;
  flit_t data_out;

endinterface : floonoc_port_if
```

- [ ] **Step 3: Unit test scaffolding** — create `tb/tests/floonoc_unit_tests.sv` with the base class and rung 1:

```systemverilog
// -----------------------------------------------------------------------------
// Unit ladder (tb_top_unit, no DUT). Each rung is one small self-checking
// test that adds one new SystemVerilog/UVM shape over the rung below it.
// scripts/run_ladder.sh unit runs them in order and stops at the first
// failure, which names the shape that broke.
// -----------------------------------------------------------------------------
class floonoc_unit_test_base extends uvm_test;

  `uvm_component_utils(floonoc_unit_test_base)

  int unsigned n_checks;
  int unsigned n_fail;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void check(bit ok, string what);
    n_checks++;
    if (!ok) begin
      n_fail++;
      `uvm_error("UNIT", {"check failed: ", what})
    end
  endfunction

  // Each rung overrides this.
  virtual task checks();
  endtask

  virtual task run_phase(uvm_phase phase);
    phase.raise_objection(this);
    checks();
    phase.drop_objection(this);
  endtask

  virtual function void report_phase(uvm_phase phase);
    uvm_report_server svr = uvm_report_server::get_server();
    super.report_phase(phase);
    if (svr.get_severity_count(UVM_ERROR) > 0 || svr.get_severity_count(UVM_FATAL) > 0 ||
        n_checks == 0 || n_fail > 0) begin
      `uvm_info("RESULT", "*** TEST FAILED ***", UVM_NONE)
    end else begin
      `uvm_info("RESULT", $sformatf("*** TEST PASSED *** (%0d checks)", n_checks), UVM_NONE)
    end
  endfunction

endclass : floonoc_unit_test_base


// Rung 1: as_flit / from_flit round trip on the base item, both sides.
class floonoc_unit_item_wire_test extends floonoc_unit_test_base;

  `uvm_component_utils(floonoc_unit_item_wire_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual task checks();
    floonoc_flit_item a, b, c;
    flit_t f;
    a = floonoc_flit_item::type_id::create("a");
    a.src_id  = '{x: 2'd3, y: 2'd0, port_id: 1'b1};
    a.dst_id  = '{x: 2'd2, y: 2'd1, port_id: 1'b0};
    a.payload = payload_t'(64'hDEAD_BEEF_0123_4567);
    f = a.as_flit();
    check(f.hdr.last === 1'b1, "as_flit sets hdr.last");
    check(f.hdr.src_id == a.src_id && f.hdr.dst_id == a.dst_id && f.payload == a.payload,
          "as_flit carries src_id, dst_id, payload");
    b = floonoc_flit_item::type_id::create("b");
    b.from_flit(f, 3, /*is_output*/ 1'b0, /*bp*/ 1'b1);
    check(b.same_flit(a), "input-side from_flit gives the same flit");
    check(b.in_port == 3 && !b.is_output_obs && b.backpressured, "input-side observation fields");
    c = floonoc_flit_item::type_id::create("c");
    c.from_flit(f, 2, /*is_output*/ 1'b1, /*bp*/ 1'b0);
    check(c.same_flit(a) && c.out_port == 2 && c.is_output_obs, "output-side from_flit");
    c.payload = c.payload ^ payload_t'(1);
    check(!c.same_flit(a), "same_flit sees a payload difference");
  endtask

endclass : floonoc_unit_item_wire_test
```

- [ ] **Step 4: Unit package and top**

`tb/pkg/floonoc_unit_tb_pkg.sv`:
```systemverilog
// -----------------------------------------------------------------------------
// Unit ladder package. Compiles the shared VIP plus the router item subclass
// (included here directly, so this compile needs no router env or DUT).
// -----------------------------------------------------------------------------
`include "uvm_macros.svh"

package floonoc_unit_tb_pkg;

  import uvm_pkg::*;
  import floo_pkg::*;
  import floo_tb_common_pkg::*;
  import floo_tb_router_pkg::*;
  import floonoc_vip_pkg::*;

  `include "floonoc_router_flit_item.sv"
  `include "floonoc_unit_tests.sv"

endpackage : floonoc_unit_tb_pkg
```
`tb/top/tb_top_unit.sv`:
```systemverilog
// -----------------------------------------------------------------------------
// Unit-ladder top: no DUT. Three port interfaces exist only so rung 6 can
// check per-port virtual-interface lookup from a generate loop.
// -----------------------------------------------------------------------------
module tb_top_unit;

  import uvm_pkg::*;
  import floo_tb_common_pkg::*;
  import floonoc_unit_tb_pkg::*;

  logic clk   = 1'b0;
  logic rst_n = 1'b1;

  floonoc_port_if pif [3] (.clk(clk), .rst_n(rst_n));

  for (genvar p = 0; p < 3; p++) begin : gen_probe
    initial uvm_config_db#(virtual floonoc_port_if)::set(
        null, $sformatf("uvm_test_top.probe_%0d", p), "port_vif", pif[p]);
  end

  initial run_test();

endmodule : tb_top_unit
```

- [ ] **Step 5: Build/run targets for the unit top** (`scripts/run_verilator.sh`)

Add to the header list: `#   run_verilator.sh build-unit / run-unit <test> - unit ladder (tb_top_unit, no DUT)`.
Add near `TB_SOURCES`:
```bash
# Unit-ladder sources (no DUT; floo_pkg and the typedef include still come
# from build/sources.f). Uses the router bench's config.
TB_UNIT_SOURCES=(
  config/dut_config.svh
  tb/pkg/floo_tb_common_pkg.sv
  tb/pkg/floo_tb_router_pkg.sv
  tb/interfaces/floonoc_port_if.sv
  tb/vip/floonoc_vip_pkg.sv
  tb/pkg/floonoc_unit_tb_pkg.sv
  tb/top/tb_top_unit.sv
)
UNIT_OBJ="$BUILD/obj_dir_unit"
```
Add cases (before `lint-mesh)`):
```bash
  build-unit)
    require_sources
    log_and_run logs/build_unit.log \
      verilator --binary -j 0 \
        -CFLAGS "-I$UVM_HOME/src/dpi -I$PWD/tb/dpi/include -Wno-deprecated-declarations" \
        -f config/verilator.f \
        -f "$BUILD/sources.f" \
        +incdir+"$UVM_HOME/src" \
        "$UVM_HOME/src/uvm_pkg.sv" \
        tb/dpi/uvm_dpi_nohdl.cc \
        "${TB_UNIT_SOURCES[@]}" \
        --top-module tb_top_unit \
        -Mdir "$UNIT_OBJ" \
        -o Vtb_top_unit
    echo "[verilator] unit build PASS -> $UNIT_OBJ/Vtb_top_unit (log: logs/build_unit.log)"
    ;;

  run-unit)
    TESTNAME="${2:?usage: run-unit <testname>}"
    RUN_LOG="logs/run_unit_$TESTNAME.log"
    [ -x "$UNIT_OBJ/Vtb_top_unit" ] || { echo "[verilator] ERROR: run 'build-unit' first" >&2; exit 1; }
    set +e
    log_and_run "$RUN_LOG" "$UNIT_OBJ/Vtb_top_unit" "+UVM_TESTNAME=$TESTNAME" +UVM_NO_RELNOTES \
      "+verilator+coverage+file+logs/coverage_unit.dat"
    rc=$?
    set -e
    if [ $rc -ne 0 ] || ! grep -q '^UVM_ERROR :    0$' "$RUN_LOG" || \
       ! grep -q '^UVM_FATAL :    0$' "$RUN_LOG" || ! grep -q 'TEST PASSED' "$RUN_LOG"; then
      echo "[verilator] run-unit FAILED: $TESTNAME (log: $RUN_LOG)" >&2
      exit 1
    fi
    echo "[verilator] run-unit PASS: $TESTNAME (log: $RUN_LOG)"
    ;;
```

- [ ] **Step 6: Create `tb/vip/floonoc_vip_pkg.sv` with only the item, and confirm rung 1 fails to build**

```systemverilog
// -----------------------------------------------------------------------------
// Shared FlooNoC VIP: bench-neutral item, port interface agent (driver,
// monitor, stimulus checker) and a send sequence. Used by the router bench
// (5 port agents) and, from SP2, by the mesh bench (one per Eject port).
// Depends only on uvm_pkg, floo_pkg and floo_tb_common_pkg.
// -----------------------------------------------------------------------------
`include "uvm_macros.svh"

package floonoc_vip_pkg;

  import uvm_pkg::*;
  import floo_pkg::*;
  import floo_tb_common_pkg::*;

  `include "floonoc_flit_item.sv"

endpackage : floonoc_vip_pkg
```
Create `tb/sequences/floonoc_router_flit_item.sv` containing only the comment line `// filled in Step 10` (the unit package includes it; Step 10 fills it).
Run: `./scripts/run_verilator.sh build-unit`
Expected: FAIL — cannot find include file `floonoc_flit_item.sv`.

- [ ] **Step 7: Create `tb/vip/floonoc_flit_item.sv`**

```systemverilog
// -----------------------------------------------------------------------------
// Base flit item: WHAT IS ON THE WIRE at one port, nothing bench-specific.
//
//   src_id / dst_id / payload   the flit's identity (hdr.src_id, hdr.dst_id,
//                               payload); each bench decides what src_id
//                               means (router bench: input port number;
//                               mesh: source router coordinates)
//   in_port                     stimulus: the port to drive; input-side
//                               observation: the port it was seen on
//   out_port                    output-side observation: the port it left on
//
// Every flit is a single-flit packet (hdr.last = 1; docs/assumptions.md A2).
//
// Identity is same_flit(), NOT uvm_object::compare(): UVM's default comparer
// checks that both objects have the same type, so comparing a bench subclass
// (the sequence's intent) with a base item built by a monitor would always
// fail. do_compare also delegates to same_flit for anyone who does call
// compare() on two items of one class.
//
// Hand-written do_copy (no field macros): Verilator 5.052 + UVM 1800.2-2017
// trips WIDTHEXPAND/WIDTHTRUNC on every narrow field with the macro form.
// Subclasses copy only their own fields and call super.do_copy first.
// -----------------------------------------------------------------------------
class floonoc_flit_item extends uvm_sequence_item;

  xy_id_t        src_id;
  xy_id_t        dst_id;
  rand payload_t payload;

  int unsigned in_port;
  int unsigned out_port;
  bit          is_output_obs;
  bit          backpressured;
  realtime     accept_time;   // input handshake edge
  realtime     obs_time;      // output handshake edge

  `uvm_object_utils(floonoc_flit_item)

  function new(string name = "floonoc_flit_item");
    super.new(name);
  endfunction

  function bit same_flit(floonoc_flit_item rhs);
    return rhs != null && src_id == rhs.src_id && dst_id == rhs.dst_id && payload == rhs.payload;
  endfunction

  virtual function void do_copy(uvm_object rhs);
    floonoc_flit_item rhs_;
    if (!$cast(rhs_, rhs)) begin
      `uvm_fatal("DO_COPY", "floonoc_flit_item::do_copy: $cast of rhs failed")
    end
    super.do_copy(rhs);
    src_id        = rhs_.src_id;
    dst_id        = rhs_.dst_id;
    payload       = rhs_.payload;
    in_port       = rhs_.in_port;
    out_port      = rhs_.out_port;
    is_output_obs = rhs_.is_output_obs;
    backpressured = rhs_.backpressured;
    accept_time   = rhs_.accept_time;
    obs_time      = rhs_.obs_time;
  endfunction

  virtual function bit do_compare(uvm_object rhs, uvm_comparer comparer);
    floonoc_flit_item rhs_;
    if (!$cast(rhs_, rhs)) return 0;
    return super.do_compare(rhs, comparer) && same_flit(rhs_);
  endfunction

  function flit_t as_flit();
    flit_t f;
    f            = '0;
    f.hdr.src_id = src_id;
    f.hdr.dst_id = dst_id;
    f.hdr.last   = 1'b1;
    f.payload    = payload;
    return f;
  endfunction

  // Decode an observed flit. `port` is the physical port it was seen on.
  function void from_flit(flit_t f, int unsigned port, bit is_output, bit bp);
    src_id        = f.hdr.src_id;
    dst_id        = f.hdr.dst_id;
    payload       = f.payload;
    backpressured = bp;
    is_output_obs = is_output;
    if (is_output) out_port = port;
    else           in_port  = port;
  endfunction

  virtual function string convert2string();
    string out_field;
    if (is_output_obs) out_field = $sformatf(" out=%0d(%s)", out_port, dir_name(out_port));
    else               out_field = "";
    return $sformatf("in=%0d(%s) src_id=(%0d,%0d,%0d) dst=(%0d,%0d) payload=0x%016h%s%s",
                     in_port, dir_name(in_port),
                     src_id.x, src_id.y, src_id.port_id, dst_id.x, dst_id.y,
                     payload, out_field, backpressured ? string'(" [bp]") : string'(""));
  endfunction

endclass : floonoc_flit_item
```

- [ ] **Step 8: Rung 1 passes**

Run: `./scripts/run_verilator.sh build-unit && ./scripts/run_verilator.sh run-unit floonoc_unit_item_wire_test`
Expected: `run-unit PASS`, log shows `*** TEST PASSED *** (6 checks)`.

- [ ] **Step 9: Rungs 2–3 (copy, router subclass randomize) — tests first**

Append to `tb/tests/floonoc_unit_tests.sv`:
```systemverilog
// Rung 2: clone() is a full copy, for the base class and through the router
// subclass (catches a missing super.do_copy call).
class floonoc_unit_item_copy_test extends floonoc_unit_test_base;

  `uvm_component_utils(floonoc_unit_item_copy_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual task checks();
    floonoc_flit_item        a, ac;
    floonoc_router_flit_item r, rc;
    uvm_object               o;
    a = floonoc_flit_item::type_id::create("a");
    a.src_id = '{x: 2'd1, y: 2'd2, port_id: 1'b1};
    a.dst_id = '{x: 2'd3, y: 2'd0, port_id: 1'b0};
    a.payload = payload_t'(64'h1111_2222_3333_4444);
    a.in_port = 3; a.out_port = 1; a.is_output_obs = 1; a.backpressured = 1;
    a.accept_time = 120; a.obs_time = 170;
    $cast(ac, a.clone());
    check(ac.same_flit(a), "base clone keeps identity");
    check(ac.in_port == 3 && ac.out_port == 1 && ac.is_output_obs && ac.backpressured,
          "base clone keeps observation fields");
    check(ac.accept_time == 120 && ac.obs_time == 170, "base clone keeps timestamps");
    r = floonoc_router_flit_item::type_id::create("r");
    r.src_port = 2; r.dst_x = 2'd1; r.dst_y = 2'd3; r.payload = payload_t'(64'h55);
    r.fill_wire();
    o = r.clone();
    check($cast(rc, o), "clone of a router item is a router item");
    if (rc != null) begin
      check(rc.src_port == 2 && rc.dst_x == 2'd1 && rc.dst_y == 2'd3, "router clone keeps its own fields");
      check(rc.same_flit(r) && rc.in_port == 2, "router clone keeps base fields");
    end
    check(r.same_flit(rc) && !r.compare(a), "same_flit across classes; compare() of different types fails");
  endtask

endclass : floonoc_unit_item_copy_test


// Rung 3: router item randomize — legality constraints hold and
// post_randomize fills the wire fields from the stimulus fields.
class floonoc_unit_router_item_rand_test extends floonoc_unit_test_base;

  `uvm_component_utils(floonoc_unit_router_item_rand_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual task checks();
    floonoc_router_flit_item r;
    int unsigned seen_src [NumPorts];
    r = floonoc_router_flit_item::type_id::create("r");
    repeat (200) begin
      check(r.randomize() == 1, "randomize succeeds");
      check(r.src_port < NumPorts, "src_port in range");
      check(!(r.src_port == 32'(Eject) && 32'(r.dst_x) == RouterX && 32'(r.dst_y) == RouterY),
            "Eject input never targets this router");
      check(!(r.src_port == 32'(North) && 32'(r.dst_x) != RouterX), "North input already X-resolved");
      check(!(r.src_port == 32'(East)  && 32'(r.dst_x) >  RouterX), "East input never routes back East");
      check(!(r.src_port == 32'(South) && 32'(r.dst_x) != RouterX), "South input already X-resolved");
      check(!(r.src_port == 32'(West)  && 32'(r.dst_x) <  RouterX), "West input never routes back West");
      check(r.in_port == r.src_port && r.src_id == port_tag(r.src_port), "post_randomize fills in_port and src_id");
      check(r.dst_id.x == r.dst_x && r.dst_id.y == r.dst_y && r.dst_id.port_id == '0,
            "post_randomize fills dst_id");
      seen_src[r.src_port]++;
    end
    foreach (seen_src[p]) check(seen_src[p] > 0, $sformatf("src_port %0d drawn at least once", p));
  endtask

endclass : floonoc_unit_router_item_rand_test
```
Run: `./scripts/run_verilator.sh build-unit` — Expected: FAIL (`floonoc_router_flit_item` unknown / no member `src_port`).

- [ ] **Step 10: Create `tb/sequences/floonoc_router_flit_item.sv`**

```systemverilog
// -----------------------------------------------------------------------------
// Router-bench stimulus item: the router bench's view of a flit (which input
// port, which destination coordinates) plus the legality rules of a floo_router
// at (RouterX, RouterY). fill_wire() turns that view into the base item's wire
// fields; post_randomize() calls it, directed code calls it explicitly.
//
// Legality (docs/dut_scope.md "Legal traffic"): with NoLoopback=1 and
// XYRouteOpt=1 some input/destination pairs have their crossbar connection
// tied off; driving them would deadlock and violate the DUT's own
// XYDirectionNotAllowed / NoLoopback assertions.
//  - North(0): X already resolved, not back North => x==RX && y<=RY
//  - East(1):  not back East                      => x<=RX
//  - South(2): X already resolved, not back South => x==RX && y>=RY
//  - West(3):  not back West                      => x>=RX
//  - Eject(4): must not eject at this router      => dst != (RX,RY)
// -----------------------------------------------------------------------------
class floonoc_router_flit_item extends floonoc_flit_item;

  rand int unsigned                  src_port;
  rand bit [`FLOO_VERIF_X_BITS-1:0]  dst_x;
  rand bit [`FLOO_VERIF_Y_BITS-1:0]  dst_y;

  `uvm_object_utils(floonoc_router_flit_item)

  constraint c_legal_route {
    src_port < NumPorts;
    (src_port == 0) -> (32'(dst_x) == RouterX && 32'(dst_y) <= RouterY);
    (src_port == 1) -> (32'(dst_x) <= RouterX);
    (src_port == 2) -> (32'(dst_x) == RouterX && 32'(dst_y) >= RouterY);
    (src_port == 3) -> (32'(dst_x) >= RouterX);
    (src_port == 4) -> !(32'(dst_x) == RouterX && 32'(dst_y) == RouterY);
  }

  function new(string name = "floonoc_router_flit_item");
    super.new(name);
  endfunction

  function void fill_wire();
    in_port        = src_port;
    src_id         = port_tag(src_port);
    dst_id.x       = dst_x;
    dst_id.y       = dst_y;
    dst_id.port_id = '0;
  endfunction

  function void post_randomize();
    super.post_randomize();
    fill_wire();
  endfunction

  virtual function void do_copy(uvm_object rhs);
    floonoc_router_flit_item rhs_;
    if (!$cast(rhs_, rhs)) begin
      `uvm_fatal("DO_COPY", "floonoc_router_flit_item::do_copy: $cast of rhs failed")
    end
    super.do_copy(rhs);
    src_port = rhs_.src_port;
    dst_x    = rhs_.dst_x;
    dst_y    = rhs_.dst_y;
  endfunction

  virtual function string convert2string();
    int unsigned eo = 32'(exp_out_port(dst_id));
    return $sformatf("src=%0d(%s) dst=(%0d,%0d) exp_out=%0d(%s) payload=0x%016h",
                     src_port, dir_name(src_port), dst_x, dst_y, eo, dir_name(eo), payload);
  endfunction

endclass : floonoc_router_flit_item
```

- [ ] **Step 11: Rungs 2–3 pass**

Run: `./scripts/run_verilator.sh build-unit && ./scripts/run_verilator.sh run-unit floonoc_unit_item_copy_test && ./scripts/run_verilator.sh run-unit floonoc_unit_router_item_rand_test`
Expected: both `run-unit PASS`.

- [ ] **Step 12: Rung 4 (stimulus checker) — test first**

Append to `tb/tests/floonoc_unit_tests.sv`:
```systemverilog
// Rung 4: stimulus checker fed hand-made writes. Four independent checkers:
// in order, observed-first, a mismatch (STIM error demoted to info and
// counted), and a leftover.
class floonoc_unit_stim_checker_test extends floonoc_unit_test_base;

  `uvm_component_utils(floonoc_unit_stim_checker_test)

  floonoc_stim_checker chk_ok, chk_obs_first, chk_bad, chk_left;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    chk_ok        = floonoc_stim_checker::type_id::create("chk_ok", this);
    chk_obs_first = floonoc_stim_checker::type_id::create("chk_obs_first", this);
    chk_bad       = floonoc_stim_checker::type_id::create("chk_bad", this);
    chk_left      = floonoc_stim_checker::type_id::create("chk_left", this);
  endfunction

  virtual function void end_of_elaboration_phase(uvm_phase phase);
    chk_bad.set_report_severity_id_override(UVM_ERROR, "STIM", UVM_INFO);
    chk_left.set_report_severity_id_override(UVM_ERROR, "STIM", UVM_INFO);
  endfunction

  function floonoc_flit_item mk(int unsigned dx, int unsigned dy, longint unsigned pl);
    floonoc_flit_item t = floonoc_flit_item::type_id::create("t");
    t.src_id  = port_tag(4);
    t.dst_id  = '{x: x_bits_t'(dx), y: y_bits_t'(dy), port_id: '0};
    t.payload = payload_t'(pl);
    t.in_port = 4;
    return t;
  endfunction

  virtual task checks();
    chk_ok.write_stim_exp(mk(2, 1, 1));
    chk_ok.write_stim_obs(mk(2, 1, 1));
    chk_ok.write_stim_exp(mk(0, 1, 2));
    chk_ok.write_stim_obs(mk(0, 1, 2));
    check(chk_ok.n_checked == 2 && chk_ok.n_bad == 0 && chk_ok.n_unmatched() == 0, "in-order match");

    chk_obs_first.write_stim_obs(mk(1, 2, 3));
    check(chk_obs_first.n_unmatched() == 1, "observed-first waits");
    chk_obs_first.write_stim_exp(mk(1, 2, 3));
    check(chk_obs_first.n_checked == 1 && chk_obs_first.n_bad == 0, "observed-first then matched");

    chk_bad.write_stim_exp(mk(2, 1, 4));
    chk_bad.write_stim_obs(mk(1, 2, 4));   // x/y swapped on the wire
    check(chk_bad.n_checked == 1 && chk_bad.n_bad == 1, "mismatch detected");

    chk_left.write_stim_exp(mk(2, 1, 5));
    check(chk_left.n_unmatched() == 1, "leftover counted");
  endtask

endclass : floonoc_unit_stim_checker_test
```
In `tb/vip/floonoc_vip_pkg.sv` add `` `include "floonoc_stim_checker.sv" `` after the item include.
Run: `./scripts/run_verilator.sh build-unit` — Expected: FAIL (include file not found).

- [ ] **Step 13: Create `tb/vip/floonoc_stim_checker.sv`**

```systemverilog
// -----------------------------------------------------------------------------
// Stimulus checker for ONE active port agent: did the driver put on the wire
// what the sequence asked for?
//
//   exp_imp <- drv.sent_ap  (clone of the sequence's item, after the handshake)
//   obs_imp <- mon.in_ap    (decoded from the wire at the handshake edge)
//
// Both describe the same accepted flits in the same order (one outstanding
// flit per port), so an in-order compare is exact. Which write arrives first
// for a flit is not fixed (same edge, different processes), so both sides
// queue and matching happens whenever both heads exist.
//
// Why it exists: scoreboards take their expectations from MONITORS (so a port
// can be passive). A driver encode bug (x/y swapped, say) would then be
// self-certifying — wrong header on the wire, decoded into the same wrong
// expectation, routed there by the DUT, scored as a match. This compare
// against the sequence's intent is what still catches it (N4 / NM6).
// Built only when the agent is UVM_ACTIVE: a passive port has no intent.
// -----------------------------------------------------------------------------
`uvm_analysis_imp_decl(_stim_exp)
`uvm_analysis_imp_decl(_stim_obs)

class floonoc_stim_checker extends uvm_component;

  `uvm_component_utils(floonoc_stim_checker)

  uvm_analysis_imp_stim_exp #(floonoc_flit_item, floonoc_stim_checker) exp_imp;
  uvm_analysis_imp_stim_obs #(floonoc_flit_item, floonoc_stim_checker) obs_imp;

  protected floonoc_flit_item exp_q[$];
  protected floonoc_flit_item obs_q[$];

  int unsigned n_checked;
  int unsigned n_bad;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    exp_imp = new("exp_imp", this);
    obs_imp = new("obs_imp", this);
  endfunction

  // Neither side is modified here, so the shared handles are stored as-is.
  virtual function void write_stim_exp(floonoc_flit_item t);
    exp_q.push_back(t);
    try_match();
  endfunction

  virtual function void write_stim_obs(floonoc_flit_item t);
    obs_q.push_back(t);
    try_match();
  endfunction

  function int unsigned n_unmatched();
    return exp_q.size() + obs_q.size();
  endfunction

  protected function void try_match();
    floonoc_flit_item e;
    floonoc_flit_item o;
    while (exp_q.size() > 0 && obs_q.size() > 0) begin
      e = exp_q.pop_front();
      o = obs_q.pop_front();
      n_checked++;
      if (!e.same_flit(o)) begin
        n_bad++;
        `uvm_error("STIM", $sformatf(
          "stimulus mismatch at port %0d: sequence intended %s, wire carried %s",
          e.in_port, e.convert2string(), o.convert2string()))
      end
    end
  endfunction

  virtual function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    if (n_unmatched() != 0) begin
      `uvm_error("STIM", $sformatf(
        "stimulus left unmatched: %0d intended flit(s) never seen on the wire, %0d wire flit(s) never sent by the driver",
        exp_q.size(), obs_q.size()))
    end
  endfunction

  virtual function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    `uvm_info("STIM", $sformatf("checked=%0d mismatched=%0d", n_checked, n_bad), UVM_MEDIUM)
  endfunction

endclass : floonoc_stim_checker
```
Run: `./scripts/run_verilator.sh build-unit && ./scripts/run_verilator.sh run-unit floonoc_unit_stim_checker_test`
Expected: `run-unit PASS`.

- [ ] **Step 14: Rung 5 (XY model) — table test**

Append:
```systemverilog
// Rung 5: xy_out_port against a hand-written table, corner and interior.
class floonoc_unit_xy_model_test extends floonoc_unit_test_base;

  `uvm_component_utils(floonoc_unit_xy_model_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void row(int unsigned cx, int unsigned cy, int unsigned dx, int unsigned dy,
                    route_direction_e exp);
    xy_id_t d = '{x: x_bits_t'(dx), y: y_bits_t'(dy), port_id: '0};
    route_direction_e got = xy_out_port(cx, cy, d);
    check(got == exp, $sformatf("at (%0d,%0d) to (%0d,%0d): got %s, want %s",
                                cx, cy, dx, dy, dir_name(32'(got)), dir_name(32'(exp))));
  endfunction

  virtual task checks();
    // interior (1,1)
    row(1, 1, 1, 1, Eject); row(1, 1, 2, 1, East);  row(1, 1, 0, 1, West);
    row(1, 1, 1, 2, North); row(1, 1, 1, 0, South);
    row(1, 1, 3, 0, East);  row(1, 1, 0, 3, West);   // X resolved before Y
    // corner (0,0)
    row(0, 0, 0, 0, Eject); row(0, 0, 1, 0, East);   row(0, 0, 0, 1, North); row(0, 0, 3, 3, East);
    // far corner (3,3)
    row(3, 3, 3, 3, Eject); row(3, 3, 2, 3, West);   row(3, 3, 3, 2, South); row(3, 3, 0, 0, West);
    // router-bench wrapper agrees at (RouterX, RouterY)
    check(exp_out_port('{x: x_bits_t'(2), y: y_bits_t'(1), port_id: '0}) ==
          xy_out_port(RouterX, RouterY, '{x: x_bits_t'(2), y: y_bits_t'(1), port_id: '0}),
          "exp_out_port == xy_out_port at the router position");
  endtask

endclass : floonoc_unit_xy_model_test
```
Run: `./scripts/run_verilator.sh build-unit && ./scripts/run_verilator.sh run-unit floonoc_unit_xy_model_test`
Expected: `run-unit PASS` (16 checks). (No new class: the function exists since Task 1; this rung pins it.)

- [ ] **Step 15: Rung 6 (per-port vif lookup) — test first**

Append:
```systemverilog
// Rung 6: per-port virtual interfaces set from a generate loop at time 0 are
// found in build_phase, and writes through one do not reach another.
class floonoc_unit_port_vif_test extends floonoc_unit_test_base;

  `uvm_component_utils(floonoc_unit_port_vif_test)

  virtual floonoc_port_if v [3];

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    foreach (v[p]) begin
      if (!uvm_config_db#(virtual floonoc_port_if)::get(this, $sformatf("probe_%0d", p), "port_vif", v[p])) begin
        `uvm_fatal("UNIT", $sformatf("port_vif for probe_%0d not found", p))
      end
    end
  endfunction

  virtual task checks();
    v[0].valid_in = 1'b1;
    v[1].valid_in = 1'b0;
    v[2].valid_in = 1'b0;
    #1;
    check(v[0].valid_in === 1'b1 && v[1].valid_in === 1'b0 && v[2].valid_in === 1'b0, "writes stay on their port");
    v[2].valid_in = 1'b1;
    #1;
    check(v[0].valid_in === 1'b1 && v[1].valid_in === 1'b0 && v[2].valid_in === 1'b1, "second write independent");
  endtask

endclass : floonoc_unit_port_vif_test
```
Run: `./scripts/run_verilator.sh build-unit && ./scripts/run_verilator.sh run-unit floonoc_unit_port_vif_test`
Expected: `run-unit PASS`. (Exercises `tb_top_unit`'s generate-loop sets; a `port_vif ... not found` fatal here means the time-0 config_db idiom does not hold — stop and report.)

- [ ] **Step 16: Create the driver, monitor, agent, send sequence**

`tb/vip/floonoc_port_driver.sv`:
```systemverilog
// -----------------------------------------------------------------------------
// Driver for ONE port: turns items into a valid/ready handshake on the port's
// input side (valid and data held until ready, mirroring the DUT's
// StableValidIn assertion) and acts as a legal random sink on its output side.
//
// Config (config_db, from the agent): "port_vif", "port_idx"; optional
// "ready_pct" (int, % of cycles ready_out is high; 0 = never) and
// "corrupt_encode_idx" (N4/NM6 fault injection only).
//
// sent_ap publishes a CLONE of the sequence's item once the DUT accepted it
// (an "accepted" event, never merely "requested"). Its consumer is this
// agent's stimulus checker.
//
// Timing discipline: pins driven with non-blocking assignments at posedge,
// DUT outputs read at posedge (pre-edge values), matching SVA sampling under
// Verilator --timing.
// -----------------------------------------------------------------------------
class floonoc_port_driver extends uvm_driver #(floonoc_flit_item);

  `uvm_component_utils(floonoc_port_driver)

  virtual floonoc_port_if vif;
  int unsigned            port_idx;
  int unsigned            ready_pct = 80;

  // Fault injection ONLY: drive this driver's Nth flit (0-based) with dst x
  // and y swapped on the wire while sent_ap publishes the true intent.
  int corrupt_encode_idx = -1;
  protected int unsigned n_driven;

  uvm_analysis_port #(floonoc_flit_item) sent_ap;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    sent_ap = new("sent_ap", this);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    int rp;
    super.build_phase(phase);
    if (!uvm_config_db#(virtual floonoc_port_if)::get(this, "", "port_vif", vif)) begin
      `uvm_fatal("DRV", "port_vif (floonoc_port_if) not found in config_db")
    end
    if (!uvm_config_db#(int unsigned)::get(this, "", "port_idx", port_idx)) begin
      `uvm_fatal("DRV", "port_idx not found in config_db")
    end
    if (uvm_config_db#(int)::get(this, "", "ready_pct", rp)) begin
      if (rp < 0) rp = 0;
      ready_pct = unsigned'(rp);
    end
    void'(uvm_config_db#(int)::get(this, "", "corrupt_encode_idx", corrupt_encode_idx));
  endfunction

  // Output-side ready for this cycle. SP2's mesh driver overrides this to add
  // its shared hold / percentage-override control.
  virtual function bit ready_now();
    return bit'($urandom_range(99) < ready_pct);
  endfunction

  virtual task run_phase(uvm_phase phase);
    floonoc_flit_item item;
    vif.valid_in  <= 1'b0;
    vif.data_in   <= '0;
    vif.ready_out <= 1'b1;
    fork
      drive_output_ready();
    join_none
    wait (vif.rst_n === 1'b1);
    @(posedge vif.clk);
    forever begin
      seq_item_port.get_next_item(item);
      drive_flit(item);
      seq_item_port.item_done();
    end
  endtask

  task drive_flit(floonoc_flit_item item);
    floonoc_flit_item sent_item;
    flit_t            f;
    if (item.in_port != port_idx) begin
      `uvm_fatal("DRV", $sformatf(
        "driver for port %0d was handed an item for port %0d (sequence started on the wrong sequencer): %s",
        port_idx, item.in_port, item.convert2string()))
    end
    f = item.as_flit();
    if (int'(n_driven) == corrupt_encode_idx) begin
      f.hdr.dst_id.x = x_bits_t'(item.dst_id.y);
      f.hdr.dst_id.y = y_bits_t'(item.dst_id.x);
      `uvm_info("DRV_NEG", $sformatf("injected x/y-swapped encode on driven flit #%0d (intent %s)",
                n_driven, item.convert2string()), UVM_LOW)
    end
    n_driven++;
    vif.valid_in <= 1'b1;
    vif.data_in  <= f;
    do begin
      @(posedge vif.clk);
    end while (!(vif.valid_in === 1'b1 && vif.ready_in === 1'b1));
    vif.valid_in <= 1'b0;
    item.accept_time = $realtime;
    `uvm_info("DRV", {"sent: ", item.convert2string()}, UVM_HIGH)
    if (!$cast(sent_item, item.clone())) begin
      `uvm_fatal("DRV", "floonoc_port_driver::drive_flit: $cast of item.clone() failed")
    end
    sent_ap.write(sent_item);
  endtask

  task drive_output_ready();
    forever begin
      @(posedge vif.clk);
      vif.ready_out <= ready_now();
    end
  endtask

endclass : floonoc_port_driver
```

`tb/vip/floonoc_port_monitor.sv`:
```systemverilog
// -----------------------------------------------------------------------------
// Monitor for ONE port: publishes every input handshake (in_ap) and output
// handshake (out_ap) as a NEW base item, stamped with the handshake time.
// Backpressure (valid && !ready) seen while a flit waited is recorded.
//
// It is the only component a passive agent builds, so every scoreboard and
// coverage collector is fed from here.
//
// Source check: the bench says what hdr.src_id must be on this port's input
// ("exp_src_id", xy_id_t) — router bench: the port's own tag; mesh: the
// router's coordinates. "check_src_id" (bit, default 1) turns it off, e.g.
// for a real NI with its own ID encoding.
// -----------------------------------------------------------------------------
class floonoc_port_monitor extends uvm_monitor;

  `uvm_component_utils(floonoc_port_monitor)

  virtual floonoc_port_if vif;
  int unsigned            port_idx;
  bit                     check_src_id = 1'b1;
  xy_id_t                 exp_src_id;

  uvm_analysis_port #(floonoc_flit_item) in_ap;
  uvm_analysis_port #(floonoc_flit_item) out_ap;

  protected bit in_bp;
  protected bit out_bp;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    in_ap  = new("in_ap", this);
    out_ap = new("out_ap", this);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(virtual floonoc_port_if)::get(this, "", "port_vif", vif)) begin
      `uvm_fatal("MON", "port_vif (floonoc_port_if) not found in config_db")
    end
    if (!uvm_config_db#(int unsigned)::get(this, "", "port_idx", port_idx)) begin
      `uvm_fatal("MON", "port_idx not found in config_db")
    end
    void'(uvm_config_db#(bit)::get(this, "", "check_src_id", check_src_id));
    if (check_src_id && !uvm_config_db#(xy_id_t)::get(this, "", "exp_src_id", exp_src_id)) begin
      `uvm_fatal("MON", "check_src_id is on but exp_src_id was not set")
    end
  endfunction

  virtual task run_phase(uvm_phase phase);
    floonoc_flit_item item;
    flit_t            f;
    wait (vif.rst_n === 1'b1);
    forever begin
      @(posedge vif.clk);
      if (vif.valid_in === 1'b1 && vif.ready_in !== 1'b1) in_bp = 1'b1;
      if (vif.valid_in === 1'b1 && vif.ready_in === 1'b1) begin
        f = vif.data_in;
        if (check_src_id && f.hdr.src_id != exp_src_id) begin
          `uvm_error("MON", $sformatf(
            "input flit at port %0d(%s) carries hdr.src_id (%0d,%0d,%0d), expected (%0d,%0d,%0d)",
            port_idx, dir_name(port_idx), f.hdr.src_id.x, f.hdr.src_id.y, f.hdr.src_id.port_id,
            exp_src_id.x, exp_src_id.y, exp_src_id.port_id))
        end
        item = floonoc_flit_item::type_id::create($sformatf("mon_in_p%0d", port_idx));
        item.from_flit(f, port_idx, /*is_output*/ 1'b0, in_bp);
        item.accept_time = $realtime;
        in_bp = 1'b0;
        `uvm_info("MON", {"in : ", item.convert2string()}, UVM_HIGH)
        in_ap.write(item);
      end
      if (vif.valid_out === 1'b1 && vif.ready_out !== 1'b1) out_bp = 1'b1;
      if (vif.valid_out === 1'b1 && vif.ready_out === 1'b1) begin
        item = floonoc_flit_item::type_id::create($sformatf("mon_out_p%0d", port_idx));
        item.from_flit(vif.data_out, port_idx, /*is_output*/ 1'b1, out_bp);
        item.obs_time = $realtime;
        out_bp = 1'b0;
        `uvm_info("MON", {"out: ", item.convert2string()}, UVM_HIGH)
        out_ap.write(item);
      end
    end
  endtask

endclass : floonoc_port_monitor
```

`tb/vip/floonoc_port_agent.sv`:
```systemverilog
// -----------------------------------------------------------------------------
// Agent for ONE port. Standard UVM shape:
//   monitor                                   always
//   sequencer + driver + stimulus checker     only when is_active == UVM_ACTIVE
// The parent env sets "port_idx" and "is_active" on the agent; the agent
// passes port_idx down to its children. Whoever owns the pins sets
// "port_vif" at the agent's path ("<agent>.*").
// -----------------------------------------------------------------------------
typedef uvm_sequencer #(floonoc_flit_item) floonoc_port_sequencer;

class floonoc_port_agent extends uvm_agent;

  `uvm_component_utils(floonoc_port_agent)

  floonoc_port_sequencer sqr;        // null when passive
  floonoc_port_driver    drv;        // null when passive
  floonoc_stim_checker   stim_chk;   // null when passive
  floonoc_port_monitor   mon;
  int unsigned           port_idx;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);   // reads "is_active" (enum, int or string)
    if (!uvm_config_db#(int unsigned)::get(this, "", "port_idx", port_idx)) begin
      `uvm_fatal("AGT", "port_idx not found in config_db")
    end
    uvm_config_db#(int unsigned)::set(this, "*", "port_idx", port_idx);
    mon = floonoc_port_monitor::type_id::create("mon", this);
    if (get_is_active() == UVM_ACTIVE) begin
      sqr      = floonoc_port_sequencer::type_id::create("sqr", this);
      drv      = floonoc_port_driver::type_id::create("drv", this);
      stim_chk = floonoc_stim_checker::type_id::create("stim_chk", this);
    end
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    if (get_is_active() == UVM_ACTIVE) begin
      drv.seq_item_port.connect(sqr.seq_item_export);
      drv.sent_ap.connect(stim_chk.exp_imp);
      mon.in_ap.connect(stim_chk.obs_imp);
    end
  endfunction

endclass : floonoc_port_agent
```

`tb/vip/floonoc_port_send_seq.sv`:
```systemverilog
// -----------------------------------------------------------------------------
// Sends a prepared list of items on ONE port sequencer, blocking until each
// is accepted. Typed on the BASE item (pitfall: a sequence typed on a
// subclass, started on a base-typed sequencer, breaks on responses); the
// items themselves may be any subclass.
// -----------------------------------------------------------------------------
class floonoc_port_send_seq extends uvm_sequence #(floonoc_flit_item);

  `uvm_object_utils(floonoc_port_send_seq)

  floonoc_flit_item items[$];

  function new(string name = "floonoc_port_send_seq");
    super.new(name);
  endfunction

  virtual task body();
    foreach (items[i]) begin
      start_item(items[i]);
      finish_item(items[i]);
    end
  endtask

endclass : floonoc_port_send_seq
```
`tb/vip/floonoc_vip_pkg.sv` include list becomes:
```systemverilog
  `include "floonoc_flit_item.sv"
  `include "floonoc_stim_checker.sv"
  `include "floonoc_port_driver.sv"
  `include "floonoc_port_monitor.sv"
  `include "floonoc_port_agent.sv"
  `include "floonoc_port_send_seq.sv"
```
Run: `./scripts/run_verilator.sh build-unit`
Expected: build PASS (driver/monitor/agent compile; they are exercised on the DUT in Task 3).

- [ ] **Step 17: Ladder runner** — create `scripts/run_ladder.sh`

```bash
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
      floonoc_unit_port_vif_test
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
```
Run: `chmod +x scripts/run_ladder.sh && ./scripts/run_ladder.sh unit`
Expected: `[ladder] unit: all 6 rungs PASS`.

Add to `Makefile` (and to `.PHONY`):
```make
# Test ladders: rungs in order, stop at the first failure (see scripts/run_ladder.sh)
ladder-unit:
	./scripts/run_ladder.sh unit

ladder-router:
	./scripts/run_ladder.sh router
```

- [ ] **Step 18: Router bench untouched**

Run: `make build && make run && ./scripts/trace_gate.sh check`
Expected: `run PASS`, `[trace_gate] IDENTICAL` (Task 2 added files and an include path only).

- [ ] **Step 19: Commit**
```bash
git add config/verilator.f tb/interfaces/floonoc_port_if.sv tb/vip tb/sequences/floonoc_router_flit_item.sv \
  tb/pkg/floonoc_unit_tb_pkg.sv tb/tests/floonoc_unit_tests.sv tb/top/tb_top_unit.sv \
  scripts/run_verilator.sh scripts/run_ladder.sh Makefile
git commit -m "feat(vip): shared port agent, flit item family and unit ladder

floonoc_vip_pkg: base flit item (wire fields, same_flit identity), port
driver/monitor/agent, stimulus checker and send sequence; router stimulus
subclass. Unit ladder (tb_top_unit, no DUT) with 6 rungs, run in order by
scripts/run_ladder.sh. Router bench not yet migrated."
```

---

### Task 3: Router bench on the shared VIP (serial stimulus, exact-diff gate)

**Files:**
- Create: `tb/env/floonoc_router_env_cfg.sv`, `tb/env/floonoc_router_env.sv`, `tb/sequences/floonoc_router_vsequencer.sv`
- Rewrite: `tb/sequences/floonoc_smoke_seq.sv`
- Modify: `tb/env/floonoc_scoreboard.sv`, `tb/coverage/floonoc_cov.sv`, `tb/tests/floonoc_smoke_test.sv`, `tb/tests/floonoc_negative_tests.sv`, `tb/tests/floonoc_trace_test.sv`, `tb/top/tb_top.sv`, `scripts/run_verilator.sh`, `Makefile`
- Rename: `tb/pkg/floonoc_uvm_pkg.sv` → `tb/pkg/floonoc_router_tb_pkg.sv`
- Delete: `tb/env/floonoc_env.sv`, `tb/agents/floonoc_driver.sv`, `tb/agents/floonoc_monitor.sv`, `tb/agents/floonoc_agent.sv`, `tb/sequences/floonoc_flit_item.sv`, `tb/interfaces/floonoc_router_if.sv`

- [ ] **Step 1: Env config** — `tb/env/floonoc_router_env_cfg.sv`
```systemverilog
// -----------------------------------------------------------------------------
// Router env configuration. Default: every port active (the standalone
// router bench). A port set UVM_PASSIVE gets a monitor only; something else
// (a stub, a real NI) drives its pins.
// -----------------------------------------------------------------------------
class floonoc_router_env_cfg extends uvm_object;

  `uvm_object_utils(floonoc_router_env_cfg)

  uvm_active_passive_enum port_active [NumPorts];

  function new(string name = "floonoc_router_env_cfg");
    super.new(name);
    foreach (port_active[p]) port_active[p] = UVM_ACTIVE;
  endfunction

endclass : floonoc_router_env_cfg
```

- [ ] **Step 2: Virtual sequencer** — `tb/sequences/floonoc_router_vsequencer.sv`
```systemverilog
// -----------------------------------------------------------------------------
// Virtual sequencer: one handle per port sequencer (null for a passive port)
// and a port interface used only for clock-aligned waits ("clk_vif").
// -----------------------------------------------------------------------------
class floonoc_router_vsequencer extends uvm_sequencer;

  `uvm_component_utils(floonoc_router_vsequencer)

  floonoc_port_sequencer  sqr [NumPorts];
  virtual floonoc_port_if vif;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(virtual floonoc_port_if)::get(this, "", "clk_vif", vif)) begin
      `uvm_fatal("VSQR", "clk_vif not found in config_db")
    end
  endfunction

endclass : floonoc_router_vsequencer
```

- [ ] **Step 3: Router env** — `tb/env/floonoc_router_env.sv` (and `git rm tb/env/floonoc_env.sv`)
```systemverilog
// -----------------------------------------------------------------------------
// Router env: one floonoc_port_agent per router port (port_north ...
// port_eject), a monitor-fed scoreboard, coverage and a virtual sequencer.
//
// Expectations come from every port MONITOR's in_ap (what the DUT actually
// received), so the env still checks when a port is passive. The protection
// against a self-certifying driver encode bug lives in each active agent's
// stimulus checker (see floonoc_stim_checker, N4).
// -----------------------------------------------------------------------------
class floonoc_router_env extends uvm_env;

  `uvm_component_utils(floonoc_router_env)

  floonoc_router_env_cfg    cfg;
  floonoc_port_agent        port [NumPorts];
  floonoc_scoreboard        sb;
  floonoc_cov               cov;
  floonoc_router_vsequencer vsqr;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(floonoc_router_env_cfg)::get(this, "", "cfg", cfg)) begin
      cfg = floonoc_router_env_cfg::type_id::create("cfg");
    end
    for (int unsigned p = 0; p < NumPorts; p++) begin
      string n = port_agent_name(p);
      uvm_config_db#(int unsigned)::set(this, n, "port_idx", p);
      uvm_config_db#(uvm_active_passive_enum)::set(this, n, "is_active", cfg.port_active[p]);
      uvm_config_db#(xy_id_t)::set(this, {n, ".mon"}, "exp_src_id", port_tag(p));
      port[p] = floonoc_port_agent::type_id::create(n, this);
    end
    sb   = floonoc_scoreboard::type_id::create("sb", this);
    cov  = floonoc_cov::type_id::create("cov", this);
    vsqr = floonoc_router_vsequencer::type_id::create("vsqr", this);
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    for (int unsigned p = 0; p < NumPorts; p++) begin
      port[p].mon.in_ap.connect(sb.in_imp);
      port[p].mon.out_ap.connect(sb.out_imp);
      port[p].mon.out_ap.connect(cov.analysis_export);
      vsqr.sqr[p] = port[p].sqr;
    end
  endfunction

endclass : floonoc_router_env
```

- [ ] **Step 4: Scoreboard on the base item** (`tb/env/floonoc_scoreboard.sv`)

Replace the header paragraph above `` `uvm_analysis_imp_decl(_in) `` so it ends with:
```
//
// Fed from the port MONITORS: write_in gets every input handshake (keyed on
// the physical input port, item.in_port), write_out every output handshake
// (source port recovered from hdr.src_id via tag_port()).
```
Replace `write_in`:
```systemverilog
  virtual function void write_in(floonoc_flit_item orig);
    floonoc_flit_item t;
    int unsigned eo;
    if (!$cast(t, orig.clone())) begin
      `uvm_fatal("SB", "floonoc_scoreboard::write_in: $cast of clone() failed")
    end
    eo = 32'(exp_out_port(t.dst_id));
    if (int'(n_accepted) == corrupt_payload_idx) begin
      t.payload = t.payload ^ payload_t'(1);
      `uvm_info("SB_NEG", $sformatf("injected payload corruption on accepted flit #%0d", n_accepted), UVM_LOW)
    end
    if (int'(n_accepted) == corrupt_route_idx) begin
      eo = (eo + 1) % NumPorts;
      `uvm_info("SB_NEG", $sformatf("injected wrong-output expectation on accepted flit #%0d", n_accepted), UVM_LOW)
    end
    n_accepted++;
    expected[t.in_port][eo].push_back(t);
  endfunction
```
(Keep the comment above it about cloning; change "driver's sent_ap" to "monitor's in_ap" — the same handle also reaches the stimulus checker.)
Replace `write_out`:
```systemverilog
  virtual function void write_out(floonoc_flit_item t);
    floonoc_flit_item exp;
    int unsigned src = tag_port(t.src_id);
    int unsigned eo  = 32'(exp_out_port(t.dst_id));
    n_delivered++;

    // R5: unexpected source or spurious flit
    if (src >= NumPorts) begin
      n_mismatched++;
      `uvm_error("SB", $sformatf("output flit with unknown src encoding: %s", t.convert2string()))
      return;
    end
    if (expected[src][t.out_port].size() == 0) begin
      n_mismatched++;
      `uvm_error("SB", $sformatf(
        "unexpected flit at output %0d(%s) (nothing pending from input %0d): %s",
        t.out_port, dir_name(t.out_port), src, t.convert2string()))
      return;
    end

    // R6: per-pair ordering — the oldest pending flit must be this one
    exp = expected[src][t.out_port].pop_front();

    // R1: routing — double-check against the observed flit's own header
    if (eo != t.out_port) begin
      n_mismatched++;
      `uvm_error("SB", $sformatf(
        "routing violation: flit for (%0d,%0d) seen at port %0d(%s), expected %0d(%s)",
        t.dst_id.x, t.dst_id.y, t.out_port, dir_name(t.out_port), eo, dir_name(eo)))
      return;
    end

    // R2: payload + header integrity
    if (!t.same_flit(exp)) begin
      n_mismatched++;
      `uvm_error("SB", $sformatf("integrity/order mismatch:\n  expected: %s\n  observed: %s",
                                 exp.convert2string(), t.convert2string()))
      return;
    end

    if (trace_en) begin
      `uvm_info("TRACE", $sformatf("t=%0t in=%0d out=%0d dst=(%0d,%0d) payload=0x%016h",
                $time, src, t.out_port, t.dst_id.x, t.dst_id.y, t.payload), UVM_LOW)
    end
    n_matched++;
  endfunction
```
(`pending_count`, `dump_pending`, `check_phase`, `report_phase` unchanged.)

- [ ] **Step 5: Coverage on the base item** (`tb/coverage/floonoc_cov.sv`) — replace `write`:
```systemverilog
  virtual function void write(floonoc_flit_item t);
    flit_cg.sample(tag_port(t.src_id), t.out_port, t.backpressured);
    n_sampled++;
  endfunction
```
Header: "subscribes to the monitor's output analysis port" → "subscribes to every port monitor's out_ap".

- [ ] **Step 6: Smoke virtual sequence** — rewrite `tb/sequences/floonoc_smoke_seq.sv`
```systemverilog
// -----------------------------------------------------------------------------
// Smoke virtual sequence (runs on env.vsqr): 10 deterministic directed flits
// (every input port and every output direction at least once), then
// num_random constrained-random legal flits. Each flit is sent on its own
// input port's sequencer and the sequence waits for its handshake, so this
// phase is SERIAL: one flit in flight at a time (Task 5 adds a concurrent
// phase). Any N-test injection index must land in the directed phase.
// -----------------------------------------------------------------------------
class floonoc_smoke_seq extends uvm_sequence;

  `uvm_object_utils(floonoc_smoke_seq)
  `uvm_declare_p_sequencer(floonoc_router_vsequencer)

  int unsigned num_random = 15;

  // src_port, dst_x, dst_y — each row justified in docs/verification_plan.md.
  // Directions: North=0 East=1 South=2 West=3 Eject=4; router at (1,1).
  typedef struct {
    int unsigned src;
    bit [1:0]    x;
    bit [1:0]    y;
  } directed_t;

  localparam directed_t DirectedFlits [10] = '{
    '{4, 2'd2, 2'd1},  // Eject -> East
    '{4, 2'd0, 2'd1},  // Eject -> West
    '{4, 2'd1, 2'd2},  // Eject -> North
    '{4, 2'd1, 2'd0},  // Eject -> South
    '{0, 2'd1, 2'd1},  // North -> Eject
    '{0, 2'd1, 2'd0},  // North -> South
    '{1, 2'd0, 2'd1},  // East  -> West
    '{2, 2'd1, 2'd2},  // South -> North
    '{3, 2'd2, 2'd1},  // West  -> East
    '{3, 2'd1, 2'd1}   // West  -> Eject
  };

  function new(string name = "floonoc_smoke_seq");
    super.new(name);
  endfunction

  function floonoc_router_flit_item directed(int unsigned src, int unsigned x, int unsigned y,
                                             longint unsigned pl, string name);
    floonoc_router_flit_item it = floonoc_router_flit_item::type_id::create(name);
    it.src_port = src;
    it.dst_x    = x;
    it.dst_y    = y;
    it.payload  = payload_t'(pl);
    it.fill_wire();
    return it;
  endfunction

  // Send one flit on its input port's sequencer; returns after the handshake.
  task send(floonoc_router_flit_item it);
    floonoc_port_send_seq s;
    if (p_sequencer.sqr[it.src_port] == null) begin
      `uvm_fatal("SEQ", $sformatf("port %0d(%s) is passive in this env; it cannot inject",
                                  it.src_port, dir_name(it.src_port)))
    end
    s = floonoc_port_send_seq::type_id::create($sformatf("send_%s", it.get_name()));
    s.items.push_back(it);
    s.start(p_sequencer.sqr[it.src_port], this);
  endtask

  // Start several flits on DIFFERENT ports in the same clock cycle.
  task send_parallel(floonoc_router_flit_item its[$]);
    @(posedge p_sequencer.vif.clk);
    foreach (its[i]) begin
      fork
        automatic int k = i;
        send(its[k]);
      join_none
    end
    wait fork;
  endtask

  virtual task body();
    floonoc_router_flit_item it;
    foreach (DirectedFlits[i]) begin
      it = directed(DirectedFlits[i].src, DirectedFlits[i].x, DirectedFlits[i].y,
                    64'hFACE_0000_0000_0000 + 64'(i), $sformatf("directed_%0d", i));
      send(it);
      `uvm_info("SEQ", {"directed: ", it.convert2string()}, UVM_MEDIUM)
    end
    repeat (num_random) begin
      it = floonoc_router_flit_item::type_id::create("rand_item");
      if (it.randomize() == 0) begin
        `uvm_error("SEQ", "randomize() failed")
      end
      send(it);
      `uvm_info("SEQ", {"random:   ", it.convert2string()}, UVM_MEDIUM)
    end
  endtask

endclass : floonoc_smoke_seq
```

- [ ] **Step 7: Tests** — `tb/tests/floonoc_smoke_test.sv`:
  - `floonoc_env env;` → `floonoc_router_env env;` and `env = floonoc_router_env::type_id::create("env", this);`
  - `run_stimulus`: `seq.start(env.vsqr);`
  - add the expected-count check used by the ladder:
    ```systemverilog
      // Ladder rungs set this to the exact number of flits that must match;
      // -1 = any non-zero number (smoke).
      int exp_matched = -1;
    ```
    and in `report_phase` extend `fail`:
    ```systemverilog
               (env.sb.n_matched == 0) || (env.sb.n_mismatched > 0) ||
               (exp_matched >= 0 && int'(env.sb.n_matched) != exp_matched);
    ```
  `tb/tests/floonoc_trace_test.sv`: `"env.agent.drv"` → `"env.port_*.drv"`; `seq.start(env.agent.sqr)` → `seq.start(env.vsqr)`.
  `tb/tests/floonoc_negative_tests.sv`:
  - N3: `"env.agent.drv"` → `"env.port_*.drv"`.
  - N4: `"env.agent.drv"` → `"env.port_eject.drv"` and replace its header comment with:
    ```
    // N4: drive the Eject port's first flit (directed row 0, Eject->(2,1)=East)
    // with its destination x/y SWAPPED on the wire, while the driver's sent_ap
    // publishes the true intent. The swapped flit (1,2)=North is still legal,
    // so the DUT delivers it — and the monitor-fed scoreboard, which keys on
    // the wire, MATCHES it. Only the Eject agent's stimulus checker (intent vs
    // wire) can catch this; the run must show "stimulus mismatch at port 4"
    // and a scoreboard with mismatched=0.
    ```
  - header: `rows N1-N4` stays.

- [ ] **Step 8: Package rename** — `git mv tb/pkg/floonoc_uvm_pkg.sv tb/pkg/floonoc_router_tb_pkg.sv`, then make it:
```systemverilog
// -----------------------------------------------------------------------------
// UVM package for the FlooNoC single-router bench, built on the shared VIP
// (floonoc_vip_pkg). Compilation-order-safe: included in dependency order.
// -----------------------------------------------------------------------------
`include "uvm_macros.svh"

package floonoc_router_tb_pkg;

  import uvm_pkg::*;
  import floo_pkg::*;
  import floo_tb_common_pkg::*;
  import floo_tb_router_pkg::*;
  import floonoc_vip_pkg::*;

  `include "floonoc_router_flit_item.sv"
  `include "floonoc_router_vsequencer.sv"
  `include "floonoc_smoke_seq.sv"
  `include "floonoc_scoreboard.sv"
  `include "floonoc_cov.sv"
  `include "floonoc_router_env_cfg.sv"
  `include "floonoc_router_env.sv"
  `include "floonoc_smoke_test.sv"
  `include "floonoc_negative_tests.sv"
  `include "floonoc_trace_test.sv"

endpackage : floonoc_router_tb_pkg
```
Delete the replaced files:
```bash
git rm tb/agents/floonoc_driver.sv tb/agents/floonoc_monitor.sv tb/agents/floonoc_agent.sv \
       tb/sequences/floonoc_flit_item.sv tb/interfaces/floonoc_router_if.sv
```

- [ ] **Step 9: `tb/top/tb_top.sv` on port interfaces**

Imports: replace `import floonoc_uvm_pkg::*;` with `import floonoc_router_tb_pkg::*;`.
Replace the block from `floonoc_router_if rif (...)` through the end of `gen_if_map` with:
```systemverilog
  // One interface per router port; env.port_<dir> drives or observes each.
  floonoc_port_if pif [NumPorts] (.clk(clk), .rst_n(rst_n));

  // DUT ports are [port][virt_channel] (NumVirtChannels == 1).
  logic  [NumPorts-1:0][0:0] dut_valid_in, dut_ready_in;
  logic  [NumPorts-1:0][0:0] dut_valid_out, dut_ready_out;
  flit_t [NumPorts-1:0][0:0] dut_data_in, dut_data_out;

  // Flat copies for the protocol SVA (read-only).
  logic [NumPorts-1:0] sva_valid_in, sva_ready_in, sva_valid_out, sva_ready_out;

  for (genvar p = 0; p < NumPorts; p++) begin : gen_port
    assign dut_valid_in[p][0]  = pif[p].valid_in;
    assign dut_data_in[p][0]   = pif[p].data_in;
    assign dut_ready_out[p][0] = pif[p].ready_out;
    assign pif[p].ready_in     = dut_ready_in[p][0];
    assign pif[p].valid_out    = dut_valid_out[p][0];
    assign pif[p].data_out     = dut_data_out[p][0];
    assign sva_valid_in[p]     = pif[p].valid_in;
    assign sva_ready_in[p]     = pif[p].ready_in;
    assign sva_valid_out[p]    = pif[p].valid_out;
    assign sva_ready_out[p]    = pif[p].ready_out;
    // Time-0 set, no delay: runs before UVM's build phase. Path ends in
    // "<agent>.*" so only that agent's children see it.
    initial uvm_config_db#(virtual floonoc_port_if)::set(
        null, $sformatf("uvm_test_top.env.%s.*", port_agent_name(p)), "port_vif", pif[p]);
  end
```
SVA instance connections: `rif.valid_in` → `sva_valid_in`, `rif.ready_in` → `sva_ready_in`, `rif.valid_out` → `sva_valid_out`, `rif.ready_out` → `sva_ready_out`.
UVM entry: replace `uvm_config_db#(virtual floonoc_router_if)::set(null, "*", "vif", rif);` with
```systemverilog
    uvm_config_db#(virtual floonoc_port_if)::set(null, "uvm_test_top.env.vsqr", "clk_vif", pif[0]);
```
Header comment: "purpose-built interface" → "one floonoc_port_if per router port".

- [ ] **Step 10: Source list** (`scripts/run_verilator.sh`) — `TB_SOURCES` becomes:
```bash
TB_SOURCES=(
  config/dut_config.svh
  tb/pkg/floo_tb_common_pkg.sv
  tb/pkg/floo_tb_router_pkg.sv
  tb/interfaces/floonoc_port_if.sv
  tb/assertions/floonoc_router_sva.sv
  tb/vip/floonoc_vip_pkg.sv
  tb/pkg/floonoc_router_tb_pkg.sv
  tb/top/tb_top.sv
)
```
`Makefile` `run-negative` N4 line:
```make
	./scripts/run_verilator.sh run-neg floonoc_neg_encode_test  'stimulus mismatch at port 4'
```

- [ ] **Step 11: Build**

Run: `make lint && make build`
Expected: both PASS, `grep -c '%Warning' logs/build_fst.log` = 0.

- [ ] **Step 12: Exact-diff gate (behavior-neutral)**

Run: `./scripts/trace_gate.sh check`
Expected: `[trace_gate] IDENTICAL (10 lines)`. A difference means the restructure changed timing or routing: inspect the two files (`logs/baseline/router_trace.txt`, `logs/trace_now.txt`) before anything else; do not re-record the baseline.

- [ ] **Step 13: Semantic gates**

Run: `make run && make run-negative`
Expected: `[SB] accepted=25 delivered=25 matched=25 mismatched=0 pending=0`, `TEST PASSED`; `all 4 fault injections were caught`.
Then prove the scoreboard alone is blind to N4:
`grep -E '\[SB\] accepted|stimulus mismatch' logs/run_floonoc_neg_encode_test.log`
Expected: one `stimulus mismatch at port 4` line and `[SB] accepted=25 delivered=25 matched=25 mismatched=0`.

- [ ] **Step 14: Commit**
```bash
git add -A tb scripts/run_verilator.sh Makefile
git commit -m "refactor(router): router bench on the shared VIP

floonoc_router_env: five floonoc_port_agents, monitor-fed scoreboard and
coverage, virtual sequencer. The smoke sequence is a virtual sequence
sending each flit on its own port; still serial. Trace gate identical,
smoke 25/25, N1-N4 caught; N4 now by the Eject agent's stimulus checker
(the monitor-fed scoreboard reports mismatched=0 for it)."
```

---

### Task 4: Router ladder rungs 1–6

**Files:**
- Create: `tb/tests/floonoc_router_ladder_tests.sv`
- Modify: `tb/pkg/floonoc_router_tb_pkg.sv`, `tb/top/tb_top.sv`

- [ ] **Step 1: Create the rung tests** — `tb/tests/floonoc_router_ladder_tests.sv`
```systemverilog
// -----------------------------------------------------------------------------
// Router ladder: each rung adds one shape over the one below; run in order by
// scripts/run_ladder.sh router, which stops at the first failure. Every rung
// sets exp_matched, so "passed with fewer flits than intended" is a failure.
// Router at (1,1): North=0 East=1 South=2 West=3 Eject=4.
// -----------------------------------------------------------------------------
// Each rung = a small virtual sequence that subclasses floonoc_smoke_seq
// (reusing its send / send_parallel / directed helpers) and overrides body(),
// plus a test that starts it on env.vsqr like any other sequence.

class floonoc_rung1_seq extends floonoc_smoke_seq;
  `uvm_object_utils(floonoc_rung1_seq)
  function new(string name = "floonoc_rung1_seq"); super.new(name); endfunction
  virtual task body();
    send(directed(4, 2, 1, 64'hA1, "r1"));                       // Eject -> East
  endtask
endclass

class floonoc_rung2_seq extends floonoc_smoke_seq;
  `uvm_object_utils(floonoc_rung2_seq)
  function new(string name = "floonoc_rung2_seq"); super.new(name); endfunction
  virtual task body();
    send(directed(4, 2, 1, 64'hB1, "r2_e"));                     // -> East
    send(directed(4, 0, 1, 64'hB2, "r2_w"));                     // -> West
    send(directed(4, 1, 2, 64'hB3, "r2_n"));                     // -> North
    send(directed(4, 1, 0, 64'hB4, "r2_s"));                     // -> South
    send(directed(0, 1, 1, 64'hB5, "r2_j"));                     // North -> Eject
  endtask
endclass

class floonoc_rung3_seq extends floonoc_smoke_seq;
  `uvm_object_utils(floonoc_rung3_seq)
  function new(string name = "floonoc_rung3_seq"); super.new(name); endfunction
  virtual task body();
    send(directed(0, 1, 1, 64'hC0, "r3_n"));                     // North -> Eject
    send(directed(1, 0, 1, 64'hC1, "r3_e"));                     // East  -> West
    send(directed(2, 1, 1, 64'hC2, "r3_s"));                     // South -> Eject
    send(directed(3, 2, 1, 64'hC3, "r3_w"));                     // West  -> East
    send(directed(4, 2, 1, 64'hC4, "r3_j"));                     // Eject -> East
  endtask
endclass

class floonoc_rung4_seq extends floonoc_smoke_seq;
  `uvm_object_utils(floonoc_rung4_seq)
  function new(string name = "floonoc_rung4_seq"); super.new(name); endfunction
  virtual task body();
    floonoc_router_flit_item its[$];
    its.push_back(directed(3, 2, 1, 64'hD3, "r4_w"));            // West -> East
    its.push_back(directed(1, 0, 1, 64'hD1, "r4_e"));            // East -> West
    send_parallel(its);
  endtask
endclass

class floonoc_rung5_seq extends floonoc_smoke_seq;
  `uvm_object_utils(floonoc_rung5_seq)
  function new(string name = "floonoc_rung5_seq"); super.new(name); endfunction
  virtual task body();
    floonoc_router_flit_item its[$];
    its.push_back(directed(0, 1, 1, 64'hE0, "r5_n"));            // North -> Eject
    its.push_back(directed(2, 1, 1, 64'hE2, "r5_s"));            // South -> Eject
    its.push_back(directed(3, 1, 1, 64'hE3, "r5_w"));            // West  -> Eject
    send_parallel(its);
  endtask
endclass

class floonoc_rung6_seq extends floonoc_smoke_seq;
  `uvm_object_utils(floonoc_rung6_seq)
  function new(string name = "floonoc_rung6_seq"); super.new(name); endfunction
  virtual task body();
    send(directed(0, 1, 1, 64'hF0, "r6_n"));                     // North -> Eject (stub is the sink)
  endtask
endclass


// Rung 1: one flit, Eject -> East.
class floonoc_rung1_one_flit_test extends floonoc_smoke_test;
  `uvm_component_utils(floonoc_rung1_one_flit_test)
  function new(string name, uvm_component parent); super.new(name, parent); exp_matched = 1; endfunction
  virtual task run_stimulus();
    floonoc_rung1_seq s = floonoc_rung1_seq::type_id::create("s");
    s.start(env.vsqr);
  endtask
endclass

// Rung 2: one flit out of every output port (serial).
class floonoc_rung2_every_output_test extends floonoc_smoke_test;
  `uvm_component_utils(floonoc_rung2_every_output_test)
  function new(string name, uvm_component parent); super.new(name, parent); exp_matched = 5; endfunction
  virtual task run_stimulus();
    floonoc_rung2_seq s = floonoc_rung2_seq::type_id::create("s");
    s.start(env.vsqr);
  endtask
endclass

// Rung 3: one flit into every input port (serial).
class floonoc_rung3_every_input_test extends floonoc_smoke_test;
  `uvm_component_utils(floonoc_rung3_every_input_test)
  function new(string name, uvm_component parent); super.new(name, parent); exp_matched = 5; endfunction
  virtual task run_stimulus();
    floonoc_rung3_seq s = floonoc_rung3_seq::type_id::create("s");
    s.start(env.vsqr);
  endtask
endclass

// Rung 4: two ports inject in the same cycle to DIFFERENT outputs.
class floonoc_rung4_parallel_test extends floonoc_smoke_test;
  `uvm_component_utils(floonoc_rung4_parallel_test)
  function new(string name, uvm_component parent); super.new(name, parent); exp_matched = 2; endfunction
  virtual task run_stimulus();
    floonoc_rung4_seq s = floonoc_rung4_seq::type_id::create("s");
    s.start(env.vsqr);
  endtask
endclass

// Rung 5: three ports inject in the same cycle to the SAME output (contention).
class floonoc_rung5_contention_test extends floonoc_smoke_test;
  `uvm_component_utils(floonoc_rung5_contention_test)
  function new(string name, uvm_component parent); super.new(name, parent); exp_matched = 3; endfunction
  virtual task run_stimulus();
    floonoc_rung5_seq s = floonoc_rung5_seq::type_id::create("s");
    s.start(env.vsqr);
  endtask
endclass

// Rung 6: the Eject port is PASSIVE and driven by the tb_top stub
// (+eject_stub): 2 flits in through Eject, and the stub is the always-ready
// sink of Eject's output. One active flit North -> Eject exits through it.
class floonoc_rung6_passive_port_test extends floonoc_smoke_test;
  `uvm_component_utils(floonoc_rung6_passive_port_test)
  function new(string name, uvm_component parent); super.new(name, parent); exp_matched = 3; endfunction

  virtual function void build_phase(uvm_phase phase);
    floonoc_router_env_cfg cfg;
    if (!$test$plusargs("eject_stub")) begin
      `uvm_fatal("TEST", "floonoc_rung6_passive_port_test needs +eject_stub (tb_top drives the Eject port)")
    end
    cfg = floonoc_router_env_cfg::type_id::create("cfg");
    cfg.port_active[32'(Eject)] = UVM_PASSIVE;
    uvm_config_db#(floonoc_router_env_cfg)::set(this, "env", "cfg", cfg);
    super.build_phase(phase);
  endfunction

  virtual task run_stimulus();
    floonoc_rung6_seq s = floonoc_rung6_seq::type_id::create("s");
    s.start(env.vsqr);
    wait (env.sb.n_accepted >= 3);                               // + the stub's 2 flits
  endtask

  virtual function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    if (env.port[32'(Eject)].drv != null || env.port[32'(Eject)].sqr != null ||
        env.port[32'(Eject)].stim_chk != null) begin
      `uvm_error("TEST", "port_eject is passive but built a driver, sequencer or stimulus checker")
    end
  endfunction
endclass
```

Add `` `include "floonoc_router_ladder_tests.sv" `` at the end of `tb/pkg/floonoc_router_tb_pkg.sv`.

- [ ] **Step 2: Rungs 1–5 pass**

Run:
```bash
make build
for t in floonoc_rung1_one_flit_test floonoc_rung2_every_output_test floonoc_rung3_every_input_test \
         floonoc_rung4_parallel_test floonoc_rung5_contention_test; do ./scripts/run_verilator.sh run-test $t || break; done
```
Expected: five `run-test PASS`. For rung 4, confirm the two handshakes share a timestamp:
`grep 'MON.*in :' logs/run_floonoc_rung4_parallel_test.log` needs `+UVM_VERBOSITY=UVM_HIGH`; run
`./scripts/run_verilator.sh run-test floonoc_rung4_parallel_test +UVM_VERBOSITY=UVM_HIGH && grep 'in : ' logs/run_floonoc_rung4_parallel_test.log`
Expected: two `in :` lines with the same `@ <time>`.

- [ ] **Step 3: Rung 6 fails without the stub**

Run: `./scripts/run_verilator.sh run-test floonoc_rung6_passive_port_test +eject_stub; echo rc=$?`
Expected: FAIL (rc≠0): no stub drives the Eject pins, so the sequence never sees 3 accepted flits and the watchdog reports `forward progress stopped` (X on the undriven port may add other errors).

- [ ] **Step 4: Add the stub to `tb/top/tb_top.sv`** (after the `gen_port` loop)
```systemverilog
  // ---------------------------------------------------------------------------
  // +eject_stub: a wire-level stand-in for a real NI on the Eject port, used
  // only by floonoc_rung6_passive_port_test (which makes env.port_eject
  // passive, so no UVM driver writes these pins). Sends two flits in through
  // Eject, holding valid/data until ready, and is an always-ready sink of the
  // Eject output.
  // ---------------------------------------------------------------------------
  localparam int unsigned EjectP = 32'(Eject);

  initial begin : eject_stub
    floonoc_router_flit_item it;
    int unsigned dx [2] = '{2, 0};
    if ($test$plusargs("eject_stub")) begin
      pif[EjectP].valid_in  = 1'b0;
      pif[EjectP].data_in   = '0;
      pif[EjectP].ready_out = 1'b1;
      wait (rst_n === 1'b1);
      @(posedge clk);
      foreach (dx[i]) begin
        it = new($sformatf("stub_%0d", i));
        it.src_port = EjectP;
        it.dst_x    = dx[i];
        it.dst_y    = 1;
        it.payload  = payload_t'(64'h5700_0000_0000_0000 + 64'(i));
        it.fill_wire();
        pif[EjectP].valid_in <= 1'b1;
        pif[EjectP].data_in  <= it.as_flit();
        do @(posedge clk); while (!(pif[EjectP].valid_in === 1'b1 && pif[EjectP].ready_in === 1'b1));
        pif[EjectP].valid_in <= 1'b0;
      end
    end
  end
```

- [ ] **Step 5: Rung 6 passes, full router ladder passes**

Run: `make build && ./scripts/run_verilator.sh run-test floonoc_rung6_passive_port_test +eject_stub && ./scripts/run_ladder.sh router`
Expected: rung 6 `run-test PASS` with `[SB] accepted=3 delivered=3 matched=3`; `[ladder] router: all 7 rungs PASS` and `all 4 fault injections were caught`.

- [ ] **Step 6: Trace gate still identical**

Run: `./scripts/trace_gate.sh check` — Expected: `IDENTICAL`.

- [ ] **Step 7: Commit**
```bash
git add tb/tests/floonoc_router_ladder_tests.sv tb/pkg/floonoc_router_tb_pkg.sv tb/top/tb_top.sv
git commit -m "test(router): router ladder rungs 1-6

One flit; every output; every input; two ports in one cycle; three-way
contention; a passive Eject port driven by a wire-level stub. Each rung
checks its exact matched count."
```

---

### Task 5: Concurrent phase in the smoke sequence (behavior change, semantic gate)

**Files:** Modify `tb/sequences/floonoc_smoke_seq.sv`, `tb/tests/floonoc_trace_test.sv`

- [ ] **Step 1: Concurrent phase**

Add a field after `num_random`:
```systemverilog
  // Concurrent phase: rounds of 2..NumPorts flits started on different ports
  // in the same cycle. Multiple flits in flight; arbitration and contention.
  int unsigned num_concurrent = 8;
```
Append to `body()` after the random loop:
```systemverilog
    repeat (num_concurrent) begin
      floonoc_router_flit_item its[$];
      int unsigned ports[$];
      int unsigned k;
      for (int unsigned p = 0; p < NumPorts; p++) if (p_sequencer.sqr[p] != null) ports.push_back(p);
      ports.shuffle();
      k = $urandom_range(ports.size(), 2);
      for (int unsigned j = 0; j < k; j++) begin
        it = floonoc_router_flit_item::type_id::create("conc_item");
        if (it.randomize() with { src_port == ports[j]; } == 0) begin
          `uvm_error("SEQ", "randomize() with src_port failed")
        end
        its.push_back(it);
      end
      send_parallel(its);
      `uvm_info("SEQ", $sformatf("concurrent: %0d flits in one cycle", k), UVM_MEDIUM)
    end
```
Update the header: "This phase is SERIAL..." → "The directed and random phases are SERIAL (one flit in flight); the concurrent phase starts 2..5 flits on different ports in one cycle. N-test injection indices must land in the directed phase."

`tb/tests/floonoc_trace_test.sv` `run_stimulus`: add `seq.num_concurrent = 0;` next to `seq.num_random = 0;` (the trace gate stays directed-only).

- [ ] **Step 2: Gates**

Run: `make build && ./scripts/trace_gate.sh check && make run && make run-negative && ./scripts/run_ladder.sh router`
Expected: trace `IDENTICAL`; smoke `TEST PASSED` with `accepted == delivered == matched`, `mismatched=0`, `pending=0` (the total is now 25 + the concurrent flits, seed-dependent); `all 4 fault injections were caught`; ladder all PASS.
Run 3 more seeds: `for s in 1 2 3; do ./scripts/run_verilator.sh run-test floonoc_smoke_test +verilator+seed+$s || break; done` — Expected: three PASS.

- [ ] **Step 3: Record the new baseline**
```bash
cp logs/run.log logs/baseline/router_smoke_concurrent.log
grep -E '\[SB\] accepted|\[COV\]' logs/run.log
```
Note both lines for Task 6's docs.

- [ ] **Step 4: Commit**
```bash
git add tb/sequences/floonoc_smoke_seq.sv tb/tests/floonoc_trace_test.sv
git commit -m "feat(router): concurrent phase - several flits in flight

The smoke sequence ends with rounds of 2..5 flits started on different
ports in the same cycle. Smoke, negatives and the router ladder pass;
the trace gate stays directed-only and identical."
```

---

### Task 6: Mesh untouched check, docs, spec sync

**Files:** Modify `docs/verification_plan.md`, `docs/uvm_coverage.md`, `docs/known_issues.md`, `docs/compatibility.md`, `docs/superpowers/specs/2026-10-31-shared-vip-design.md`, `docs/superpowers/plans/2026-10-31-sp2-mesh-on-shared-agent.md`

- [ ] **Step 1: Mesh still green and unchanged**

Run:
```bash
make build-mesh && make run-mesh && make run-negative-mesh
diff <(grep -E '\[(SB|LAT|COV)\]' logs/baseline/mesh_smoke.log | sed 's/.*\[/[/') \
     <(grep -E '\[(SB|LAT|COV)\]' logs/run_mesh.log | sed 's/.*\[/[/') && echo MESH-UNCHANGED
```
Expected: `mesh run PASS`, `all 5 fault injections were caught`, `MESH-UNCHANGED`.

- [ ] **Step 2: Find every stale reference**

Run: `grep -rn "floo_tb_types_pkg\|floonoc_router_if\|floonoc_uvm_pkg\|floonoc_agent\b\|floonoc_driver\b\|floonoc_monitor\b\|floonoc_env\b\|env\.agent\.drv\|env\.agent\.sqr" docs README.md 2>/dev/null | grep -v superpowers`
Update each hit to the new name (`floo_tb_common_pkg`/`floo_tb_router_pkg`, `floonoc_port_if`, `floonoc_router_tb_pkg`, `floonoc_port_agent`/`_driver`/`_monitor`, `floonoc_router_env`, `env.port_*.drv`). Mesh-bench references (`env.agent.drv_*`, `floonoc_mesh_*`) stay — SP2 changes them.

- [ ] **Step 3: Specific doc rows**

- `docs/verification_plan.md` N3 row: config path `env.port_*.drv`. N4 row becomes:
  `| N4 | Eject port's first flit (directed row 0, Eject→(2,1)=East) encoded with dst_x/dst_y swapped → (1,2)=North, while the driver's sent_ap publishes the intent | corrupt_encode_idx (config_db, env.port_eject.drv) | stimulus checker in the Eject port agent (intent vs wire); the monitor-fed scoreboard reports mismatched=0 | stimulus mismatch at port 4 | **passing** (caught) |`
  Add a requirement row for the stimulus check (next free R number: `grep -n "^| R[0-9]" docs/verification_plan.md | tail -1`): `| R<n> | Stimulus: every accepted flit on an active port equals the sequence's intent (src_id, dst_id, payload), in order | A8 | floonoc_stim_checker | per-port in-order queue compare | N4 | — | **passing** |`.
  Add a "Test ladders" subsection listing the 6 unit rungs and 6 router rungs with one line each (names from `scripts/run_ladder.sh`) and `make ladder-unit` / `make ladder-router`.
- `docs/uvm_coverage.md`: add rows `| per-port agent with is_active | floonoc_port_agent ×5 (router) | rung 6 passive Eject |`, `| uvm_declare_p_sequencer virtual sequence | floonoc_smoke_seq on floonoc_router_vsequencer | smoke, ladder |`, `| fork/join_none + wait fork in a sequence | send_parallel | rungs 4-5, concurrent phase |`, `| class hierarchy item + post_randomize | floonoc_router_flit_item | unit rung 3 |`, `| uvm_comparer check_type pitfall avoided | same_flit() | unit rung 2 |`.
- `docs/known_issues.md`: new KI "Passive ports: scoreboards trust the wire" with the three limits (shared decoder self-certifies on a passive port; a real NI's encode bug passes the block scoreboard; a handshake missed on both input and output is silent on a passive port), each "active port: caught by the stimulus checker".
- `docs/compatibility.md`: router bench section — new numbers from Task 5 Step 3 (smoke total, flit_cg %), "trace gate identical to the pre-refactor bench", unit ladder 6/6, router ladder 7/7, N1–N4 caught. Verilator 5.052 only.

- [ ] **Step 4: Spec and SP2 placeholder sync**

- Spec Section 3: replace "port, src x/y, dst x/y" in the base-class line with "raw `src_id`/`dst_id` (`xy_id_t`), payload, `in_port`/`out_port`, timestamps, backpressure"; add a line under Section 6: "`compare()` across item classes always fails (UVM `check_type`) → identity is `same_flit()`". Add "SP1 deviations" pointing to this plan's "Deviations" section.
- SP2 placeholder table: add rows
  `| floonoc_mesh_flit_item fields src_router/dst_router + coords | subclass of floonoc_flit_item; wire fields are src_id/dst_id; router indices are functions of them |`,
  `| ready_ctrl hold/override inside the mesh driver | subclass floonoc_port_driver, override ready_now() |`,
  `| hdr_malformed on the base item | mesh-side out-of-mesh check (mesh monitor subclass or mesh scoreboard) |`,
  `| monitor src_id check by router index | config exp_src_id = router coordinates, port_id 0 |`.

- [ ] **Step 5: Commit**
```bash
git add docs
git commit -m "docs: router bench on the shared VIP; ladders; passive-port limits

Verification plan (N3/N4 paths, stimulus requirement, ladders), UVM
feature table, known issues (passive ports), compatibility numbers. Spec
and SP2 placeholder updated with the SP1 deviations."
```

- [ ] **Step 6: Local notes (not committed)**

Add a dated block at the top of `CLAUDE.md`: SP1 done on `refactor/mesh-endpoint-agents` (commit list), Verilator numbers, baselines in `logs/baseline/`, next = SP2 plan (replace the placeholder), then the separate xezim bug-hunt session per spec Section 4.

---

## Self-review (done while writing)

- **Spec coverage (SP1 items 1–6):** common package + XY model (T1), item family (T2 steps 7–11), VIP agent + stim checker (T2 steps 12–16), router env on 5 agents with serial stimulus + exact diff (T3), monitor-fed scoreboard with N4 via the stim checker incl. proof the scoreboard is blind (T3 step 13), concurrent phase with semantic gate + new baseline (T5), unit + router ladders (T2, T4). Mesh untouched (T0 step 7, T6 step 1). Docs + spec sync (T6).
- **Spec items deliberately not in SP1:** mesh subclass (SP2; unit rung 3 tests the router subclass instead), `my_x/my_y` (deviation 5), `hdr_malformed` (deviation 4).
- **Names used consistently:** `floonoc_flit_item` (`src_id`, `dst_id`, `payload`, `in_port`, `out_port`, `same_flit`, `as_flit`, `from_flit`), `floonoc_router_flit_item` (`src_port`, `dst_x`, `dst_y`, `fill_wire`), `floonoc_port_if`, `floonoc_port_driver` (`port_idx`, `ready_pct`, `corrupt_encode_idx`, `ready_now`, `sent_ap`), `floonoc_port_monitor` (`exp_src_id`, `check_src_id`), `floonoc_stim_checker` (`write_stim_exp`, `write_stim_obs`, `n_checked`, `n_bad`, `n_unmatched`), `floonoc_port_agent` (`sqr`, `drv`, `mon`, `stim_chk`), `floonoc_port_sequencer`, `floonoc_port_send_seq`, `floonoc_router_env` (`port[]`, `sb`, `cov`, `vsqr`, `cfg`), `floonoc_router_env_cfg` (`port_active[]`), `floonoc_router_vsequencer` (`sqr[]`, `vif`), config keys `port_vif`, `port_idx`, `is_active`, `exp_src_id`, `check_src_id`, `clk_vif`, `trace_en`, `ready_pct`, `corrupt_encode_idx`; agent names `port_north` … `port_eject` via `port_agent_name()`.
