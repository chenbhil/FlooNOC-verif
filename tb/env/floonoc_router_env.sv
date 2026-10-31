// -----------------------------------------------------------------------------
// Router env: one floonoc_port_agent per router port (port_north ...
// port_eject), a monitor-fed scoreboard, coverage and a virtual sequencer.
//
// Expectations come from every port MONITOR's in_ap (what the DUT actually
// received), so the env still checks when a port is passive. The protection
// against a self-certifying driver encode bug lives in each active agent's
// stimulus checker (see floonoc_stim_checker, N4).
// -----------------------------------------------------------------------------
class floonoc_router_env extends uvm_env;

  `uvm_component_utils(floonoc_router_env)

  floonoc_router_env_cfg    cfg;
  floonoc_port_agent        port [NumPorts];
  floonoc_scoreboard        sb;
  floonoc_cov               cov;
  floonoc_router_vsequencer vsqr;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(floonoc_router_env_cfg)::get(this, "", "cfg", cfg)) begin
      cfg = floonoc_router_env_cfg::type_id::create("cfg");
    end
    for (int unsigned p = 0; p < NumPorts; p++) begin
      string n = port_agent_name(p);
      uvm_config_db#(int unsigned)::set(this, n, "port_idx", p);
      uvm_config_db#(uvm_active_passive_enum)::set(this, n, "is_active", cfg.port_active[p]);
      uvm_config_db#(xy_id_t)::set(this, {n, ".mon"}, "exp_src_id", port_tag(p));
      port[p] = floonoc_port_agent::type_id::create(n, this);
    end
    sb   = floonoc_scoreboard::type_id::create("sb", this);
    cov  = floonoc_cov::type_id::create("cov", this);
    vsqr = floonoc_router_vsequencer::type_id::create("vsqr", this);
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    for (int unsigned p = 0; p < NumPorts; p++) begin
      port[p].mon.in_ap.connect(sb.in_imp);
      port[p].mon.out_ap.connect(sb.out_imp);
      port[p].mon.out_ap.connect(cov.analysis_export);
      vsqr.sqr[p] = port[p].sqr;
    end
  endfunction

endclass : floonoc_router_env
