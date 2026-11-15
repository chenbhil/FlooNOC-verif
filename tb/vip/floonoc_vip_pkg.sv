// -----------------------------------------------------------------------------
// Shared FlooNoC VIP: bench-neutral item, port interface agent (driver,
// monitor, stimulus checker) and a send sequence, a packet sequence and a packet tracker. Used by the router bench
// (5 port agents) and, from SP2, by the mesh bench (one per Eject port).
// Depends only on uvm_pkg, floo_pkg and floo_tb_common_pkg.
// -----------------------------------------------------------------------------
`include "uvm_macros.svh"

package floonoc_vip_pkg;

  import uvm_pkg::*;
  import floo_pkg::*;
  import floo_tb_common_pkg::*;

  `include "floonoc_flit_item.sv"
  `include "floonoc_stim_checker.sv"
  `include "floonoc_port_driver.sv"
  `include "floonoc_port_monitor.sv"
  `include "floonoc_port_agent.sv"
  `include "floonoc_port_send_seq.sv"
  `include "floonoc_packet_seq.sv"
  `include "floonoc_packet_obs.sv"
  `include "floonoc_packet_tracker.sv"

endpackage : floonoc_vip_pkg
