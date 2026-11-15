// -----------------------------------------------------------------------------
// Smoke test: run the smoke sequence, drain the scoreboard, end via
// objections, report explicit PASS/FAIL. A drain watchdog dumps all stuck
// in-flight flits before failing if forward progress stops.
// -----------------------------------------------------------------------------
class floonoc_smoke_test extends uvm_test;

  `uvm_component_utils(floonoc_smoke_test)

  floonoc_router_env env;

  // Budgets in cycles of the 10ns clock. The sequence budget catches stalled
  // stimulus (e.g. permanent backpressure); the drain budget catches accepted
  // flits that never reach an output.
  int unsigned seq_cycle_budget   = 5000;
  int unsigned drain_cycle_budget = 2000;

  // Ladder rungs set this to the exact number of flits that must match;
  // -1 = any non-zero number (smoke).
  int exp_matched = -1;

  // Multi-flit packets (opt-in, default off): +max_pkt_len=N draws each
  // packet's length from 1..N, +pkt_gap_pct=P is the per-body-flit chance of
  // an idle gap. Read once here, handed to the sequence. exp_matched counts
  // FLITS (the scoreboard's unit); run_stimulus derives it from seq.n_sent.
  int exp_packets = -1;
  int unsigned max_pkt_len = 1;
  int unsigned pkt_gap_pct = 0;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    int v, vs;
    super.build_phase(phase);
    env = floonoc_router_env::type_id::create("env", this);
    // Read here and handed to the sequence (spec 4.9 says "through the env cfg
    // objects"; equivalent here: the knobs reach only floonoc_smoke_seq, which
    // this test starts itself, and no VIP component reads them).
    // Signed reads (as in floonoc_mesh_smoke_test): a negative value must be
    // rejected here, not wrap to a huge unsigned count.
    if ($value$plusargs("max_pkt_len=%d", vs)) begin
      if (vs < 1 || vs > 64) begin
        `uvm_fatal("TEST", $sformatf("+max_pkt_len=%0d is outside 1..64 (1 = single-flit packets, the default)", vs))
      end
      max_pkt_len = unsigned'(vs);
    end
    if ($value$plusargs("pkt_gap_pct=%d", v)) begin
      if (v < 0 || v > 100) begin
        `uvm_fatal("TEST", $sformatf("+pkt_gap_pct=%0d is a percentage: must be 0..100", v))
      end
      pkt_gap_pct = unsigned'(v);
    end
  endfunction

  // The stimulus. Derived tests override only this; watchdogs, drain and the
  // PASS criteria in run_phase/report_phase are shared.
  virtual task run_stimulus();
    floonoc_smoke_seq seq;
    bit derive = (exp_matched < 0);
    seq = floonoc_smoke_seq::type_id::create("seq");
    seq.max_pkt_len = max_pkt_len;
    seq.pkt_gap_pct = pkt_gap_pct;
    seq.start(env.vsqr);
    // exp_matched below follows n_sent, so a sequence that silently sends
    // fewer flits would still pass. Floor it from the configuration: every
    // directed and random flit, and at least 2 per concurrent round.
    begin
      int unsigned floor_n = $size(floonoc_smoke_seq::DirectedFlits) + seq.num_random
                             + 2 * seq.num_concurrent;
      if (seq.n_pkts_sent < floor_n || seq.n_sent < seq.n_pkts_sent) begin
        `uvm_error("TEST", $sformatf("sequence sent %0d packets / %0d flits, expected at least %0d packets",
                                     seq.n_pkts_sent, seq.n_sent, floor_n))
      end
      if (seq.n_sent < floor_n) begin
        `uvm_error("TEST", $sformatf("sequence sent %0d flits, expected at least %0d",
                                     seq.n_sent, floor_n))
      end
    end
    // Every flit the sequence handed to a driver must match: a silently
    // dropped flit fails the test. (report_phase also fails on n_matched==0.)
    if (derive) exp_matched = int'(seq.n_sent);
    // Wire-derived packet count (scoreboard, from hdr.last) must equal what the
    // sequence sent; checked once the drain is done in check_phase.
    exp_packets = int'(seq.n_pkts_sent);
  endtask

  virtual task run_phase(uvm_phase phase);
    bit seq_done = 1'b0;
    int unsigned waited = 0;

    phase.raise_objection(this, "smoke sequence running");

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

    // Drain: all accepted flits must eventually be delivered
    waited = 0;
    while (env.sb.pending_count() > 0 && waited < drain_cycle_budget) begin
      #10ns;
      waited++;
    end
    if (env.sb.pending_count() > 0) begin
      env.sb.dump_pending();
      `uvm_error("TEST", $sformatf(
        "forward progress stopped: %0d flit(s) still in flight after %0d cycles",
        env.sb.pending_count(), drain_cycle_budget))
    end

    // A few idle cycles so any spurious late output would be caught
    #200ns;

    phase.drop_objection(this, "smoke sequence drained");
  endtask

  virtual function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    if (exp_packets >= 0 && int'(env.sb.n_packets) != exp_packets) begin
      `uvm_error("TEST", $sformatf("scoreboard saw %0d packets on the wire, the sequence sent %0d",
                                   env.sb.n_packets, exp_packets))
    end
  endfunction

  virtual function void report_phase(uvm_phase phase);
    uvm_report_server svr = uvm_report_server::get_server();
    bit fail = (svr.get_severity_count(UVM_ERROR) > 0) ||
               (svr.get_severity_count(UVM_FATAL) > 0) ||
               (env.sb.n_matched == 0) || (env.sb.n_mismatched > 0) ||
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

endclass : floonoc_smoke_test
