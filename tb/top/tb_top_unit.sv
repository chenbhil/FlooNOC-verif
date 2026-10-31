// -----------------------------------------------------------------------------
// Unit-ladder top: no DUT. Three port interfaces exist only so rung 6 can
// check per-port virtual-interface lookup from a generate loop.
// -----------------------------------------------------------------------------
module tb_top_unit;

  import uvm_pkg::*;
  import floo_tb_common_pkg::*;
  import floonoc_unit_tb_pkg::*;

  logic clk   = 1'b0;
  logic rst_n = 1'b1;

  floonoc_port_if pif [3] (.clk(clk), .rst_n(rst_n));

  for (genvar p = 0; p < 3; p++) begin : gen_probe
    initial uvm_config_db#(virtual floonoc_port_if)::set(
        null, $sformatf("uvm_test_top.probe_%0d", p), "port_vif", pif[p]);
  end

  initial run_test();

endmodule : tb_top_unit
