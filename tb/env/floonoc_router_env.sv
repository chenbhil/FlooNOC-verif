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
  // Packet trackers: one per port stream, input side (what each input
  // receives) and output side (what each output delivers; atomicity of an
  // output across a packet shows here). Output-side packets feed pkt_cov.
  floonoc_packet_tracker    trk_in  [NumPorts];
  floonoc_packet_tracker    trk_out [NumPorts];
  floonoc_pkt_cov           pkt_cov;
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
    pkt_cov = floonoc_pkt_cov::type_id::create("pkt_cov", this);
    for (int unsigned p = 0; p < NumPorts; p++) begin
      trk_in[p]  = floonoc_packet_tracker::type_id::create($sformatf("trk_in_%0d", p), this);
      trk_out[p] = floonoc_packet_tracker::type_id::create($sformatf("trk_out_%0d", p), this);
      trk_in[p].clk_period  = cfg.clk_period;   // feeds `stretched` only
      trk_out[p].clk_period = cfg.clk_period;
    end
    vsqr = floonoc_router_vsequencer::type_id::create("vsqr", this);
  endfunction

  virtual function void report_phase(uvm_phase phase);
    int unsigned pk [2][4];   // [side: 0 in, 1 out][packets, multi, gapped, stretched]
    super.report_phase(phase);
    foreach (pk[s, k]) pk[s][k] = 0;
    for (int unsigned p = 0; p < NumPorts; p++) begin
      pk[0][0] += trk_in[p].n_packets;  pk[0][1] += trk_in[p].n_multi;
      pk[0][2] += trk_in[p].n_gapped;   pk[0][3] += trk_in[p].n_stretched;
      pk[1][0] += trk_out[p].n_packets; pk[1][1] += trk_out[p].n_multi;
      pk[1][2] += trk_out[p].n_gapped;  pk[1][3] += trk_out[p].n_stretched;
    end
    // single-flit runs keep their pre-packet log (same rule as the scoreboard's report line)
    if (pk[0][1] == 0 && pk[1][1] == 0) return;
    `uvm_info("PKT", $sformatf(
      "in-side  packets=%0d multi=%0d gapped=%0d stretched=%0d",
      pk[0][0], pk[0][1], pk[0][2], pk[0][3]), UVM_LOW)
    `uvm_info("PKT", $sformatf(
      "out-side packets=%0d multi=%0d gapped=%0d stretched=%0d",
      pk[1][0], pk[1][1], pk[1][2], pk[1][3]), UVM_LOW)
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    for (int unsigned p = 0; p < NumPorts; p++) begin
      port[p].mon.in_ap.connect(sb.in_imp);
      port[p].mon.out_ap.connect(sb.out_imp);
      port[p].mon.out_ap.connect(cov.analysis_export);
      port[p].mon.in_ap.connect(trk_in[p].analysis_export);
      port[p].mon.out_ap.connect(trk_out[p].analysis_export);
      trk_out[p].pkt_ap.connect(pkt_cov.analysis_export);
      vsqr.sqr[p] = port[p].sqr;
    end
  endfunction

endclass : floonoc_router_env
