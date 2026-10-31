// -----------------------------------------------------------------------------
// Unit-ladder top: no DUT. Three port interfaces exist only so rung 6 can
// check per-port virtual-interface lookup from a generate loop.
// -----------------------------------------------------------------------------
module tb_top_unit;

  import uvm_pkg::*;
  import floo_tb_common_pkg::*;
  import floonoc_unit_tb_pkg::*;

  logic clk   = 1'b0;
  logic rst_n = 1'b0;

  always #5 clk = ~clk;
  initial begin
    repeat (4) @(posedge clk);
    rst_n <= 1'b1;
  end

  floonoc_port_if pif [3] (.clk(clk), .rst_n(rst_n));

  for (genvar p = 0; p < 3; p++) begin : gen_probe
    initial uvm_config_db#(virtual floonoc_port_if)::set(
        null, $sformatf("uvm_test_top.probe_%0d", p), "port_vif", pif[p]);
  end

  // Loopback port for rung 7: a responder in place of the router. Input side:
  // ready_in is random, with multi-cycle stalls. Output side: every accepted
  // flit is queued and presented on valid_out/data_out; a presented flit is
  // held stable until ready_out (driven by the agent's driver) takes it.
  floonoc_port_if loop_if (.clk(clk), .rst_n(rst_n));

  initial uvm_config_db#(virtual floonoc_port_if)::set(
      null, "uvm_test_top.lb_agt.*", "port_vif", loop_if);

  flit_t lb_q[$];
  int    lb_stall;

  always @(posedge clk) begin
    if (!rst_n) begin
      lb_q.delete();
      lb_stall         <= 0;
      loop_if.ready_in <= 1'b0;
      loop_if.valid_out <= 1'b0;
      loop_if.data_out  <= '0;
    end else begin
      // input handshake completes on this edge (pre-edge values)
      if (loop_if.valid_in === 1'b1 && loop_if.ready_in === 1'b1) lb_q.push_back(loop_if.data_in);
      // next ready_in: stall 1..4 cycles with 25% chance per free cycle
      if (lb_stall > 0) begin
        lb_stall         <= lb_stall - 1;
        loop_if.ready_in <= 1'b0;
      end else if ($urandom_range(3) == 0) begin
        lb_stall         <= $urandom_range(3);
        loop_if.ready_in <= 1'b0;
      end else begin
        loop_if.ready_in <= 1'b1;
      end
      // output slot: free if idle or being taken on this edge
      if (loop_if.valid_out !== 1'b1 || loop_if.ready_out === 1'b1) begin
        if (lb_q.size() > 0) begin
          loop_if.valid_out <= 1'b1;
          loop_if.data_out  <= lb_q.pop_front();
        end else begin
          loop_if.valid_out <= 1'b0;
        end
      end
    end
  end

  initial run_test();

endmodule : tb_top_unit
