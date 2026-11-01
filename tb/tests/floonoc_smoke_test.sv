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

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    env = floonoc_router_env::type_id::create("env", this);
  endfunction

  // The stimulus. Derived tests override only this; watchdogs, drain and the
  // PASS criteria in run_phase/report_phase are shared.
  virtual task run_stimulus();
    floonoc_smoke_seq seq;
    bit derive = (exp_matched < 0);
    seq = floonoc_smoke_seq::type_id::create("seq");
    seq.start(env.vsqr);
    // exp_matched below follows n_sent, so a sequence that silently sends
    // fewer flits would still pass. Floor it from the configuration: every
    // directed and random flit, and at least 2 per concurrent round.
    begin
      int unsigned floor_n = $size(floonoc_smoke_seq::DirectedFlits) + seq.num_random
                             + 2 * seq.num_concurrent;
      if (seq.n_sent < floor_n) begin
        `uvm_error("TEST", $sformatf("sequence sent %0d flits, expected at least %0d",
                                     seq.n_sent, floor_n))
      end
    end
    // Every flit the sequence handed to a driver must match: a silently
    // dropped flit fails the test. (report_phase also fails on n_matched==0.)
    if (derive) exp_matched = int'(seq.n_sent);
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
