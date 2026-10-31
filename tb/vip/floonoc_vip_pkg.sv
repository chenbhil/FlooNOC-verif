// -----------------------------------------------------------------------------
// Shared FlooNoC VIP: bench-neutral item, port interface agent (driver,
// monitor, stimulus checker) and a send sequence. Used by the router bench
// (5 port agents) and, from SP2, by the mesh bench (one per Eject port).
// Depends only on uvm_pkg, floo_pkg and floo_tb_common_pkg.
// -----------------------------------------------------------------------------
`include "uvm_macros.svh"

package floonoc_vip_pkg;

  import uvm_pkg::*;
  import floo_pkg::*;
  import floo_tb_common_pkg::*;

  `include "tb/vip/floonoc_flit_item.sv"  // path-qualified: tb/sequences/floonoc_flit_item.sv (old bench) shadows it on the incdir list until Task 3
  `include "floonoc_stim_checker.sv"
  `include "floonoc_port_driver.sv"
  `include "floonoc_port_monitor.sv"
  `include "floonoc_port_agent.sv"
  `include "floonoc_port_send_seq.sv"

endpackage : floonoc_vip_pkg
