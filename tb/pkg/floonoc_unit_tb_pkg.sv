// -----------------------------------------------------------------------------
// Unit ladder package. Compiles the shared VIP plus the router item subclass
// (included here directly, so this compile needs no router env or DUT).
// -----------------------------------------------------------------------------
`include "uvm_macros.svh"

package floonoc_unit_tb_pkg;

  import uvm_pkg::*;
  import floo_pkg::*;
  import floo_tb_common_pkg::*;
  import floo_tb_router_pkg::*;
  import floonoc_vip_pkg::*;

  `include "floonoc_router_flit_item.sv"
  `include "floonoc_unit_tests.sv"

endpackage : floonoc_unit_tb_pkg
