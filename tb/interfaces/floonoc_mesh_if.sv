// -----------------------------------------------------------------------------
// Read-only tap over the Eject ports of a mesh, for the whole mesh at once.
// North/East/South/West are inter-router links inside floonoc_mesh_dut (or
// tied off at a mesh boundary) and are never TB-facing, unlike the
// single-router bench where all 5 ports face the TB. Only the Eject port of
// each router is an external endpoint.
//
// Signals are indexed by router number (row-major, see
// floo_tb_mesh_pkg::router_idx). Every signal is a continuous assign from the
// mesh wrapper in tb_top_mesh; nothing here is driven by the TB. The UVM port
// agents drive and observe each router's endpoint through their own
// floonoc_port_if (pif[r]), not through this tap.
// -----------------------------------------------------------------------------
interface floonoc_mesh_if
  import floo_tb_common_pkg::*;
  import floo_tb_mesh_pkg::*;
(
  input logic clk,
  input logic rst_n
);

  // Input side as seen at the mesh wrapper: valid/data from pif[r] (TB),
  // ready_in from the DUT. One entry per router's Eject port.
  logic  [NumRouters-1:0] valid_in;
  logic  [NumRouters-1:0] ready_in;   // driven by DUT
  flit_t [NumRouters-1:0] data_in;

  // Output side as seen at the mesh wrapper: valid/data from the DUT,
  // ready_out from pif[r] (TB). One entry per router's Eject port.
  logic  [NumRouters-1:0] valid_out;
  logic  [NumRouters-1:0] ready_out;  // driven by TB
  flit_t [NumRouters-1:0] data_out;

endinterface : floonoc_mesh_if
