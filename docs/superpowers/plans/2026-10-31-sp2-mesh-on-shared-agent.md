# SP2 — Mesh on the Shared Agent: PLACEHOLDER (NOT PLANNED, NOT IMPLEMENTED)

> **STOP. Do not execute this file.** Status 2026-10-31: SP2 is designed but has no valid implementation plan yet.
> It depends on SP1 (foundation + router bench migrated), which must be merged and green on Verilator first.
>
> - **Design (authoritative):** `docs/superpowers/specs/2026-10-31-shared-vip-design.md`, Sections 3, 4 (SP2), 5
>   (mesh ladder), 6 (pitfalls). Section 1 explains why the passive mode is kept (NI/AXI-level bench on the roadmap).
> - **What to do when SP1 is done:** run superpowers:writing-plans to REPLACE everything below this box with a real
>   SP2 plan, written against the code as SP1 left it.
>
> **The reference material below is OUT OF DATE.** It was written before the shared-VIP design and assumes a
> mesh-only package. Reuse its task order, gates, pitfalls and code ideas, but apply these changes:
>
> | Old (below) | SP2 must use |
> |---|---|
> | `floonoc_ep_if` | `floonoc_port_if` (from SP1) |
> | `floonoc_mesh_ep_agent`, `floonoc_mesh_driver`, `floonoc_mesh_monitor` | `floonoc_port_agent` and its driver/monitor from `floonoc_vip_pkg` (SP1) |
> | `floonoc_mesh_stim_checker` | `floonoc_stim_checker` (SP1) |
> | config_db key `vif` for the endpoint | `port_vif`, path `*.<agent>.*` |
> | `floonoc_mesh_flit_item` as a standalone class | subclass of `floonoc_flit_item`; router indices are functions of the coordinates |
> | `floo_tb_mesh_types_pkg` | `floo_tb_common_pkg` + `floo_tb_mesh_pkg` |
> | RM8 calls `exp_out_port_at` | RM8 calls `xy_out_port` from `floo_tb_common_pkg` |
> | Task 3 builds the stimulus checker | already exists after SP1; SP2 only wires it and adds NM6 |
> | Gates diff against a scratchpad baseline log | baselines live in `logs/baseline/` (scratchpad is wiped between sessions) |
> | `floonoc_mesh_flit_item` fields src_router/dst_router + coords | subclass of `floonoc_flit_item`; wire fields are `src_id`/`dst_id`; router indices are functions of them |
> | `ready_ctrl` hold/override inside the mesh driver | subclass `floonoc_port_driver`, override `ready_now()` |
> | `hdr_malformed` on the base item | mesh-side out-of-mesh check (mesh monitor subclass or mesh scoreboard) |
> | monitor `src_id` check by router index | config `exp_src_id` = router coordinates, `port_id` 0 |
> | monitor `MON_HDR` check (every observed flit equals what `as_flit()` drives) has no knob | add a `check_hdr` knob if a real NI endpoint drives header bits `as_flit()` does not |
> | No ladder | add the mesh ladder (spec Section 5) and its runner |
> | VIP messages name the port by direction: `dir_name(port_idx)` in `floonoc_port_monitor` and in `floonoc_flit_item::convert2string()` | in the mesh `port_idx` is a router index, so those messages would print North/East/...; make the port label overridable (or format by bench) before the mesh agents print |
> | `floonoc_port_driver::drive_flit` fatals unless `item.in_port == port_idx` | the mesh item's `prepare()` must set `in_port` to the value the mesh uses as `port_idx` |
> | Task 6 runs xezim and fixes the bench around xezim deltas | Verilator only. xezim is a separate bug-hunt session after SP1+SP2 (spec Section 4, xezim policy) |
>
> Still valid as written: monitor-fed mesh scoreboard, `accept_time` stamped by the monitor, NM6 written first and
> shown vacuous, `floonoc_mesh_env_cfg` (per-port active/passive, `check_src_id`, `has_link_mon`, `has_vsqr`),
> `check_hops` knob, passive smoke with the `+ep0_stub` injector, sequences that fatal on a passive port, the
> generate-initial config_db idiom, the `ep_<r>.*` glob rule, the 5x5/hotspot/xezim acceptance table.

---

# (Reference, out of date) Mesh Endpoint Agents Implementation Plan

**Goal:** Replace the single mesh agent (N sequencer/driver pairs + one all-router monitor) with one standard UVM agent per router Eject port, so every port can run passive and the mesh env can be reused under a system-level testbench.

**Architecture:** A per-port interface (`floonoc_ep_if`) and per-port agent (`floonoc_mesh_ep_agent`: sqr/drv/stim_chk only when `UVM_ACTIVE`, monitor always). The scoreboard takes its expected side from each agent's monitor `in_ap` (works passive); the A8 protection against a self-certifying driver encode bug moves into a per-agent stimulus checker that compares `drv.sent_ap` (intent) with `mon.in_ap` (wire). A `floonoc_mesh_env_cfg` object selects active/passive per port and turns the link-tap checks on or off.

**Tech Stack:** SystemVerilog, UVM 1800.2-2017-1.0, Verilator 5.052 (reference), xezim stock `e8266416` (second simulator), make + `scripts/run_verilator.sh`.

**Design doc:** superseded by `docs/superpowers/specs/2026-10-31-shared-vip-design.md` (the original endpoint-agent design was a private session page, not part of this repo).

**Branch:** `refactor/mesh-endpoint-agents` off `main` `95899b4`, in the main checkout (the bench needs gitignored `rtl_or_vendor/`, `build/`, `local-notes/`).

**Commit rule:** this repo is public. Commit messages carry NO `Claude-Session:` trailer and no claude.ai links (user memory rule, overrides the default attribution reminder).

**Always set before any make command:**
```bash
export UVM_HOME=/Users/chenbh/verification/uvm/1800.2-2017-1.0
```

---

## Baseline (recorded 2026-10-31, before any change)

Verilator 5.052, 2x2, `make sources && make build-mesh && make run-mesh && make run-negative-mesh`, exit 0:

- smoke: `[SB] accepted=30 delivered=30 matched=30 mismatched=0 pending=0`, `hops checked=40 (XY model predicts 40)`, `link_cg coverage = 100.0% (8 links)`, `TEST PASSED`.
- `[LAT]` lines saved in `$S/baseline_run_mesh_2x2.log` where
  `S=/private/tmp/claude-501/-Users-chenbh-verification-FlooNOC-verif/cad6aec1-992c-4a00-9e94-c3bb689c2586/scratchpad`.
- NM1–NM5 all caught.

xezim baseline (from 2026-10-31 CLAUDE.md, stock `e8266416`): 2x2 30/30 hops 41/41 link_cg 100%; 5x5 hotspot ring+fill 104/104, hops 208/208, `[LAT] max 115`.

---

## File structure

| File | Status | Responsibility |
|---|---|---|
| `tb/interfaces/floonoc_ep_if.sv` | create | One Eject port's pins, no router index |
| `tb/top/tb_top_mesh.sv` | modify | `ep_if[NumRouters]` wired to the DUT via net arrays; `rif` becomes a read-only tap; per-agent vif config_db |
| `tb/agents/floonoc_mesh_ep_agent.sv` | create | Per-port agent, `is_active` aware; owns the `floonoc_mesh_sequencer` typedef |
| `tb/agents/floonoc_mesh_agent.sv` | delete | Replaced by the above |
| `tb/agents/floonoc_mesh_driver.sv` | modify | Per-port vif; NM6 `corrupt_encode_idx` knob |
| `tb/agents/floonoc_mesh_monitor.sv` | modify | Per-port; stamps `accept_time`; `check_src_id` knob |
| `tb/agents/floonoc_mesh_stim_checker.sv` | create | Intent (`sent_ap`) vs wire (`in_ap`), in-order per port |
| `tb/agents/floonoc_mesh_hotspot_monitor.sv` | modify | config_db key `vif` → `mesh_vif` |
| `tb/env/floonoc_mesh_env_cfg.sv` | create | Per-port active/passive + check knobs |
| `tb/env/floonoc_mesh_env.sv` | modify | Builds `ep[r]` from cfg; scoreboard fed from monitors |
| `tb/env/floonoc_mesh_scoreboard.sv` | modify | `check_hops` knob; comments re-pointed from driver to monitor |
| `tb/sequences/floonoc_mesh_vsequencer.sv` | modify | Gets `mesh_vif` itself in build_phase |
| `tb/sequences/floonoc_mesh_smoke_seq.sv`, `floonoc_mesh_hotspot_seq.sv` | modify | Fatal on a passive (null) sequencer |
| `tb/sequences/floonoc_mesh_flit_item.sv` | modify | `accept_time` comment |
| `tb/tests/floonoc_mesh_negative_tests.sv` | modify | NM3 path; new NM6 |
| `tb/tests/floonoc_mesh_passive_test.sv` | create | ep_0 passive, fed by a wire-level stub in `tb_top_mesh` |
| `tb/pkg/floonoc_mesh_uvm_pkg.sv` | modify | Include list |
| `scripts/run_verilator.sh`, `Makefile`, `local-notes/run_xezim_mesh.sh` | modify | File lists, NM6 grep, passive run target |
| `docs/verification_plan.md`, `docs/uvm_coverage.md`, `docs/known_issues.md`, `docs/compatibility.md` | modify | Paths, new rows, known limits, numbers |

Task 1 is a behavior-preserving restructure (gate = identical numbers to baseline). Tasks 2–5 each change one behavior with its own gate. The bench is green after every commit.

---

### Task 1: Per-port interface, agent, driver, monitor (behavior-preserving)

Scoreboard stays fed from `drv.sent_ap` in this task, so every number must equal the baseline.

**Files:**
- Create: `tb/interfaces/floonoc_ep_if.sv`, `tb/agents/floonoc_mesh_ep_agent.sv`
- Delete: `tb/agents/floonoc_mesh_agent.sv`
- Modify: `tb/top/tb_top_mesh.sv:64-90,135-139`, `tb/agents/floonoc_mesh_driver.sv` (whole file), `tb/agents/floonoc_mesh_monitor.sv` (whole file), `tb/agents/floonoc_mesh_hotspot_monitor.sv:96`, `tb/sequences/floonoc_mesh_vsequencer.sv`, `tb/env/floonoc_mesh_env.sv:27-80`, `tb/tests/floonoc_mesh_negative_tests.sv:71`, `tb/pkg/floonoc_mesh_uvm_pkg.sv:32`, `scripts/run_verilator.sh:70,361`, `local-notes/run_xezim_mesh.sh:59`

- [ ] **Step 1: Create `tb/interfaces/floonoc_ep_if.sv`**

```systemverilog
// -----------------------------------------------------------------------------
// One router's EJECT port, seen from the endpoint (TB driver or a real NI).
// No router index: an agent bound to this interface does not know it sits in
// a mesh, which is what lets it be reused under a system-level testbench.
// tb_top_mesh instantiates one per router (ep_if[NumRouters]) and wires them
// to floonoc_mesh_dut through net arrays; floonoc_mesh_if survives only as a
// read-only, all-routers tap for the SVA and the hotspot monitor.
// -----------------------------------------------------------------------------
interface floonoc_ep_if
  import floo_tb_mesh_types_pkg::*;
(
  input logic clk,
  input logic rst_n
);

  // Input side: endpoint drives, router accepts.
  logic  valid_in;
  logic  ready_in;    // driven by the DUT
  flit_t data_in;

  // Output side: router drives, endpoint accepts.
  logic  valid_out;
  logic  ready_out;   // driven by the endpoint
  flit_t data_out;

endinterface : floonoc_ep_if
```

- [ ] **Step 2: Rewire `tb/top/tb_top_mesh.sv`**

Replace the block from `floonoc_mesh_if rif (...)` through `assign rif.data_out  = mesh_data_out;` (lines 71-90) with:

```systemverilog
  // Read-only tap over all routers (SVA, hotspot monitor, virtual sequencer
  // clock waits). Nothing writes it procedurally any more: every field is a
  // continuous assign from the mesh nets below.
  floonoc_mesh_if rif (.clk(clk), .rst_n(rst_n));

  // One endpoint interface per router Eject port; each endpoint agent
  // (env.ep_<r>) drives or observes exactly one of these.
  floonoc_ep_if ep_if [NumRouters] (.clk(clk), .rst_n(rst_n));

  logic  [NumRouters-1:0] mesh_valid_in;
  logic  [NumRouters-1:0] mesh_ready_in;
  flit_t [NumRouters-1:0] mesh_data_in;
  logic  [NumRouters-1:0] mesh_valid_out;
  logic  [NumRouters-1:0] mesh_ready_out;
  flit_t [NumRouters-1:0] mesh_data_out;

  for (genvar r = 0; r < NumRouters; r++) begin : gen_ep
    assign mesh_valid_in[r]   = ep_if[r].valid_in;
    assign mesh_data_in[r]    = ep_if[r].data_in;
    assign mesh_ready_out[r]  = ep_if[r].ready_out;
    assign ep_if[r].ready_in  = mesh_ready_in[r];
    assign ep_if[r].valid_out = mesh_valid_out[r];
    assign ep_if[r].data_out  = mesh_data_out[r];
    // Standard idiom: time-0 initial, no delay before the set, so it runs
    // before UVM's build phase (which starts only after run_test's #0).
    // Exact "ep_<r>.*" path, not "ep_<r>*": at 5x5 "ep_1*" would also
    // match ep_10..ep_19.
    initial uvm_config_db#(virtual floonoc_ep_if)::set(
        null, $sformatf("uvm_test_top.env.ep_%0d.*", r), "vif", ep_if[r]);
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

In the UVM entry `initial` (line ~136), replace

```systemverilog
    uvm_config_db#(virtual floonoc_mesh_if)::set(null, "*", "vif", rif);
```
with
```systemverilog
    uvm_config_db#(virtual floonoc_mesh_if)::set(null, "*", "mesh_vif", rif);
```

Update the file header comment's "purpose-built interface" sentence to: "per-router endpoint interfaces (floonoc_ep_if) plus a read-only all-routers tap (floonoc_mesh_if)".

- [ ] **Step 3: Rewrite `tb/agents/floonoc_mesh_driver.sv`**

Changes against the current file (keep every other line and comment, incl. the `sent_ap` comment and `drive_flit`'s publish comment):

```systemverilog
// header: replace "Driver r owns ONLY valid_in[r], data_in[r] and ready_out[r]
// ... set by floonoc_mesh_agent." with:
// It drives exactly one floonoc_ep_if (its own router's Eject port), so it
// has no per-router indexing. router_idx (config_db, set by
// floonoc_mesh_env through floonoc_mesh_ep_agent) is used only for the
// wrong-sequencer sanity check and the shared floonoc_mesh_ready_ctrl lookup.

  virtual floonoc_ep_if   vif;          // was: virtual floonoc_mesh_if vif;

  // NM6 only: drive this driver's Nth flit with dst x/y swapped on the wire
  // while sent_ap still publishes the true intent. Default -1: off.
  int corrupt_encode_idx = -1;
  protected int unsigned n_driven;

  // build_phase:
    if (!uvm_config_db#(virtual floonoc_ep_if)::get(this, "", "vif", vif)) begin
      `uvm_fatal("DRV", "virtual interface (floonoc_ep_if) not found in config_db")
    end
    // ... router_idx / ready_ctrl / ready_pct gets unchanged ...
    void'(uvm_config_db#(int)::get(this, "", "corrupt_encode_idx", corrupt_encode_idx));

  // run_phase reset values:
    vif.valid_in  <= 1'b0;
    vif.data_in   <= '0;
    vif.ready_out <= 1'b1;

  task drive_flit(floonoc_mesh_flit_item item);
    floonoc_mesh_flit_item sent_item;
    flit_t f;
    if (item.src_router != router_idx) begin
      `uvm_fatal("DRV", $sformatf(
        "driver for router %0d was handed an item for source router %0d (sequence started on the wrong sequencer): %s",
        router_idx, item.src_router, item.convert2string()))
    end
    f = item.as_flit();
    if (int'(n_driven) == corrupt_encode_idx) begin
      f.hdr.dst_id.x = x_bits_t'(item.dst_y());
      f.hdr.dst_id.y = y_bits_t'(item.dst_x());
      `uvm_info("DRV_NEG", $sformatf(
        "injected x/y-swapped encode on driven flit #%0d (intent %s)",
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
    // ... uvm_info, clone, sent_ap.write unchanged ...
  endtask

  // drive_output_ready: every `vif.ready_out[router_idx]` becomes `vif.ready_out`
  // (ready_ctrl.hold[router_idx] / pct_override[router_idx] stay indexed).
```

- [ ] **Step 4: Rewrite `tb/agents/floonoc_mesh_monitor.sv` for one port**

The member must NOT be called `router_idx`: it would shadow the package function `router_idx(x, y)` that the src_id check calls. Use `ep_router`.

```systemverilog
// -----------------------------------------------------------------------------
// Monitor for ONE router's Eject port: observes the input and output
// handshakes on its floonoc_ep_if and publishes them through two analysis
// ports. Backpressure (valid && !ready) seen while a flit waits is recorded on
// the transaction for coverage.
//
// It is the only component an endpoint agent builds when passive, so
// everything mesh-level (scoreboard, coverage, hotspot monitor) must be fed
// from here, never from the driver.
//
// On the input side the source router is the physical port (ep_router). On
// the output side it is decoded from hdr.src_id, which the DUT carries through
// every hop untouched under XYRouting.
// -----------------------------------------------------------------------------
class floonoc_mesh_monitor extends uvm_monitor;

  `uvm_component_utils(floonoc_mesh_monitor)

  virtual floonoc_ep_if vif;
  int unsigned          ep_router;   // config_db "router_idx"; NOT named router_idx (shadows the pkg function)

  uvm_analysis_port #(floonoc_mesh_flit_item) in_ap;   // accepted input flits
  uvm_analysis_port #(floonoc_mesh_flit_item) out_ap;  // delivered output flits

  // Sticky backpressure trackers (cleared on handshake)
  protected bit in_bp;
  protected bit out_bp;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    in_ap  = new("in_ap", this);
    out_ap = new("out_ap", this);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(virtual floonoc_ep_if)::get(this, "", "vif", vif)) begin
      `uvm_fatal("MON", "virtual interface (floonoc_ep_if) not found in config_db")
    end
    if (!uvm_config_db#(int unsigned)::get(this, "", "router_idx", ep_router)) begin
      `uvm_fatal("MON", "router_idx not found in config_db")
    end
    if (ep_router >= NumRouters) begin
      `uvm_fatal("MON", $sformatf("router_idx %0d outside a %0d-router mesh", ep_router, NumRouters))
    end
  endfunction

  virtual task run_phase(uvm_phase phase);
    floonoc_mesh_flit_item item;
    wait (vif.rst_n === 1'b1);
    forever begin
      @(posedge vif.clk);
      // Input side (endpoint -> router's Eject input)
      if (vif.valid_in === 1'b1 && vif.ready_in !== 1'b1) begin
        in_bp = 1'b1;
      end
      if (vif.valid_in === 1'b1 && vif.ready_in === 1'b1) begin
        // (keep the existing "Free cross-check on the encoder" comment here)
        automatic int unsigned encoded_src =
            router_idx(32'(vif.data_in.hdr.src_id.x), 32'(vif.data_in.hdr.src_id.y));
        if (encoded_src != ep_router) begin
          `uvm_error("MON", $sformatf(
              "input flit at router %0d carries hdr.src_id decoding to router %0d (x=%0d,y=%0d) — floonoc_mesh_flit_item::src_id() encoded the wrong router for the port it was driven on",
              ep_router, encoded_src, 32'(vif.data_in.hdr.src_id.x), 32'(vif.data_in.hdr.src_id.y)))
        end
        item = floonoc_mesh_flit_item::type_id::create($sformatf("mon_in_r%0d", ep_router));
        item.from_flit(vif.data_in, ep_router, /*is_output*/ 1'b0, in_bp);
        if (item.hdr_malformed) begin
          `uvm_error("MON", $sformatf("malformed input flit at router %0d: %s: %s",
                                      ep_router, item.hdr_malformed_why, item.convert2string()))
        end
        in_bp = 1'b0;
        `uvm_info("MON", {"in : ", item.convert2string()}, UVM_HIGH)
        in_ap.write(item);
      end
      // Output side (router's Eject output -> endpoint)
      if (vif.valid_out === 1'b1 && vif.ready_out !== 1'b1) begin
        out_bp = 1'b1;
      end
      if (vif.valid_out === 1'b1 && vif.ready_out === 1'b1) begin
        item = floonoc_mesh_flit_item::type_id::create($sformatf("mon_out_r%0d", ep_router));
        item.from_flit(vif.data_out, ep_router, /*is_output*/ 1'b1, out_bp);
        item.obs_time = $realtime;  // output handshake edge, for latency
        out_bp = 1'b0;
        `uvm_info("MON", {"out: ", item.convert2string()}, UVM_HIGH)
        out_ap.write(item);
      end
    end
  endtask

endclass : floonoc_mesh_monitor
```

- [ ] **Step 5: Create `tb/agents/floonoc_mesh_ep_agent.sv`, delete the old agent**

```systemverilog
// -----------------------------------------------------------------------------
// Endpoint agent for ONE router's Eject port. Standard UVM shape:
//   monitor             always
//   sequencer + driver  only when is_active == UVM_ACTIVE
// The env sets "router_idx" and "is_active" on this agent; the agent passes
// router_idx down to its children. Knobs aimed at "the driver" use
// env.ep_*.drv (all ports) or env.ep_<r>.drv (one port).
// -----------------------------------------------------------------------------
typedef uvm_sequencer #(floonoc_mesh_flit_item) floonoc_mesh_sequencer;

class floonoc_mesh_ep_agent extends uvm_agent;

  `uvm_component_utils(floonoc_mesh_ep_agent)

  floonoc_mesh_sequencer sqr;   // null when passive
  floonoc_mesh_driver    drv;   // null when passive
  floonoc_mesh_monitor   mon;
  int unsigned           router_idx;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);   // reads "is_active" (enum or int) from config_db
    if (!uvm_config_db#(int unsigned)::get(this, "", "router_idx", router_idx)) begin
      `uvm_fatal("AGT", "router_idx not found in config_db")
    end
    uvm_config_db#(int unsigned)::set(this, "*", "router_idx", router_idx);
    mon = floonoc_mesh_monitor::type_id::create("mon", this);
    if (get_is_active() == UVM_ACTIVE) begin
      sqr = floonoc_mesh_sequencer::type_id::create("sqr", this);
      drv = floonoc_mesh_driver::type_id::create("drv", this);
    end
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    if (get_is_active() == UVM_ACTIVE) begin
      drv.seq_item_port.connect(sqr.seq_item_export);
    end
  endfunction

endclass : floonoc_mesh_ep_agent
```

Run: `git rm tb/agents/floonoc_mesh_agent.sv`

- [ ] **Step 6: Virtual sequencer gets the tap itself** (`tb/sequences/floonoc_mesh_vsequencer.sv`)

Add after `new`:

```systemverilog
  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(virtual floonoc_mesh_if)::get(this, "", "mesh_vif", vif)) begin
      `uvm_fatal("VSQR", "mesh_vif (read-only floonoc_mesh_if tap) not found in config_db")
    end
  endfunction
```
Header comment: "the interface" → "the read-only floonoc_mesh_if tap (clock/reset for clock-aligned waits)". `sqr[r]` comment: "null for a passive port".

- [ ] **Step 7: Hotspot monitor key** (`tb/agents/floonoc_mesh_hotspot_monitor.sv:96`)

```systemverilog
    if (!uvm_config_db#(virtual floonoc_mesh_if)::get(this, "", "mesh_vif", vif))
      `uvm_fatal("HSMON", "mesh_vif not found in config_db")
```

- [ ] **Step 8: Env builds `ep[r]`** (`tb/env/floonoc_mesh_env.sv`)

```systemverilog
  floonoc_mesh_ep_agent   ep [NumRouters];      // was: floonoc_mesh_agent agent;

  // build_phase: replace the ready_ctrl set + agent create with
    uvm_config_db#(floonoc_mesh_ready_ctrl)::set(this, "ep_*.drv", "ready_ctrl", ready_ctrl);
    for (int unsigned r = 0; r < NumRouters; r++) begin
      string n = $sformatf("ep_%0d", r);
      uvm_config_db#(int unsigned)::set(this, n, "router_idx", r);
      ep[r] = floonoc_mesh_ep_agent::type_id::create(n, this);
    end

  // connect_phase: whole body becomes
    super.connect_phase(phase);
    for (int unsigned r = 0; r < NumRouters; r++) begin
      ep[r].drv.sent_ap.connect(sb.in_imp);            // Task 2 moves this to ep[r].mon.in_ap
      ep[r].mon.out_ap.connect(sb.out_imp);
      ep[r].mon.out_ap.connect(cov.analysis_export);
      if (hs_mon != null) ep[r].mon.in_ap.connect(hs_mon.in_imp);
      vsqr.sqr[r] = ep[r].sqr;
    end
    vsqr.ready_ctrl = ready_ctrl;
    link_mon.hop_ap.connect(sb.hop_imp);
    link_mon.hop_ap.connect(link_cov.analysis_export);
```
(`vsqr.vif = agent.mon.vif;` is deleted: Step 6 covers it.) Header: "one active agent" → "one endpoint agent per router (ep_<r>)"; "EVERY driver's sent_ap feeds sb.in_imp" stays true until Task 2.

- [ ] **Step 9: NM3 path** (`tb/tests/floonoc_mesh_negative_tests.sv:71`)

```systemverilog
    uvm_config_db#(int)::set(this, "env.ep_*.drv", "ready_pct", 0);
```

- [ ] **Step 10: Include and file lists**

`tb/pkg/floonoc_mesh_uvm_pkg.sv`: replace `` `include "floonoc_mesh_agent.sv" `` with `` `include "floonoc_mesh_ep_agent.sv" ``.

`scripts/run_verilator.sh`: in `TB_MESH_SOURCES` (line ~70) and in the `lint-mesh-uvm` command (line ~361), insert `tb/interfaces/floonoc_ep_if.sv` right after `tb/interfaces/floonoc_mesh_if.sv` (with the trailing ` \` in the lint command).

`local-notes/run_xezim_mesh.sh` `MESH_SOURCES` (line ~59): same insertion.

`tb/top/lint_wrapper_mesh.sv` does not reference the interfaces — no change (confirm with `grep -n floonoc_mesh_if tb/top/lint_wrapper_mesh.sv`; expected: no output).

- [ ] **Step 11: Lint + compile**

Run: `make lint-mesh-uvm && make build-mesh`
Expected: `mesh UVM lint PASS`, build completes, and `grep -c '%Warning' logs/build_mesh.log` prints `0` (baseline on main is 0).

- [ ] **Step 12: Smoke equals baseline**

Run: `make run-mesh && diff <(grep -E '^\S+ .*\[(SB|LAT|COV)\]' $S/baseline_run_mesh_2x2.log | sed 's/.*\[/[/') <(grep -E '^\S+ .*\[(SB|LAT|COV)\]' logs/run_mesh.log | sed 's/.*\[/[/')`
Expected: `mesh run PASS`, diff prints nothing.

If the driver/monitor fatals with "floonoc_ep_if not found", the generate-initial config_db race happened (not expected on Verilator): stop and report; do not work around it silently.

- [ ] **Step 13: Negatives**

Run: `make run-negative-mesh`
Expected: `all 5 fault injections were caught`.

- [ ] **Step 14: Topology sanity**

Run: `grep -E "uvm_test_top\.env\.ep_[0-9]+\.(drv|sqr|mon)" logs/run_mesh.log | head -3` — the components appear in UVM messages under the new paths (if nothing prints, run once with `PLUSARGS=+UVM_VERBOSITY=UVM_HIGH` and grep `MON` lines).

- [ ] **Step 15: Commit**

```bash
git add tb/interfaces/floonoc_ep_if.sv tb/agents/floonoc_mesh_ep_agent.sv tb/top/tb_top_mesh.sv \
  tb/agents/floonoc_mesh_driver.sv tb/agents/floonoc_mesh_monitor.sv tb/agents/floonoc_mesh_hotspot_monitor.sv \
  tb/sequences/floonoc_mesh_vsequencer.sv tb/env/floonoc_mesh_env.sv tb/tests/floonoc_mesh_negative_tests.sv \
  tb/pkg/floonoc_mesh_uvm_pkg.sv scripts/run_verilator.sh
git commit -m "refactor(mesh): one endpoint agent per router Eject port

Per-port floonoc_ep_if and floonoc_mesh_ep_agent replace the single agent
with N drivers and an all-router monitor. floonoc_mesh_if stays as a
read-only tap for the SVA, the hotspot monitor and the virtual sequencer.
The scoreboard is still fed from the drivers; numbers equal the baseline."
```
(`local-notes/` is gitignored; its edit is local only.)

---

### Task 2: Feed the scoreboard from the monitors

**Files:**
- Modify: `tb/env/floonoc_mesh_env.sv` (connect loop + header), `tb/agents/floonoc_mesh_monitor.sv` (input side), `tb/env/floonoc_mesh_scoreboard.sv:39-44,95-96`, `tb/sequences/floonoc_mesh_flit_item.sv:53-56`, `tb/agents/floonoc_mesh_driver.sv` (`sent_ap` comment)

- [ ] **Step 1: Monitor stamps accept_time**

In the input handshake branch, right after `item.from_flit(vif.data_in, ep_router, 1'b0, in_bp);`:

```systemverilog
        item.accept_time = $realtime;  // input handshake edge; same edge the driver stamps
```

- [ ] **Step 2: Switch the connection** (`floonoc_mesh_env.sv` connect loop)

```systemverilog
      ep[r].mon.in_ap.connect(sb.in_imp);   // was: ep[r].drv.sent_ap.connect(sb.in_imp);
```

- [ ] **Step 3: Run smoke, compare to baseline**

Run: same command as Task 1 Step 12.
Expected: `mesh run PASS`, empty diff — in particular every `[LAT]` line identical (proves the monitor stamp equals the driver stamp).

- [ ] **Step 4: Negatives**

Run: `make run-negative-mesh`
Expected: all 5 caught. (NM1/NM2 indices count accepted flits; the smoke sequence sends one at a time, so the order is unchanged.)

- [ ] **Step 5: Re-point the comments**

- `floonoc_mesh_env.sv` header, paragraph "Note which port feeds the scoreboard's expectation side": replace with
  ```
  // The scoreboard's expectation side is fed by every endpoint MONITOR's
  // in_ap: what the DUT actually received. That is the only feed that also
  // works when an endpoint agent is passive (a real NI drives the port).
  // The A8 protection against a self-certifying driver encode bug lives in
  // each ACTIVE agent's floonoc_mesh_stim_checker (intent vs wire).
  ```
  and delete the "mon.in_ap is deliberately left unsubscribed" paragraph.
- `floonoc_mesh_scoreboard.sv:39-44`: same replacement text. Lines 95-96: "from the driver's accept_time" → "from the input monitor's accept_time".
- `floonoc_mesh_flit_item.sv:53-56` `accept_time` comment:
  ```
  //  accept_time: input handshake edge. Stamped by the input MONITOR on the
  //               item the scoreboard receives, and by the DRIVER on the
  //               sequence's own item (the hotspot sequence reads it after
  //               finish_item). Same edge, same value.
  ```
- `floonoc_mesh_driver.sv` `sent_ap` comment: replace the block with
  ```
  // Publishes a clone of the ORIGINAL sequence item once the DUT accepted it
  // (see drive_flit). Consumer: this agent's floonoc_mesh_stim_checker, which
  // compares it with what the monitor decoded off the wire. That comparison
  // is what keeps a driver-side encode bug (x/y transposed, say) from being
  // self-certifying now that the scoreboard keys on the wire (A8).
  ```
  (Task 3 adds the checker; until then nothing subscribes to sent_ap, which is the hole NM6 demonstrates.)
- `floonoc_mesh_monitor.sv`: delete the comment "The scoreboard only ever sees the flag on OUTPUT-side items ... unless it is reported here." and keep the `hdr_malformed` error (it now also protects the scoreboard index on passive ports).

- [ ] **Step 6: Build + smoke again (comments only, sanity)**

Run: `make build-mesh && make run-mesh`
Expected: `mesh run PASS`.

- [ ] **Step 7: Commit**

```bash
git add tb/env/floonoc_mesh_env.sv tb/agents/floonoc_mesh_monitor.sv tb/env/floonoc_mesh_scoreboard.sv \
  tb/sequences/floonoc_mesh_flit_item.sv tb/agents/floonoc_mesh_driver.sv
git commit -m "feat(mesh): scoreboard expectations from the endpoint monitors

The input monitor stamps accept_time and feeds sb.in_imp, so the mesh
scoreboard works without a driver on the port. Latency numbers unchanged.
The driver's sent_ap is now unsubscribed; the next commit adds the
per-agent stimulus checker that restores the A8 protection."
```

---

### Task 3: Stimulus checker + NM6 (test first)

**Files:**
- Create: `tb/agents/floonoc_mesh_stim_checker.sv`
- Modify: `tb/tests/floonoc_mesh_negative_tests.sv` (append NM6, header), `tb/agents/floonoc_mesh_ep_agent.sv`, `tb/pkg/floonoc_mesh_uvm_pkg.sv`, `Makefile:116-122`

- [ ] **Step 1: Write NM6** (append to `tb/tests/floonoc_mesh_negative_tests.sv`)

```systemverilog
// NM6: drive router 0's first flit with dst x/y swapped on the wire while the
// driver's sent_ap publishes the true intent -> the endpoint agent's
// stimulus checker must report the mismatch. The scoreboard alone CANNOT
// catch this (it keys on the wire, and the DUT routes the swapped header
// faithfully); that is exactly the A8 hole this test keeps closed.
// Router 0's first flit is phase A's first directed link at every mesh size,
// and that link's destination never has x == y, so the swap always changes it.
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
Header comment of the file: "rows NM1-NM5" → "rows NM1-NM6".

Before relying on the "x != y" claim, verify it: `grep -n "DRV_NEG" logs/run_floonoc_mesh_neg_encode_test.log` after Step 3 must show an intent whose `dst=R<n>(x,y)` has x != y.

- [ ] **Step 2: Add the Makefile line** (after the NM5 line in `run-negative-mesh`)

```make
	./scripts/run_verilator.sh run-neg-mesh floonoc_mesh_neg_encode_test  'stimulus mismatch at router 0'
	@echo "[run-negative-mesh] all 6 fault injections were caught — mesh checkers are effective"
```
(and delete the old "all 5" echo line).

- [ ] **Step 3: Run NM6 — it must FAIL as vacuous**

Run: `make build-mesh && ./scripts/run_verilator.sh run-neg-mesh floonoc_mesh_neg_encode_test 'stimulus mismatch at router 0'`
Expected: `run-neg-mesh FAILED: floonoc_mesh_neg_encode_test reported no UVM_ERROR — checker is vacuous!` and the log shows `TEST PASSED` with a `DRV_NEG` line. This is the A8 hole, demonstrated.

- [ ] **Step 4: Create `tb/agents/floonoc_mesh_stim_checker.sv`**

```systemverilog
// -----------------------------------------------------------------------------
// Stimulus checker for ONE active endpoint agent: did the driver put on the
// wire what the sequence asked for?
//
//   exp_imp <- drv.sent_ap  (clone of the sequence item, after the handshake)
//   obs_imp <- mon.in_ap    (decoded from the wire at the handshake edge)
//
// Both describe the same accepted flits in the same order (one outstanding
// flit per port), so an in-order compare is exact. Which of the two writes
// arrives first for a given flit is not fixed (both happen on the same
// edge, in different processes), so both sides queue and matching happens
// whenever both heads exist. Compares identity only (src, dst, payload) via
// floonoc_mesh_flit_item::do_compare.
//
// Built only when the agent is UVM_ACTIVE: a passive port has no intent to
// compare against (see the design doc's trade-offs, items 1-3).
// -----------------------------------------------------------------------------
`uvm_analysis_imp_decl(_stim_exp)
`uvm_analysis_imp_decl(_stim_obs)

class floonoc_mesh_stim_checker extends uvm_component;

  `uvm_component_utils(floonoc_mesh_stim_checker)

  uvm_analysis_imp_stim_exp #(floonoc_mesh_flit_item, floonoc_mesh_stim_checker) exp_imp;
  uvm_analysis_imp_stim_obs #(floonoc_mesh_flit_item, floonoc_mesh_stim_checker) obs_imp;

  protected floonoc_mesh_flit_item exp_q[$];
  protected floonoc_mesh_flit_item obs_q[$];

  int unsigned n_checked;
  int unsigned n_bad;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    exp_imp = new("exp_imp", this);
    obs_imp = new("obs_imp", this);
  endfunction

  // Neither side is mutated here, so the shared handles are stored as-is.
  virtual function void write_stim_exp(floonoc_mesh_flit_item t);
    exp_q.push_back(t);
    try_match();
  endfunction

  virtual function void write_stim_obs(floonoc_mesh_flit_item t);
    obs_q.push_back(t);
    try_match();
  endfunction

  protected function void try_match();
    floonoc_mesh_flit_item e;
    floonoc_mesh_flit_item o;
    while (exp_q.size() > 0 && obs_q.size() > 0) begin
      e = exp_q.pop_front();
      o = obs_q.pop_front();
      n_checked++;
      if (!e.compare(o)) begin
        n_bad++;
        `uvm_error("STIM", $sformatf(
          "stimulus mismatch at router %0d: sequence intended %s, wire carried %s",
          e.src_router, e.convert2string(), o.convert2string()))
      end
    end
  endfunction

  virtual function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    if (exp_q.size() != 0 || obs_q.size() != 0) begin
      `uvm_error("STIM", $sformatf(
        "stimulus left unmatched: %0d intended flit(s) never seen on the wire, %0d wire flit(s) never sent by the driver",
        exp_q.size(), obs_q.size()))
    end
  endfunction

  virtual function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    `uvm_info("STIM", $sformatf("checked=%0d mismatched=%0d", n_checked, n_bad), UVM_MEDIUM)
  endfunction

endclass : floonoc_mesh_stim_checker
```

- [ ] **Step 5: Build it into the agent** (`tb/agents/floonoc_mesh_ep_agent.sv`)

```systemverilog
  floonoc_mesh_stim_checker stim_chk;   // null when passive

  // build_phase, inside the UVM_ACTIVE branch:
      stim_chk = floonoc_mesh_stim_checker::type_id::create("stim_chk", this);

  // connect_phase, inside the UVM_ACTIVE branch:
      drv.sent_ap.connect(stim_chk.exp_imp);
      mon.in_ap.connect(stim_chk.obs_imp);
```
Header: add "stimulus checker (drv.sent_ap vs mon.in_ap)" to the active-only line.

`tb/pkg/floonoc_mesh_uvm_pkg.sv`: add `` `include "floonoc_mesh_stim_checker.sv" `` right before `` `include "floonoc_mesh_ep_agent.sv" ``.

- [ ] **Step 6: NM6 now caught**

Run: `make build-mesh && ./scripts/run_verilator.sh run-neg-mesh floonoc_mesh_neg_encode_test 'stimulus mismatch at router 0'`
Expected: `run-neg-mesh PASS: floonoc_mesh_neg_encode_test failed as intended`. `grep -c '\[STIM\] stimulus mismatch' logs/run_floonoc_mesh_neg_encode_test.log` = 1. `grep '\[SB\] accepted' logs/run_floonoc_mesh_neg_encode_test.log` shows `mismatched=0` (the scoreboard did not see it, as designed).

- [ ] **Step 7: Positive + all negatives**

Run: `make run-mesh && make run-negative-mesh`
Expected: `mesh run PASS`; `all 6 fault injections were caught`. Then `make run-mesh PLUSARGS=+UVM_VERBOSITY=UVM_MEDIUM && grep 'STIM.*checked=' logs/run_mesh.log`: 4 lines (one per router), `checked=` values summing to 30, all `mismatched=0`.

- [ ] **Step 8: Commit**

```bash
git add tb/agents/floonoc_mesh_stim_checker.sv tb/agents/floonoc_mesh_ep_agent.sv tb/pkg/floonoc_mesh_uvm_pkg.sv \
  tb/tests/floonoc_mesh_negative_tests.sv Makefile
git commit -m "feat(mesh): per-agent stimulus checker; NM6 encode negative

Each active endpoint agent compares the driver's intent (sent_ap) with the
monitor's decode (in_ap), in order. NM6 swaps dst x/y on router 0's first
flit: it passed vacuously after the scoreboard moved to the wire, and is
caught by the checker now."
```

---

### Task 4: Env config, passive-safe env, knobs

**Files:**
- Create: `tb/env/floonoc_mesh_env_cfg.sv`
- Modify: `tb/env/floonoc_mesh_env.sv`, `tb/agents/floonoc_mesh_monitor.sv`, `tb/env/floonoc_mesh_scoreboard.sv`, `tb/sequences/floonoc_mesh_smoke_seq.sv:46-50`, `tb/sequences/floonoc_mesh_hotspot_seq.sv:119-121`, `tb/pkg/floonoc_mesh_uvm_pkg.sv`

- [ ] **Step 1: Create `tb/env/floonoc_mesh_env_cfg.sv`**

```systemverilog
// -----------------------------------------------------------------------------
// Configuration of floonoc_mesh_env. Defaults reproduce the standalone bench
// (every port active, every check on). A system-level testbench sets this
// under "cfg" at the env's path before the env is built, e.g. to make every
// Eject port passive because real NIs drive them.
// -----------------------------------------------------------------------------
class floonoc_mesh_env_cfg extends uvm_object;

  `uvm_object_utils(floonoc_mesh_env_cfg)

  uvm_active_passive_enum ep_active    [NumRouters];  // per Eject port
  bit                     check_src_id [NumRouters];  // monitor's hdr.src_id == port check
  // Link tap (RM8 per-hop path check, link coverage). Needs floonoc_mesh_link_if,
  // which reads our own floonoc_mesh_dut's internals by hierarchical reference.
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
Include it in `floonoc_mesh_uvm_pkg.sv` right before `` `include "floonoc_mesh_scoreboard.sv" ``.

- [ ] **Step 2: Monitor `check_src_id` knob** (`floonoc_mesh_monitor.sv`)

```systemverilog
  bit check_src_id = 1'b1;   // off when a real NI owns the id encoding

  // build_phase:
    void'(uvm_config_db#(bit)::get(this, "", "check_src_id", check_src_id));

  // input branch:
        if (check_src_id && encoded_src != ep_router) begin
```

- [ ] **Step 3: Scoreboard `check_hops` knob** (`floonoc_mesh_scoreboard.sv`)

```systemverilog
  // RM8 completeness needs the link monitor; off when the env has none.
  bit check_hops = 1'b1;

  // build_phase:
    void'(uvm_config_db#(bit)::get(this, "", "check_hops", check_hops));

  // check_phase:
    if (check_hops && pending_count() == 0 && n_delivered == n_accepted) begin
```

- [ ] **Step 4: Env reads cfg** (`floonoc_mesh_env.sv`)

```systemverilog
  floonoc_mesh_env_cfg    cfg;

  // build_phase, first lines after super.build_phase:
    if (!uvm_config_db#(floonoc_mesh_env_cfg)::get(this, "", "cfg", cfg)) begin
      cfg = floonoc_mesh_env_cfg::type_id::create("cfg");
    end

  // the ep loop:
    for (int unsigned r = 0; r < NumRouters; r++) begin
      string n = $sformatf("ep_%0d", r);
      uvm_config_db#(int unsigned)::set(this, n, "router_idx", r);
      uvm_config_db#(uvm_active_passive_enum)::set(this, n, "is_active", cfg.ep_active[r]);
      uvm_config_db#(bit)::set(this, {n, ".mon"}, "check_src_id", cfg.check_src_id[r]);
      ep[r] = floonoc_mesh_ep_agent::type_id::create(n, this);
    end
    if (cfg.has_vsqr) vsqr = floonoc_mesh_vsequencer::type_id::create("vsqr", this);
    uvm_config_db#(bit)::set(this, "sb", "check_hops", cfg.has_link_mon);
    sb  = floonoc_mesh_scoreboard::type_id::create("sb", this);
    cov = floonoc_mesh_cov::type_id::create("cov", this);
    if (cfg.has_link_mon) begin
      link_mon = floonoc_mesh_link_monitor::type_id::create("link_mon", this);
      link_cov = floonoc_mesh_link_cov::type_id::create("link_cov", this);
    end
  // (the existing unconditional vsqr/link_mon/link_cov creates are removed;
  //  hs_mon creation is unchanged — it needs link_vif, so a hotspot test
  //  requires has_link_mon=1, which is the default)

  // connect_phase:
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
Header: add a paragraph "Configuration: floonoc_mesh_env_cfg under "cfg" (defaults = standalone bench). See the design doc's System TB usage section."

- [ ] **Step 5: Sequences refuse a passive port**

`floonoc_mesh_smoke_seq.sv` `send_item`, before `s.start(...)`:
```systemverilog
    if (p_sequencer.sqr[item.src_router] == null) begin
      `uvm_fatal("SEQ", $sformatf("router %0d is passive in this env; it cannot inject", item.src_router))
    end
```
`floonoc_mesh_hotspot_seq.sv`, first statement inside `foreach (sources[i]) begin` (the loop that builds `s[i]`, line ~119):
```systemverilog
      if (p_sequencer.sqr[sources[i]] == null) begin
        `uvm_fatal("HOTSPOT", $sformatf("source router %0d is passive in this env; it cannot inject", sources[i]))
      end
```

- [ ] **Step 6: Defaults unchanged**

Run: `make build-mesh && make run-mesh && make run-negative-mesh`
Expected: `mesh run PASS` with an empty diff against the baseline (Task 1 Step 12 command); `all 6 fault injections were caught`.

- [ ] **Step 7: Commit**

```bash
git add tb/env/floonoc_mesh_env_cfg.sv tb/env/floonoc_mesh_env.sv tb/agents/floonoc_mesh_monitor.sv \
  tb/env/floonoc_mesh_scoreboard.sv tb/sequences/floonoc_mesh_smoke_seq.sv tb/sequences/floonoc_mesh_hotspot_seq.sv \
  tb/pkg/floonoc_mesh_uvm_pkg.sv
git commit -m "feat(mesh): floonoc_mesh_env_cfg for passive ports and optional link tap

Per-port is_active and src_id check, optional link monitor (RM8 hop-count
completeness follows it) and optional virtual sequencer. Sequences fatal
cleanly when asked to inject on a passive port. Defaults unchanged."
```

---

### Task 5: Passive smoke (ep_0 driven by a wire-level stub)

**Files:**
- Create: `tb/tests/floonoc_mesh_passive_test.sv`
- Modify: `tb/top/tb_top_mesh.sv` (stub block), `tb/pkg/floonoc_mesh_uvm_pkg.sv`, `Makefile`

- [ ] **Step 1: Write the test** (`tb/tests/floonoc_mesh_passive_test.sv`)

```systemverilog
// -----------------------------------------------------------------------------
// Passive-port smoke: env.ep_0 is UVM_PASSIVE (monitor only) and router 0's
// Eject port is driven by a plain SV stub in tb_top_mesh (+ep0_stub), standing
// in for a real NI. The stub sends one flit from R0 to every other router;
// the active ports send one flit each to R0. The scoreboard must match all
// of them, which proves the expectation side works with no driver on a port.
//
// Run: make run-mesh TEST=floonoc_mesh_passive_test PLUSARGS=+ep0_stub
// -----------------------------------------------------------------------------
class floonoc_mesh_passive_test extends floonoc_mesh_smoke_test;

  `uvm_component_utils(floonoc_mesh_passive_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function int unsigned n_expected();
    return 2 * (NumRouters - 1);   // stub: R0 -> every other; seqs: every other -> R0
  endfunction

  virtual function void build_phase(uvm_phase phase);
    floonoc_mesh_env_cfg cfg;
    if (!$test$plusargs("ep0_stub")) begin
      `uvm_fatal("TEST", "floonoc_mesh_passive_test needs +ep0_stub (the tb_top_mesh stub drives router 0)")
    end
    cfg = floonoc_mesh_env_cfg::type_id::create("cfg");
    cfg.ep_active[0] = UVM_PASSIVE;
    uvm_config_db#(floonoc_mesh_env_cfg)::set(this, "env", "cfg", cfg);
    super.build_phase(phase);   // creates env
  endfunction

  virtual task run_stimulus();
    floonoc_mesh_send_seq s [NumRouters];
    floonoc_mesh_flit_item item;
    for (int unsigned r = 1; r < NumRouters; r++) begin
      s[r] = floonoc_mesh_send_seq::type_id::create($sformatf("to_r0_from_%0d", r));
      item = floonoc_mesh_flit_item::type_id::create($sformatf("p_%0d", r));
      item.src_router = r;
      item.dst_router = 0;
      item.payload    = payload_t'(64'hA5A5_0000_0000_0000 + 64'(r));
      s[r].items.push_back(item);
      s[r].start(env.ep[r].sqr);
    end
    // The stub runs on its own; wait until all of its flits were accepted too.
    wait (env.sb.n_accepted >= n_expected());
  endtask

  virtual function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    if (env.ep[0].drv != null || env.ep[0].sqr != null || env.ep[0].stim_chk != null) begin
      `uvm_error("TEST", "env.ep_0 is configured passive but built a driver, sequencer or stimulus checker")
    end
    if (env.sb.n_matched != n_expected()) begin
      `uvm_error("TEST", $sformatf("matched %0d flits, expected %0d (%0d from the passive port's stub)",
                                   env.sb.n_matched, n_expected(), NumRouters - 1))
    end
  endfunction

endclass : floonoc_mesh_passive_test
```
Include it in `floonoc_mesh_uvm_pkg.sv` after `` `include "floonoc_mesh_negative_tests.sv" ``.

- [ ] **Step 2: Run without the stub — must fail**

Run: `make build-mesh && make run-mesh TEST=floonoc_mesh_passive_test PLUSARGS=+ep0_stub; echo rc=$?`
Expected: rc≠0 and `TEST FAILED`. With no stub yet, router 0's input pins are undriven and only N-1 flits can ever be accepted, so `run_stimulus` never reaches `n_expected()` and the sequence watchdog reports `forward progress stopped`. X on the undriven port may add other errors on top; any failure is the expected outcome here.

- [ ] **Step 3: Add the stub to `tb/top/tb_top_mesh.sv`** (after the `gen_ep` loop)

```systemverilog
  // ---------------------------------------------------------------------------
  // +ep0_stub: a wire-level stand-in for a real NI on router 0's Eject port,
  // used only by floonoc_mesh_passive_test (which makes env.ep_0 passive, so
  // no UVM driver writes these pins). Sends one flit from R0 to every other
  // router, holding valid/data until ready, and is an always-ready sink.
  // ---------------------------------------------------------------------------
  initial begin : ep0_stub
    floonoc_mesh_flit_item it;
    if ($test$plusargs("ep0_stub")) begin
      ep_if[0].valid_in  = 1'b0;
      ep_if[0].data_in   = '0;
      ep_if[0].ready_out = 1'b1;
      wait (rst_n === 1'b1);
      @(posedge clk);
      for (int unsigned d = 1; d < NumRouters; d++) begin
        it = new($sformatf("stub_%0d", d));
        it.src_router = 0;
        it.dst_router = d;
        it.payload    = payload_t'(64'h5700_0000_0000_0000 + 64'(d));
        ep_if[0].valid_in <= 1'b1;
        ep_if[0].data_in  <= it.as_flit();
        do @(posedge clk); while (!(ep_if[0].valid_in === 1'b1 && ep_if[0].ready_in === 1'b1));
        ep_if[0].valid_in <= 1'b0;
      end
    end
  end
```

- [ ] **Step 4: Passive smoke passes**

Run: `make build-mesh && make run-mesh TEST=floonoc_mesh_passive_test PLUSARGS=+ep0_stub`
Expected: `mesh run PASS`; log has `[SB] accepted=6 delivered=6 matched=6 mismatched=0 pending=0` at 2x2 and `TEST PASSED`.

- [ ] **Step 5: Add a Makefile target** (after `run-negative-mesh`)

```make
# Passive-port smoke: env.ep_0 passive, router 0 driven by the tb_top_mesh stub.
run-passive-mesh:
	$(MAKE) run-mesh TEST=floonoc_mesh_passive_test PLUSARGS=+ep0_stub
```
and add `run-passive-mesh` to the `.PHONY` list if the Makefile has one (`grep -n PHONY Makefile`).

- [ ] **Step 6: Everything else still green**

Run: `make run-mesh && make run-negative-mesh && make run-passive-mesh`
Expected: all PASS, `all 6 fault injections were caught`.

- [ ] **Step 7: Commit**

```bash
git add tb/tests/floonoc_mesh_passive_test.sv tb/top/tb_top_mesh.sv tb/pkg/floonoc_mesh_uvm_pkg.sv Makefile
git commit -m "test(mesh): passive-port smoke with a wire-level stub on router 0

env.ep_0 is passive and a plain SV injector drives its pins; the scoreboard
matches the stub's flits with no driver on that port."
```

---

### Task 6: Sizes, hotspot, xezim, docs

**Files:**
- Modify: `docs/verification_plan.md`, `docs/uvm_coverage.md`, `docs/known_issues.md`, `docs/compatibility.md`

- [ ] **Step 1: 5x5 on Verilator**

Run:
```bash
make build-mesh MESH_X=5 MESH_Y=5 && make run-mesh MESH_X=5 MESH_Y=5
make run-mesh MESH_X=5 MESH_Y=5 TEST=floonoc_mesh_hotspot_test PLUSARGS="+hs_mode=ring +hs_fill"
make run-passive-mesh MESH_X=5 MESH_Y=5
```
Expected: smoke 102/102 and `link_cg coverage = 100.0% (80 links)`; hotspot `TEST PASSED`, 104 matched, `[LAT]` max 115; passive `matched=48`.

- [ ] **Step 2: xezim, 2x2 and 5x5**

Binary: `/Users/chenbh/verification/xezim/wt-latest/target/release/xezim` (stock `e8266416`).
Usage is `run_xezim_mesh.sh <TEST> [plusargs...]`, size from `MESH_X`/`MESH_Y`, log at `logs/xezim_mesh[_XxY]_<TEST>.log`.
Run:
```bash
local-notes/run_xezim_mesh.sh floonoc_mesh_smoke_test
MESH_X=5 MESH_Y=5 local-notes/run_xezim_mesh.sh floonoc_mesh_hotspot_test +hs_mode=ring +hs_fill
local-notes/run_xezim_mesh.sh floonoc_mesh_neg_encode_test
local-notes/run_xezim_mesh.sh floonoc_mesh_passive_test +ep0_stub
```
Expected: 30/30, hops 41/41, link_cg 100% (8); 5x5 hotspot 104/104 hops 208/208 `[LAT] max 115`; NM6 shows `[STIM] stimulus mismatch at router 0` and TEST FAILED; passive 6/6.
A failure that Verilator does not show is a xezim bug in a new shape (interface array + generate-initial vif sets, per-port virtual interfaces): reduce it to a standalone repro under `/Users/chenbh/verification/xezim/repros/`, record it in CLAUDE.md, do NOT change the bench to avoid it.

- [ ] **Step 3: Docs**

- `docs/verification_plan.md`: NM3 rows (lines ~35 for single-router stay; line ~203 mesh) path `env.agent.drv` → `env.ep_*.drv`; line ~89 `env.agent.sqr_<r>` / `drv_<r>` → `env.ep_<r>.sqr` / `.drv`; add mesh row
  `| NM6 | Router 0's first flit driven with dst x/y swapped while sent_ap publishes the intent | corrupt_encode_idx (config_db, env.ep_0.drv) | per-agent stimulus checker (intent vs wire) | stimulus mismatch at router 0 | **passing** (caught) |`
  and a requirement row for the stimulus check (next free RM number: `grep -n "^| RM" docs/verification_plan.md | tail -1`), plus a row for the passive smoke.
- `docs/uvm_coverage.md` line ~154: replace the per-router arrays row with `| per-port endpoint agent (is_active) | floonoc_mesh_ep_agent ep_<r> | reuse under a system TB; passive builds monitor only |`; line ~156 glob → `env.ep_*.drv`; add `| uvm_agent is_active via config_db enum | floonoc_mesh_env_cfg.ep_active | floonoc_mesh_passive_test |`.
- `docs/known_issues.md`: new KI "Passive ports: mesh scoreboard trusts the wire" with the design doc's trade-off items 1-3 (shared decoder, NI encode bug, double-missed handshake), each with its active/passive status.
- `docs/compatibility.md`: new numbers for both simulators from Steps 1-2.

- [ ] **Step 4: Commit**

```bash
git add docs/verification_plan.md docs/uvm_coverage.md docs/known_issues.md docs/compatibility.md
git commit -m "docs(mesh): endpoint agents, NM6, passive smoke, known limits of passive ports"
```

- [ ] **Step 5: Update local notes (not committed)**

Add a dated block at the top of `CLAUDE.md`: branch, commits, Verilator + xezim numbers, any xezim delta found. Update the design artifact's status chip from "proposal" to "implemented on refactor/mesh-endpoint-agents".

---

### Follow-up (separate plan, not in this branch's scope)

Single-router bench: `tb/env/floonoc_env.sv:35` has the same `drv.sent_ap → sb.in_imp` coupling and N4 is its encode negative. Same split (stim checker in `floonoc_agent`, scoreboard from `mon.in_ap`). Write its own plan once this branch is merged.

---

## Self-review

- Spec coverage: interface (T1), top + tap (T1), ep agent (T1/T3), stim checker (T3), driver knob (T1), monitor per-port + accept_time + check_src_id (T1/T2/T4), env_cfg (T4), env (T1/T2/T4), vsqr/sequences/hotspot monitor (T1/T4), scoreboard comments + check_hops (T2/T4), NM3 path + NM6 (T1/T3), passive smoke (T5), pkg/scripts/Makefile (T1/T3/T5), docs incl. known limits (T6), acceptance on both sims (T6), single-router follow-up (noted).
- Deviation from the artifact: the passive stub is selected at run time by `+ep0_stub`, not by a `+define+FLOO_VERIF_MESH_PASSIVE_EP0` compile switch, so no second build is needed. `check_hops` on the scoreboard is new (needed when `has_link_mon=0`). The monitor member is `ep_router`, not `router_idx` (name clash with the package function).
- Names used consistently: `floonoc_ep_if`, `floonoc_mesh_ep_agent` (`sqr`, `drv`, `mon`, `stim_chk`, `router_idx`), `floonoc_mesh_stim_checker` (`exp_imp`, `obs_imp`, `write_stim_exp`, `write_stim_obs`), `floonoc_mesh_env_cfg` (`ep_active`, `check_src_id`, `has_link_mon`, `has_vsqr`), config keys `vif` (ep), `mesh_vif` (tap), `link_vif`, `router_idx`, `is_active`, `check_src_id`, `check_hops`, `corrupt_encode_idx`.
