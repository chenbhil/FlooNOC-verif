// -----------------------------------------------------------------------------
// UVM package for the FlooNoC single-router bench, built on the shared VIP
// (floonoc_vip_pkg). Compilation-order-safe: included in dependency order.
// -----------------------------------------------------------------------------
`include "uvm_macros.svh"

package floonoc_router_tb_pkg;

  import uvm_pkg::*;
  import floo_pkg::*;
  import floo_tb_common_pkg::*;
  import floo_tb_router_pkg::*;
  import floonoc_vip_pkg::*;

  `include "floonoc_router_flit_item.sv"
  `include "floonoc_router_vsequencer.sv"
  `include "floonoc_smoke_seq.sv"
  `include "floonoc_scoreboard.sv"
  `include "floonoc_cov.sv"
  `include "floonoc_pkt_cov.sv"
  `include "floonoc_router_env_cfg.sv"
  `include "floonoc_router_env.sv"
  `include "floonoc_smoke_test.sv"
  `include "floonoc_negative_tests.sv"
  `include "floonoc_trace_test.sv"
  `include "floonoc_router_ladder_tests.sv"
  `include "floonoc_router_packet_tests.sv"
  `include "floonoc_negative_tests_packets.sv"

endpackage : floonoc_router_tb_pkg
