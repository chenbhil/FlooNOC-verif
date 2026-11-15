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
// Packet trackers (floonoc_packet_tracker, from the VIP): one per Eject OUTPUT
// (trk_eject[r], fed by ep[r].mon.out_ap) and, when the link tap exists, one
// per directed link (trk_link[r][d], fed by link_mon.flit_ap[r][d]). They are
// the mesh-level wormhole check: flits of two packets must not interleave at
// any router output. The tracker's contiguity rule is "src_id constant inside
// a packet". That is sufficient on a link: two packets from different sources
// differ in src_id, and two packets from the SAME source cannot interleave
// (one sequencer lock, one input FIFO, flits stay in order). Their routine
// report line is silenced (id verbosity); the env prints one aggregate line
// at the end, only when multi-flit packets were seen. Errors always print.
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
  floonoc_packet_tracker       trk_eject [NumRouters];
  floonoc_packet_tracker       trk_link  [NumRouters][4];   // null where no neighbor
  floonoc_mesh_pkt_cov         pkt_cov;                     // only when cfg.max_pkt_len > 1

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
    for (int unsigned r = 0; r < NumRouters; r++) begin
      trk_eject[r] = floonoc_packet_tracker::type_id::create($sformatf("trk_eject_r%0d", r), this);
      trk_eject[r].clk_period = cfg.clk_period;
      trk_eject[r].set_report_id_verbosity("PKT", UVM_LOW);
      if (!cfg.has_link_mon) continue;
      for (int unsigned d = 0; d < 4; d++) begin
        if (!has_neighbor(r, floo_pkg::route_direction_e'(d))) continue;
        trk_link[r][d] = floonoc_packet_tracker::type_id::create(
            $sformatf("trk_link_r%0d_%s", r, dir_name(d)), this);
        trk_link[r][d].clk_period = cfg.clk_period;
        trk_link[r][d].set_report_id_verbosity("PKT", UVM_LOW);
      end
    end
    if (cfg.max_pkt_len > 1) pkt_cov = floonoc_mesh_pkt_cov::type_id::create("pkt_cov", this);
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    for (int unsigned r = 0; r < NumRouters; r++) begin
      ep[r].mon.in_ap.connect(sb.in_imp);
      ep[r].mon.out_ap.connect(sb.out_imp);
      ep[r].mon.out_ap.connect(cov.analysis_export);
      ep[r].mon.out_ap.connect(trk_eject[r].analysis_export);
      if (pkt_cov != null) trk_eject[r].pkt_ap.connect(pkt_cov.analysis_export);
      if (hs_mon != null) ep[r].mon.in_ap.connect(hs_mon.in_imp);
      if (vsqr != null)   vsqr.sqr[r] = ep[r].sqr;   // null for a passive port
    end
    if (vsqr != null) vsqr.ready_ctrl = ready_ctrl;
    if (link_mon != null) begin
      link_mon.hop_ap.connect(sb.hop_imp);
      link_mon.hop_ap.connect(link_cov.analysis_export);
      for (int unsigned r = 0; r < NumRouters; r++)
        for (int unsigned d = 0; d < 4; d++)
          if (trk_link[r][d] != null) link_mon.flit_ap[r][d].connect(trk_link[r][d].analysis_export);
    end
  endfunction

  // One aggregate packet line, only when multi-flit packets were seen (the
  // default single-flit logs stay byte-identical).
  // gapped = wire idle cycles inside a packet; stretched = flits more than
  // 1.5 clocks apart (idle or backpressure). The links part is printed only
  // when there is a link tap (a passive system bench has none).
  virtual function void report_phase(uvm_phase phase);
    int unsigned ep_n, ep_m, ep_g, ep_s, ep_l, lk_n, lk_m, lk_g, lk_s, lk_l;
    super.report_phase(phase);
    for (int unsigned r = 0; r < NumRouters; r++) begin
      ep_n += trk_eject[r].n_packets;
      ep_m += trk_eject[r].n_multi;
      ep_g += trk_eject[r].n_gapped;
      ep_s += trk_eject[r].n_stretched;
      if (trk_eject[r].max_len > ep_l) ep_l = trk_eject[r].max_len;
      for (int unsigned d = 0; d < 4; d++) begin
        if (trk_link[r][d] == null) continue;
        lk_n += trk_link[r][d].n_packets;
        lk_m += trk_link[r][d].n_multi;
        lk_g += trk_link[r][d].n_gapped;
        lk_s += trk_link[r][d].n_stretched;
        if (trk_link[r][d].max_len > lk_l) lk_l = trk_link[r][d].max_len;
      end
    end
    if (ep_m > 0) begin
      if (link_mon != null) begin
        `uvm_info("PKT", $sformatf(
          "Eject outputs: packets=%0d multi=%0d gapped=%0d stretched=%0d max_len=%0d; links: packets=%0d multi=%0d gapped=%0d stretched=%0d max_len=%0d",
          ep_n, ep_m, ep_g, ep_s, ep_l, lk_n, lk_m, lk_g, lk_s, lk_l), UVM_LOW)
      end else begin
        `uvm_info("PKT", $sformatf(
          "Eject outputs: packets=%0d multi=%0d gapped=%0d stretched=%0d max_len=%0d",
          ep_n, ep_m, ep_g, ep_s, ep_l), UVM_LOW)
      end
    end
  endfunction

endclass : floonoc_mesh_env
