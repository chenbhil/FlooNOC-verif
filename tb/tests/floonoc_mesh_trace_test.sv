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
