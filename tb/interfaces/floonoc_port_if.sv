// -----------------------------------------------------------------------------
// One router port seen from the endpoint (TB driver, or a real NI). No port or
// router index: an agent bound to this interface does not know where in the
// design it sits, which is what makes it reusable across benches.
// -----------------------------------------------------------------------------
interface floonoc_port_if
  import floo_tb_common_pkg::*;
(
  input logic clk,
  input logic rst_n
);

  // Into the router: endpoint drives valid/data, router drives ready.
  logic  valid_in;
  logic  ready_in;
  flit_t data_in;

  // Out of the router: router drives valid/data, endpoint drives ready.
  logic  valid_out;
  logic  ready_out;
  flit_t data_out;

endinterface : floonoc_port_if
