// -----------------------------------------------------------------------------
// Configuration of floonoc_mesh_env. Defaults reproduce the standalone bench
// (every port active, every check on). A system-level testbench sets it under
// "cfg" at the env's path before the env is built, e.g. to make every Eject
// port passive because real NIs drive them (spec Section 9).
// -----------------------------------------------------------------------------
class floonoc_mesh_env_cfg extends uvm_object;

  `uvm_object_utils(floonoc_mesh_env_cfg)

  uvm_active_passive_enum ep_active    [NumRouters];  // per Eject port
  bit                     check_src_id [NumRouters];  // monitor: hdr.src_id == router_id(r)
  // Link tap (RM8 per-hop check, link coverage, hotspot monitor). Needs
  // floonoc_mesh_link_if, which reads our own floonoc_mesh_dut by hierarchical
  // reference: a system bench without that wrapper turns it off.
  bit                     has_link_mon = 1'b1;
  // Virtual sequencer (stimulus). Pointless when every port is passive.
  bit                     has_vsqr     = 1'b1;
  // Packet stimulus knobs, read ONCE from +max_pkt_len / +pkt_gap_pct by
  // floonoc_mesh_smoke_test and handed to the sequences through this object.
  // Defaults (1, 0) = today's single-flit traffic. max_pkt_len > 1 also makes
  // the env build the packet coverage.
  int unsigned            max_pkt_len  = 1;
  int unsigned            pkt_gap_pct  = 0;
  // Clock period handed to every packet tracker: only the "stretched" flag
  // (two flits more than 1.5 clocks apart, idle OR backpressure) needs it.
  // The default matches tb_top_mesh's clock (`always #5ns clk = ~clk`, so
  // 10ns). Change it here if that clock ever changes; "gapped" does not use it.
  realtime                clk_period   = 10ns;

  function new(string name = "floonoc_mesh_env_cfg");
    super.new(name);
    foreach (ep_active[r])    ep_active[r]    = UVM_ACTIVE;
    foreach (check_src_id[r]) check_src_id[r] = 1'b1;
  endfunction

endclass : floonoc_mesh_env_cfg
