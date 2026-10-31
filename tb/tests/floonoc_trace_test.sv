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
    uvm_config_db#(int)::set(this, "env.port_*.drv", "ready_pct", 100);
  endfunction

  virtual task run_stimulus();
    floonoc_smoke_seq seq;
    seq = floonoc_smoke_seq::type_id::create("seq");
    seq.num_random = 0;
    seq.num_concurrent = 0;
    if (exp_matched < 0) exp_matched = $size(floonoc_smoke_seq::DirectedFlits);
    seq.start(env.vsqr);
  endtask

endclass : floonoc_trace_test
