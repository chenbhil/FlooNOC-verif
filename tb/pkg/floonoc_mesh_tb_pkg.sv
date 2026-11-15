// -----------------------------------------------------------------------------
// UVM package of the FlooNoC mesh bench: the mesh stimulus item, mesh driver
// flavour, link/hotspot monitors, scoreboard, coverage, env, sequences and
// tests. The port agent, base item and stimulus checker come from the shared
// floonoc_vip_pkg (also used by the router bench).
//
// Never compiled together with the router bench (KI-6): both build
// floo_tb_common_pkg from their own config header.
// -----------------------------------------------------------------------------
`include "uvm_macros.svh"
`include "dut_config_mesh.svh"

package floonoc_mesh_tb_pkg;

  import uvm_pkg::*;
  import floo_tb_common_pkg::*;
  import floo_tb_mesh_pkg::*;
  import floonoc_vip_pkg::*;

  `include "floonoc_mesh_flit_item.sv"
  `include "floonoc_mesh_hop_item.sv"
  `include "floonoc_mesh_ready_ctrl.sv"
  `include "floonoc_mesh_port_driver.sv"
  `include "floonoc_mesh_link_monitor.sv"
  `include "floonoc_mesh_hotspot_monitor.sv"
  `include "floonoc_mesh_vsequencer.sv"
  `include "floonoc_mesh_smoke_seq.sv"
  `include "floonoc_mesh_hotspot_seq.sv"
  `include "floonoc_mesh_env_cfg.sv"
  `include "floonoc_mesh_scoreboard.sv"
  `include "floonoc_mesh_cov.sv"
  `include "floonoc_mesh_link_cov.sv"
  `include "floonoc_mesh_pkt_cov.sv"
  `include "floonoc_mesh_env.sv"
  `include "floonoc_mesh_smoke_test.sv"
  `include "floonoc_mesh_hotspot_test.sv"
  `include "floonoc_mesh_trace_test.sv"
  `include "floonoc_mesh_passive_test.sv"
  `include "floonoc_mesh_ladder_tests.sv"
  `include "floonoc_mesh_negative_tests.sv"

endpackage : floonoc_mesh_tb_pkg
