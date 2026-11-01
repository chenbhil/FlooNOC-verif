// -----------------------------------------------------------------------------
// Passive-port smoke, shaped like the system bench of spec Section 9:
// env.ep_0 is UVM_PASSIVE (monitor only) and router 0's Eject port is driven
// by a plain SV stub in tb_top_mesh (+ep0_stub), standing in for a real NI.
// No virtual sequencer and no link tap either (has_vsqr = has_link_mon = 0).
// The stub sends one flit from R0 to every other router; each active port
// sends one flit to R0. The scoreboard must match all 2*(N-1), which proves
// the expectation side works with no driver on a port.
//
// Run: make run-passive-mesh   (= run-mesh TEST=floonoc_mesh_passive_test PLUSARGS=+ep0_stub)
// -----------------------------------------------------------------------------
class floonoc_mesh_passive_test extends floonoc_mesh_smoke_test;

  `uvm_component_utils(floonoc_mesh_passive_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
    exp_matched = int'(2 * (NumRouters - 1));
  endfunction

  virtual function void build_phase(uvm_phase phase);
    floonoc_mesh_env_cfg cfg;
    if (!$test$plusargs("ep0_stub")) begin
      `uvm_fatal("TEST", "floonoc_mesh_passive_test needs +ep0_stub (the tb_top_mesh stub drives router 0)")
    end
    cfg = floonoc_mesh_env_cfg::type_id::create("cfg");
    cfg.ep_active[0] = UVM_PASSIVE;
    cfg.has_vsqr     = 1'b0;
    cfg.has_link_mon = 1'b0;
    uvm_config_db#(floonoc_mesh_env_cfg)::set(this, "env", "cfg", cfg);
    super.build_phase(phase);   // creates env
  endfunction

  virtual task run_stimulus();
    floonoc_port_send_seq  s;
    floonoc_mesh_flit_item item;
    for (int unsigned r = 1; r < NumRouters; r++) begin
      s    = floonoc_port_send_seq::type_id::create($sformatf("to_r0_from_%0d", r));
      item = floonoc_mesh_flit_item::type_id::create($sformatf("p_%0d", r));
      item.src_router = r;
      item.dst_router = 0;
      item.payload    = payload_t'(64'hA5A5_0000_0000_0000 + 64'(r));
      s.items.push_back(item);
      s.start(env.ep[r].sqr);
    end
    // The stub runs on its own; wait until its flits were accepted too.
    wait (env.sb.n_accepted >= unsigned'(exp_matched));
  endtask

  virtual function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    if (env.ep[0].drv != null || env.ep[0].sqr != null || env.ep[0].stim_chk != null) begin
      `uvm_error("TEST", "env.ep_0 is configured passive but built a driver, sequencer or stimulus checker")
    end
    if (env.vsqr != null || env.link_mon != null) begin
      `uvm_error("TEST", "has_vsqr = 0 / has_link_mon = 0 were ignored by the env")
    end
  endfunction

endclass : floonoc_mesh_passive_test
