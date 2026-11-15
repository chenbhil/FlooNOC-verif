// -----------------------------------------------------------------------------
// Router negatives N5, N6 (multi-flit): same contract as floonoc_negative_tests.sv
// (each MUST end in *** TEST FAILED *** with a specific diagnostic; run by
// `make run-negative`). Kept in their own file because they need the packet
// sequences of floonoc_router_packet_tests.sv.
// -----------------------------------------------------------------------------

// N5: a 3-flit Eject packet whose LAST flit goes out with hdr.last = 0 on the
// wire (driver drop_last_idx = 2: the third driven flit), while sent_ap still
// says last = 1. The DUT never sees the packet end: it keeps East locked to
// Eject, so a following West -> East flit can never leave. Diagnostics that
// must appear: the stimulus checker ("stimulus mismatch at port 4": intent
// last = 1, wire last = 0), the packet trackers' "packet closure", and the
// stuck West flit ("forward progress stopped" / never delivered).
class floonoc_neg_droplast_test extends floonoc_smoke_test;

  `uvm_component_utils(floonoc_neg_droplast_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    uvm_config_db#(int)::set(this, "env.port_eject.drv", "drop_last_idx", 2);
    drain_cycle_budget = 300;
  endfunction

  virtual task run_stimulus();
    floonoc_neglie_seq s = floonoc_neglie_seq::type_id::create("s");
    s.lie    = 0;
    s.follow = 1;
    s.start(env.vsqr);
  endtask

endclass : floonoc_neg_droplast_test


// N6: a lying-body packet (body dst_id West, North; head East) with the
// scoreboard told to model the first BODY flit by its own dst_id instead of
// its head's route (ignore_lock_idx = 0). The DUT, correctly, delivers every
// flit at East, so the first body flit is "unexpected" there and its
// misplaced expectation is never delivered.
class floonoc_neg_locklie_test extends floonoc_smoke_test;

  `uvm_component_utils(floonoc_neg_locklie_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    uvm_config_db#(int)::set(this, "env.sb", "ignore_lock_idx", 0);
    drain_cycle_budget = 300;
  endfunction

  virtual task run_stimulus();
    floonoc_neglie_seq s = floonoc_neglie_seq::type_id::create("s");
    s.start(env.vsqr);
  endtask

endclass : floonoc_neg_locklie_test
