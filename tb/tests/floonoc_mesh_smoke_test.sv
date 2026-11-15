// -----------------------------------------------------------------------------
// Mesh smoke test: run the smoke sequence, drain the scoreboard, end via
// objections, report explicit PASS/FAIL. A drain watchdog dumps all stuck
// in-flight flits before failing if forward progress stops.
//
// Packet plusargs, read ONCE here and handed down through the env cfg
// (floonoc_mesh_env_cfg), never inside the VIP:
//   +max_pkt_len=N   every packet has 1..N flits, N in 1..64 (default 1:
//                    single-flit traffic; out of range is a fatal error here,
//                    and the hotspot test reads the same validated cfg)
//   +pkt_gap_pct=P   per body flit, P% chance of a 1..3 cycle idle gap (default 0)
// With both absent the run is exactly the single-flit run of before.
//
// The drain budget is derived from the mesh diameter rather than being a flat
// literal, so it cannot silently under-budget if dut_config_mesh.svh grows.
// -----------------------------------------------------------------------------
class floonoc_mesh_smoke_test extends uvm_test;

  `uvm_component_utils(floonoc_mesh_smoke_test)

  floonoc_mesh_env env;

  // Upper bound for +max_pkt_len. Packets longer than this are not a
  // meaningful stimulus here (the packet coverage tops out at 5+ anyway).
  localparam int unsigned MAX_PKT_LEN_CAP = 64;

  // Budgets in cycles of the 10ns clock. The sequence budget catches stalled
  // stimulus (e.g. permanent backpressure); the drain budget catches accepted
  // flits that never reach an output.
  int unsigned seq_cycle_budget    = 5000;

  // Per-hop allowance: a flit crosses at most MeshDiameter routers, each
  // costing an input FIFO, an arbitration round and an output FIFO, and the
  // driver stalls ~20% of Eject-out cycles. 500 cycles per hop is roughly
  // 100x that worst case — deliberately loose, because this budget only has
  // to distinguish "draining" from "wedged".
  int unsigned drain_base_cycles   = 1000;
  int unsigned drain_per_hop_cycles = 500;

  // Expected matched-flit count. -1: derived from the smoke sequence's
  // n_sent. A ladder rung sets it in new() (0 = a rung with no traffic).
  int exp_matched = -1;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function int unsigned drain_cycle_budget();
    return drain_base_cycles + MeshDiameter * drain_per_hop_cycles;
  endfunction

  virtual function void build_phase(uvm_phase phase);
    floonoc_mesh_env_cfg cfg;
    int unsigned         v;
    int                  vs;
    super.build_phase(phase);
    // A derived test (passive) may have published its own cfg already: extend
    // that one, else make the default.
    if (!uvm_config_db#(floonoc_mesh_env_cfg)::get(this, "env", "cfg", cfg)) begin
      cfg = floonoc_mesh_env_cfg::type_id::create("cfg");
    end
    // Signed read: a negative value must be rejected, not wrap to a huge count.
    if ($value$plusargs("max_pkt_len=%d", vs)) begin
      if (vs < 1 || vs > int'(MAX_PKT_LEN_CAP)) begin
        `uvm_fatal("TEST", $sformatf("+max_pkt_len=%0d is outside 1..%0d (the packet generators and coverage are sized for that)",
                                     vs, MAX_PKT_LEN_CAP))
      end
      cfg.max_pkt_len = unsigned'(vs);
    end
    if ($value$plusargs("pkt_gap_pct=%d", v)) begin
      if (v > 100) `uvm_fatal("TEST", "+pkt_gap_pct must be 0..100")
      cfg.pkt_gap_pct = v;
    end
    uvm_config_db#(floonoc_mesh_env_cfg)::set(this, "env", "cfg", cfg);
    env = floonoc_mesh_env::type_id::create("env", this);
  endfunction

  // Packet helpers for directed stimulus (ladder rungs, negatives): a packet
  // sequence with the head item `head`, started on the head's source router.
  protected function floonoc_packet_seq mk_pkt(floonoc_mesh_flit_item head, int unsigned len);
    floonoc_packet_seq ps = floonoc_packet_seq::type_id::create({"pkt_", head.get_name()});
    ps.proto = head;
    ps.len   = len;
    return ps;
  endfunction

  protected task start_pkt(floonoc_packet_seq ps);
    floonoc_mesh_flit_item h;
    if (!$cast(h, ps.proto)) `uvm_fatal("TEST", "packet head is not a mesh item")
    ps.start(env.ep[h.src_router].sqr);
  endtask

  // Start a smoke sequence and check it sent exactly what its knobs promise:
  // the scoreboard only checks what was accepted, so a sequence that silently
  // sent fewer flits would otherwise still pass.
  task run_smoke_seq(floonoc_mesh_smoke_seq seq);
    if (env.vsqr == null) begin
      `uvm_fatal("TEST", "this test starts a virtual sequence: set floonoc_mesh_env_cfg.has_vsqr = 1")
    end
    seq.max_pkt_len = env.cfg.max_pkt_len;
    seq.pkt_gap_pct = env.cfg.pkt_gap_pct;
    seq.start(env.vsqr);
    if (seq.n_sent != seq.expected_sends()) begin
      `uvm_error("TEST", $sformatf("smoke sequence sent %0d flits, expected %0d",
                                   seq.n_sent, seq.expected_sends()))
    end
    if (exp_matched < 0) exp_matched = int'(seq.n_flits);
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

  virtual task run_phase(uvm_phase phase);
    bit seq_done = 1'b0;
    int unsigned waited = 0;
    int unsigned drain_budget = drain_cycle_budget();

    phase.raise_objection(this, "mesh smoke sequence running");

    // Run the sequence under a forward-progress watchdog: if stimulus can
    // no longer be accepted (e.g. permanent backpressure), fail with a
    // diagnostic dump instead of hanging until the global watchdog.
    fork
      begin
        run_stimulus();
        seq_done = 1'b1;
      end
    join_none
    while (!seq_done && waited < seq_cycle_budget) begin
      #10ns;
      waited++;
    end
    if (!seq_done) begin
      env.sb.dump_pending();
      `uvm_error("TEST", $sformatf(
        "forward progress stopped: sequence still stalled after %0d cycles (%0d flit(s) in flight)",
        seq_cycle_budget, env.sb.pending_count()))
    end

    // Drain: all accepted flits must eventually be delivered. The poll below
    // runs on 10 ns boundaries (10k ns), which never coincide with posedges
    // (5 ns + 10k ns). That matters because the monitor's in_ap write and the
    // driver's item_done happen in the same timestep in different processes:
    // a poll on a posedge could observe either order. The negedge wait makes
    // the first pending_count() check structurally clear of that race.
    @(negedge env.ep[0].mon.vif.clk);
    waited = 0;
    while (env.sb.pending_count() > 0 && waited < drain_budget) begin
      #10ns;
      waited++;
    end
    if (env.sb.pending_count() > 0) begin
      env.sb.dump_pending();
      `uvm_error("TEST", $sformatf(
        "forward progress stopped: %0d flit(s) still in flight after %0d cycles",
        env.sb.pending_count(), drain_budget))
    end

    // A few idle cycles so any spurious late output would be caught
    #200ns;

    phase.drop_objection(this, "mesh smoke sequence drained");
  endtask

  virtual function void report_phase(uvm_phase phase);
    uvm_report_server svr = uvm_report_server::get_server();
    bit fail = (svr.get_severity_count(UVM_ERROR) > 0) ||
               (svr.get_severity_count(UVM_FATAL) > 0) ||
               (exp_matched < 0 && env.sb.n_matched == 0) || (env.sb.n_mismatched > 0) ||
               (exp_matched >= 0 && int'(env.sb.n_matched) != exp_matched);
    super.report_phase(phase);
    if (fail) begin
      `uvm_info("RESULT", "*** TEST FAILED ***", UVM_NONE)
    end else begin
      `uvm_info("RESULT", $sformatf(
        "*** TEST PASSED *** (%0d flits accepted, %0d delivered, %0d matched, 0 mismatches)",
        env.sb.n_accepted, env.sb.n_delivered, env.sb.n_matched), UVM_NONE)
    end
  endfunction

endclass : floonoc_mesh_smoke_test
