// -----------------------------------------------------------------------------
// Top-level testbench: clock/reset generation, DUT (floo_router) instance,
// one floonoc_port_if per router port, SVA checker, config_db publication of the virtual
// interface, run_test(), waveform hook and a global watchdog.
// -----------------------------------------------------------------------------
`include "dut_config.svh"

module tb_top;

  import uvm_pkg::*;
  import floo_pkg::*;
  import floo_tb_common_pkg::*;
  import floo_tb_router_pkg::*;
  import floonoc_router_tb_pkg::*;

  // ---------------------------------------------------------------------------
  // Clock / reset
  // ---------------------------------------------------------------------------
  logic clk = 1'b0;
  // rst_n starts as X, not with a declaration initializer: an initializer is
  // applied before time 0 and raises no event (IEEE 1800 6.8), so the DUT's
  // async resets would never see a negedge and its flops would stay X until
  // the first clock edge. The X->0 transition at #1 is a negedge (9.4.2),
  // after time-0 process start-up and before the first posedge clk.
  logic rst_n;

  always #5ns clk = ~clk;   // 100 MHz

  initial begin
    #1ns rst_n = 1'b0;
    repeat (5) @(posedge clk);
    rst_n = 1'b1;
  end

  // ---------------------------------------------------------------------------
  // Interface + DUT
  // ---------------------------------------------------------------------------
  // One interface per router port; env.port_<dir> drives or observes each.
  floonoc_port_if pif [NumPorts] (.clk(clk), .rst_n(rst_n));

  // DUT ports are [port][virt_channel] (NumVirtChannels == 1).
  logic  [NumPorts-1:0][0:0] dut_valid_in, dut_ready_in;
  logic  [NumPorts-1:0][0:0] dut_valid_out, dut_ready_out;
  flit_t [NumPorts-1:0][0:0] dut_data_in, dut_data_out;

  // Flat copies for the protocol SVA (read-only).
  logic [NumPorts-1:0] sva_valid_in, sva_ready_in, sva_valid_out, sva_ready_out;

  // Output-arbiter view for the lock-stall cover (read-only hierarchical refs).
  logic [NumPorts-1:0][NumPorts-1:0] sva_arb_valid, sva_arb_ready;
  logic [NumPorts-1:0]               sva_arb_out_valid, sva_arb_out_ready, sva_arb_out_last;

  for (genvar p = 0; p < NumPorts; p++) begin : gen_arb_view
    assign sva_arb_valid[p]     = i_dut.merged_valid[p][0];
    assign sva_arb_ready[p]     = i_dut.merged_ready[p][0];
    assign sva_arb_out_valid[p] = i_dut.out_valid[p][0];
    assign sva_arb_out_ready[p] = i_dut.out_ready[p][0];
    assign sva_arb_out_last[p]  = i_dut.out_data[p][0].hdr.last;
  end

  for (genvar p = 0; p < NumPorts; p++) begin : gen_port
    assign dut_valid_in[p][0]  = pif[p].valid_in;
    assign dut_data_in[p][0]   = pif[p].data_in;
    assign dut_ready_out[p][0] = pif[p].ready_out;
    assign pif[p].ready_in     = dut_ready_in[p][0];
    assign pif[p].valid_out    = dut_valid_out[p][0];
    assign pif[p].data_out     = dut_data_out[p][0];
    assign sva_valid_in[p]     = pif[p].valid_in;
    assign sva_ready_in[p]     = pif[p].ready_in;
    assign sva_valid_out[p]    = pif[p].valid_out;
    assign sva_ready_out[p]    = pif[p].ready_out;
    // Time-0 set, no delay: runs before UVM's build phase. Path ends in
    // "<agent>.*" so only that agent's children see it.
    initial uvm_config_db#(virtual floonoc_port_if)::set(
        null, $sformatf("uvm_test_top.env.%s.*", port_agent_name(p)), "port_vif", pif[p]);
  end

  // ---------------------------------------------------------------------------
  // +eject_stub: a wire-level stand-in for a real NI on the Eject port, used
  // only by floonoc_rung6_passive_port_test (which makes env.port_eject
  // passive, so no UVM driver writes these pins). Sends two flits in through
  // Eject back to back, holding valid/data until ready, and is an
  // always-ready sink of the Eject output.
  // Valid deliberately stays high across the two flits (only data changes):
  // under --timing in Verilator 5.052 a MODULE-scope process mis-orders two
  // NBAs to one variable from different source sites across a loop back-edge
  // (they commit in source order, so deassert-then-reassert leaves valid low).
  // Do not "simplify" this back to a per-flit deassert.
  // ---------------------------------------------------------------------------
  localparam int unsigned EjectP = 32'(Eject);

  initial begin : eject_stub
    floonoc_router_flit_item it;
    int unsigned dx [2];
    if ($test$plusargs("eject_stub")) begin
      string tn;
      if (!$value$plusargs("UVM_TESTNAME=%s", tn) || tn != "floonoc_rung6_passive_port_test") begin
        $fatal(1, "+eject_stub drives the Eject pins and is only valid with +UVM_TESTNAME=floonoc_rung6_passive_port_test (got '%s')", tn);
      end
      dx[0] = 2;
      dx[1] = 0;
      pif[EjectP].valid_in  = 1'b0;
      pif[EjectP].data_in   = '0;
      pif[EjectP].ready_out = 1'b1;
      wait (rst_n === 1'b1);
      @(posedge clk);
      foreach (dx[i]) begin
        it = new($sformatf("stub_%0d", i));
        it.src_port = EjectP;
        it.dst_x    = x_bits_t'(dx[i]);
        it.dst_y    = 1;
        it.payload  = payload_t'(64'h5700_0000_0000_0000 + 64'(i));
        it.fill_wire();
        pif[EjectP].valid_in <= 1'b1;
        pif[EjectP].data_in  <= it.as_flit();
        do @(posedge clk); while (!(pif[EjectP].valid_in === 1'b1 && pif[EjectP].ready_in === 1'b1));
      end
      pif[EjectP].valid_in <= 1'b0;
    end
  end

  localparam xy_id_t RouterId = '{
    x:       x_bits_t'(RouterX),
    y:       y_bits_t'(RouterY),
    port_id: '0
  };

  floo_router #(
    .NumRoutes       ( NumPorts     ),
    .NumVirtChannels ( 1            ),
    .NumPhysChannels ( 1            ),
    .flit_t          ( flit_t       ),
    .hdr_t           ( hdr_t        ),
    .InFifoDepth     ( InFifoDepth  ),
    .OutFifoDepth    ( OutFifoDepth ),
    .RouteAlgo       ( XYRouting    ),
    .IdWidth         ( $bits(xy_id_t) ),
    .id_t            ( xy_id_t      )
  ) i_dut (
    .clk_i          ( clk           ),
    .rst_ni         ( rst_n         ),
    .test_enable_i  ( 1'b0          ),
    .xy_id_i        ( RouterId      ),
    .id_route_map_i ( '0            ),  // unused for XYRouting
    .valid_i        ( dut_valid_in  ),
    .ready_o        ( dut_ready_in  ),
    .data_i         ( dut_data_in   ),
    .credit_o       (               ),  // VcNaive: constant, unused
    .valid_o        ( dut_valid_out ),
    .ready_i        ( dut_ready_out ),
    .data_o         ( dut_data_out  ),
    .credit_i       ( '0            ),
    .offload_req_o  (               ),  // collectives disabled
    .offload_rsp_i  ( '0            )
  );

  // ---------------------------------------------------------------------------
  // Protocol assertions
  // ---------------------------------------------------------------------------
  floonoc_router_sva i_sva (
    .clk       ( clk           ),
    .rst_n     ( rst_n         ),
    .valid_in  ( sva_valid_in ),
    .ready_in  ( sva_ready_in ),
    .valid_out ( sva_valid_out ),
    .ready_out ( sva_ready_out ),
    .arb_valid ( sva_arb_valid ),
    .arb_ready ( sva_arb_ready ),
    .arb_out_valid ( sva_arb_out_valid ),
    .arb_out_ready ( sva_arb_out_ready ),
    .arb_out_last  ( sva_arb_out_last )
  );

  // Copy of the SVA lock-stall counter, read by the ladder rungs through
  // config_db (floonoc_sva_probe, floonoc_router_packet_tests.sv). A plain
  // object, not a signal: the test reads it at check_phase.
  // Sampled at negedge, not posedge: the counter is updated on posedge, so a
  // posedge copy would read the value from one cycle earlier. At negedge the
  // copy already includes every posedge update so far.
  floonoc_sva_probe sva_probe = new();
  always @(negedge clk) sva_probe.lock_stall_cycles = i_sva.lock_stall_cycles;

  // ---------------------------------------------------------------------------
  // UVM entry
  // ---------------------------------------------------------------------------
  initial begin
    uvm_config_db#(virtual floonoc_port_if)::set(null, "uvm_test_top.env.vsqr", "clk_vif", pif[0]);
    uvm_config_db#(floonoc_sva_probe)::set(null, "*", "sva_probe", sva_probe);
    run_test();
  end

  // ---------------------------------------------------------------------------
  // Waves: enable at runtime with +trace. The container format (FST or VCD)
  // is fixed at compile time (--trace-fst / --trace-vcd, see run_verilator.sh);
  // +tracefile=<path> selects the output file (default waves/tb_top.fst).
  // ---------------------------------------------------------------------------
  initial begin
    string tracefile;
    if ($test$plusargs("trace")) begin
      if (!$value$plusargs("tracefile=%s", tracefile)) begin
        tracefile = "waves/tb_top.fst";
      end
      $dumpfile(tracefile);
      $dumpvars(0, tb_top);
    end
  end

  // ---------------------------------------------------------------------------
  // Last-resort watchdog (UVM-level drain watchdog reports first)
  // ---------------------------------------------------------------------------
  initial begin
    #1ms;
    $display("[tb_top] FATAL: global watchdog expired");
    $fatal(1);
  end

endmodule : tb_top
