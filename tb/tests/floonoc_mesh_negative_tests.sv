// -----------------------------------------------------------------------------
// Mesh negative self-tests: each injects one controlled fault into the
// checking path (never into the DUT or upstream RTL) and MUST end in
// *** TEST FAILED *** with a specific diagnostic. They prove the mesh
// scoreboard and watchdogs are not vacuous. Executed by
// `make run-negative-mesh`, which inverts the pass criteria.
// See docs/verification_plan.md rows NM1-NM6.
//
// Injection indices count ACCEPTED flits (floonoc_mesh_scoreboard::n_accepted).
// RULE: NM1/NM2's indices (3 and 5) must land inside directed phase A (one
// flit per directed link, 2*[(X-1)*Y + X*(Y-1)] of them) at EVERY mesh size,
// so the injection point is topology-derived and seed-independent rather than
// a function of the random draw. Phase A has 8 flits at 2x2 (the smallest 2-D
// mesh), 24 at 3x3, 48 at 4x4 and 80 at 5x5, so 3 and 5 always qualify. (At
// 2x2 the full run is 8 + 4 diagonal + 3 burst + 15 random = 30 flits.)
// -----------------------------------------------------------------------------

// NM1: corrupt one expected payload -> R2 integrity check must fire
class floonoc_mesh_neg_payload_test extends floonoc_mesh_smoke_test;

  `uvm_component_utils(floonoc_mesh_neg_payload_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    uvm_config_db#(int)::set(this, "env.sb", "corrupt_payload_idx", 3);
  endfunction

endclass : floonoc_mesh_neg_payload_test


// NM2: model one flit as ejecting at the wrong router -> R1/R5/R6 checks must
// fire (unexpected flit at the real exit router and/or a stuck expectation).
// The scoreboard's wrong_router() helper guarantees the injected router is
// neither the true destination nor the source, so the injection can never
// degrade into a silent no-op.
class floonoc_mesh_neg_route_test extends floonoc_mesh_smoke_test;

  `uvm_component_utils(floonoc_mesh_neg_route_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    uvm_config_db#(int)::set(this, "env.sb", "corrupt_route_idx", 5);
    // The mis-modeled expectation can never drain; keep the budget short.
    drain_base_cycles    = 300;
    drain_per_hop_cycles = 0;
  endfunction

endclass : floonoc_mesh_neg_route_test


// NM3: hold permanent Eject backpressure on every router -> forward-progress
// watchdogs must fire with a diagnostic dump of every stuck in-flight flit
class floonoc_mesh_neg_stall_test extends floonoc_mesh_smoke_test;

  `uvm_component_utils(floonoc_mesh_neg_stall_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    uvm_config_db#(int)::set(this, "env.ep_*.drv", "ready_pct", 0);
    seq_cycle_budget     = 300;
    drain_base_cycles    = 100;
    drain_per_hop_cycles = 0;
  endfunction

endclass : floonoc_mesh_neg_stall_test


// NM4: perturb the scoreboard's XY-model direction for one OBSERVED link hop
// -> the RM8 per-hop path check must fire. The fault is in the model side of
// the comparison, never the DUT; it stands in for a DUT that sends a flit
// the wrong way. Hop #0 is the first link handshake of the directed phase,
// so the injection point is seed-independent.
class floonoc_mesh_neg_path_test extends floonoc_mesh_smoke_test;

  `uvm_component_utils(floonoc_mesh_neg_path_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    uvm_config_db#(int)::set(this, "env.sb", "corrupt_hop_idx", 0);
  endfunction

endclass : floonoc_mesh_neg_path_test


// NM5: delay one hotspot source's start by one clock edge -> the hotspot
// sequence's simultaneity self-check must fire and name the late source.
// Runs at any mesh size (at 2x2 the hotspot degrades to two sources, which
// is still enough to be late relative to).
class floonoc_mesh_neg_simul_test extends floonoc_mesh_hotspot_test;

  `uvm_component_utils(floonoc_mesh_neg_simul_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    late_src_idx = 0;
  endfunction

endclass : floonoc_mesh_neg_simul_test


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
    if (MeshX < 2 || MeshY < 2) begin
      `uvm_fatal("TEST", "the x/y swap needs both mesh dimensions >= 2 (MeshX, MeshY)")
    end
    super.build_phase(phase);
    uvm_config_db#(int)::set(this, "env.ep_0.drv", "corrupt_encode_idx", 0);
  endfunction

endclass : floonoc_mesh_neg_encode_test


// NM7: drop hdr.last on the LAST flit of a 3-flit packet (R0 -> R1) on the wire
// while the driver's sent_ap still says last = 1. The endpoint agent's
// stimulus checker reports the mismatch, and the packet never closes: the
// East link tracker and the Eject tracker at R1 each report "packet closure"
// at the end of the test. The scoreboard alone cannot see it (it models from
// the wire, where the flits are consistent).
//
// Lock evidence: the dropped last leaves R1's Eject output locked to the West
// input. A second, single-flit packet from R(1,1) (a DIFFERENT source) to R1
// wants that same output through R1's North input, so it must stay blocked
// and is never delivered ("never delivered" from the scoreboard). A single
// flit keeps the source's driver from blocking on a full input FIFO.
// The drain budget is short (the same trick as NM8): a stuck flit never drains.
class floonoc_mesh_neg_droplast_test extends floonoc_mesh_rung_base;

  `uvm_component_utils(floonoc_mesh_neg_droplast_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
    exp_matched = 3;
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    uvm_config_db#(int)::set(this, "env.ep_0.drv", "drop_last_idx", 2);
    drain_base_cycles    = 300;
    drain_per_hop_cycles = 0;
  endfunction

  virtual task run_stimulus();
    start_pkt(mk_pkt(mk(0, 1, 0), 3));
    // Blocked behind the lock left by the dropped last flit. Single flit, so
    // the driver is not held up by its own stall.
    start_pkt(mk_pkt(mk(router_idx(1, 1), router_idx(1, 0), 1), 1));
  endtask

endclass : floonoc_mesh_neg_droplast_test


// NM8: a lying-body packet (R(0,0) -> R(1,1), bodies naming other routers)
// whose first body flit the scoreboard models by its OWN dst_id, i.e. a model
// that ignores the route lock (sb knob ignore_lock_idx = 0). The DUT delivers
// every flit at R(1,1), so the model's expectations no longer fit: integrity /
// order mismatch at R(1,1) and the misfiled flit is never delivered.
class floonoc_mesh_neg_locklie_test extends floonoc_mesh_rung_base;

  `uvm_component_utils(floonoc_mesh_neg_locklie_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
    exp_matched = 4;
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    uvm_config_db#(int)::set(this, "env.sb", "ignore_lock_idx", 0);
    // The mis-modeled expectation can never drain; keep the budget short.
    drain_base_cycles    = 300;
    drain_per_hop_cycles = 0;
  endfunction

  virtual task run_stimulus();
    floonoc_packet_seq ps = mk_pkt(mk(router_idx(0, 0), router_idx(1, 1), 0), 4);
    ps.body_dst.push_back(router_id(router_idx(0, 1)));
    ps.body_dst.push_back(router_id(router_idx(1, 0)));
    ps.body_dst.push_back(router_id(router_idx(0, 1)));
    start_pkt(ps);
  endtask

endclass : floonoc_mesh_neg_locklie_test
