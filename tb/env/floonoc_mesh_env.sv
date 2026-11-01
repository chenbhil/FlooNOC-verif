// -----------------------------------------------------------------------------
// Mesh environment: one shared floonoc_port_agent per router Eject port
// (ep_<r>, port_idx = r), the end-to-end mesh scoreboard (+ RM8 per-hop check
// fed by the link monitor), coverage, an optional hotspot monitor and the
// virtual sequencer.
//
// The scoreboard's expectation side is fed by every endpoint MONITOR's in_ap:
// what the DUT actually accepted. That is the only feed that also works when
// an endpoint agent is passive (a real NI drives the port). The A8 protection
// against a self-certifying driver encode bug lives in each ACTIVE agent's
// floonoc_stim_checker (driver intent vs wire), inside the shared agent.
//
// Every ep_<r>.drv is a floonoc_mesh_port_driver (instance factory override
// below): the shared driver plus the shared floonoc_mesh_ready_ctrl.
//
// link_mon is a passive monitor over the inter-router links
// (floonoc_mesh_link_if, config_db "link_vif"). Its hops feed the RM8 check
// and link coverage.
//
// Configuration: floonoc_mesh_env_cfg under "cfg" (defaults = standalone
// bench): per-port active/passive and src_id check, optional link tap and
// virtual sequencer.
// -----------------------------------------------------------------------------
class floonoc_mesh_env extends uvm_env;

  `uvm_component_utils(floonoc_mesh_env)

  floonoc_mesh_env_cfg         cfg;
  floonoc_port_agent           ep [NumRouters];
  floonoc_mesh_scoreboard      sb;
  floonoc_mesh_cov             cov;
  floonoc_mesh_link_monitor    link_mon;
  floonoc_mesh_link_cov        link_cov;
  floonoc_mesh_vsequencer      vsqr;
  floonoc_mesh_ready_ctrl      ready_ctrl;
  floonoc_mesh_hotspot_monitor hs_mon;   // only when "hotspot_target" is set

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(floonoc_mesh_env_cfg)::get(this, "", "cfg", cfg)) begin
      cfg = floonoc_mesh_env_cfg::type_id::create("cfg");
    end
    floonoc_port_driver::type_id::set_inst_override(
        floonoc_mesh_port_driver::get_type(), "ep_*.drv", this);
    ready_ctrl = floonoc_mesh_ready_ctrl::type_id::create("ready_ctrl");
    uvm_config_db#(floonoc_mesh_ready_ctrl)::set(this, "ep_*.drv", "ready_ctrl", ready_ctrl);
    for (int unsigned r = 0; r < NumRouters; r++) begin
      string n = $sformatf("ep_%0d", r);
      uvm_config_db#(int unsigned)::set(this, n, "port_idx", r);
      uvm_config_db#(uvm_active_passive_enum)::set(this, n, "is_active", cfg.ep_active[r]);
      uvm_config_db#(bit)::set(this, {n, ".mon"}, "check_src_id", cfg.check_src_id[r]);
      uvm_config_db#(xy_id_t)::set(this, {n, ".mon"}, "exp_src_id", router_id(r));
      uvm_config_db#(string)::set(this, {n, ".mon"}, "port_name", $sformatf("R%0d", r));
      ep[r] = floonoc_port_agent::type_id::create(n, this);
    end
    if (cfg.has_vsqr) vsqr = floonoc_mesh_vsequencer::type_id::create("vsqr", this);
    begin
      int t;
      if (uvm_config_db#(int)::get(this, "", "hotspot_target", t)) begin
        uvm_config_db#(int)::set(this, "hs_mon", "hotspot_target", t);
        uvm_config_db#(floonoc_mesh_ready_ctrl)::set(this, "hs_mon", "ready_ctrl", ready_ctrl);
        if (!cfg.has_link_mon) begin
          `uvm_fatal("ENV", "the hotspot monitor reads the link tap: it needs cfg.has_link_mon = 1")
        end
        hs_mon = floonoc_mesh_hotspot_monitor::type_id::create("hs_mon", this);
      end
    end
    uvm_config_db#(bit)::set(this, "sb", "check_hops", cfg.has_link_mon);
    sb  = floonoc_mesh_scoreboard::type_id::create("sb", this);
    cov = floonoc_mesh_cov::type_id::create("cov", this);
    if (cfg.has_link_mon) begin
      link_mon = floonoc_mesh_link_monitor::type_id::create("link_mon", this);
      link_cov = floonoc_mesh_link_cov::type_id::create("link_cov", this);
    end
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    for (int unsigned r = 0; r < NumRouters; r++) begin
      ep[r].mon.in_ap.connect(sb.in_imp);
      ep[r].mon.out_ap.connect(sb.out_imp);
      ep[r].mon.out_ap.connect(cov.analysis_export);
      if (hs_mon != null) ep[r].mon.in_ap.connect(hs_mon.in_imp);
      if (vsqr != null)   vsqr.sqr[r] = ep[r].sqr;   // null for a passive port
    end
    if (vsqr != null) vsqr.ready_ctrl = ready_ctrl;
    if (link_mon != null) begin
      link_mon.hop_ap.connect(sb.hop_imp);
      link_mon.hop_ap.connect(link_cov.analysis_export);
    end
  endfunction

endclass : floonoc_mesh_env
