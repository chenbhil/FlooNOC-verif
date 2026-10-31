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


// Records the handshake time of every item written to it (accept_time for
// input-side items, obs_time for output-side ones). Used by rungs 4 and 5 to
// assert WHEN things happened, not just that they happened.
class floonoc_time_rec extends uvm_subscriber #(floonoc_flit_item);
  `uvm_component_utils(floonoc_time_rec)
  realtime times [$];
  bit      use_obs = 1'b0;
  function new(string name, uvm_component parent); super.new(name, parent); endfunction
  virtual function void write(floonoc_flit_item t);
    times.push_back(use_obs ? t.obs_time : t.accept_time);
  endfunction
  function bit all_same();
    foreach (times[i]) if (times[i] != times[0]) return 0;
    return 1;
  endfunction
  function bit all_distinct();
    foreach (times[i]) for (int j = i + 1; j < times.size(); j++) if (times[i] == times[j]) return 0;
    return 1;
  endfunction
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
  floonoc_time_rec in_t;
  function new(string name, uvm_component parent); super.new(name, parent); exp_matched = 2; endfunction
  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    in_t = floonoc_time_rec::type_id::create("in_t", this);
  endfunction
  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    for (int unsigned p = 0; p < NumPorts; p++) env.port[p].mon.in_ap.connect(in_t.analysis_export);
  endfunction
  virtual task run_stimulus();
    floonoc_rung4_seq s = floonoc_rung4_seq::type_id::create("s");
    s.start(env.vsqr);
  endtask
  virtual function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    if (in_t.times.size() != 2) begin
      `uvm_error("RUNG4", $sformatf("expected 2 input handshakes, saw %0d", in_t.times.size()))
    end else if (!in_t.all_same()) begin
      `uvm_error("RUNG4", $sformatf("the two inputs did not handshake in the same cycle: %0t vs %0t",
                                    in_t.times[0], in_t.times[1]))
    end
  endfunction
endclass

// Rung 5: three ports inject in the same cycle to the SAME output (contention).
class floonoc_rung5_contention_test extends floonoc_smoke_test;
  `uvm_component_utils(floonoc_rung5_contention_test)
  floonoc_time_rec in_t, out_t;
  function new(string name, uvm_component parent); super.new(name, parent); exp_matched = 3; endfunction
  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    in_t  = floonoc_time_rec::type_id::create("in_t", this);
    out_t = floonoc_time_rec::type_id::create("out_t", this);
    out_t.use_obs = 1'b1;
  endfunction
  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    for (int unsigned p = 0; p < NumPorts; p++) env.port[p].mon.in_ap.connect(in_t.analysis_export);
    env.port[32'(Eject)].mon.out_ap.connect(out_t.analysis_export);
  endfunction
  virtual task run_stimulus();
    floonoc_rung5_seq s = floonoc_rung5_seq::type_id::create("s");
    s.start(env.vsqr);
  endtask
  virtual function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    if (in_t.times.size() != 3 || !in_t.all_same()) begin
      `uvm_error("RUNG5", $sformatf("the 3 inputs must handshake in one cycle: saw %0d handshake(s), same-cycle=%0b",
                                    in_t.times.size(), in_t.all_same()))
    end
    if (out_t.times.size() != 3 || !out_t.all_distinct()) begin
      `uvm_error("RUNG5", $sformatf("the 3 Eject deliveries must fall in 3 distinct cycles: saw %0d, distinct=%0b",
                                    out_t.times.size(), out_t.all_distinct()))
    end
  endfunction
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
