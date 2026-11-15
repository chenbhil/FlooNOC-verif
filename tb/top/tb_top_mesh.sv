// -----------------------------------------------------------------------------
// Top-level testbench: clock/reset generation, the DUT instance (MeshX x MeshY
// mesh of floo_router, 2x2 by default), one floonoc_port_if per router Eject port plus a read-only
// all-routers tap (floonoc_mesh_if), config_db publication, run_test() and a global watchdog.
//
// Independent top-level: never compiled together with tb_top.sv (the
// single-router bench); see TB_SOURCES vs TB_MESH_SOURCES in
// scripts/run_verilator.sh. Both benches use the shared VIP
// (floonoc_vip_pkg) on their own build of floo_tb_common_pkg.
//
// Wiring: every router uses the same 5-port floo_router as the single-router
// bench (NumRoutes=NumInput=NumOutput=5, ports [North,East,South,West,Eject]
// per floo_pkg.sv). Only the Eject port is TB-facing; North/East/South/West
// are either wired to the adjacent router's opposite port, or tied off at a
// mesh boundary. The tie-off convention (unconnected input: valid/data='0;
// unconnected output: ready/credit='0) matches floogen's own generated
// mesh router template (floo_axi_router.sv.mako) so hand-wired and
// floogen-generated meshes agree on boundary behavior.
//
// The mesh RTL itself lives in tb/top/floonoc_mesh_dut.sv; this file is the
// TB shell: clock/reset, the port interfaces (pif[]) and the read-only mesh
// tap (rif), config_db publication, run_test(),
// waves hook and the last-resort watchdog. It is a new, independent
// top-level — nothing here touches tb_top.sv or anything it depends on.
// -----------------------------------------------------------------------------

module tb_top_mesh;

  import uvm_pkg::*;
  import floo_pkg::*;
  import floo_tb_common_pkg::*;
  import floo_tb_mesh_pkg::*;
  import floonoc_mesh_tb_pkg::*;
  // Never import the router bench's packages here: both benches build
  // floo_tb_common_pkg from their own config header and never share a compile.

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
  // Endpoint ports + mesh DUT
  //
  // One floonoc_port_if per router Eject port (pif[r]); endpoint agent
  // env.ep_<r> drives or observes exactly one. floonoc_mesh_if (rif) stays as
  // a READ-ONLY all-routers tap (SVA, hotspot monitor, virtual sequencer clock
  // waits): every field is a continuous assign from the nets below. The mesh
  // RTL lives in tb/top/floonoc_mesh_dut.sv so it can be linted with no TB.
  // ---------------------------------------------------------------------------
  floonoc_mesh_if rif (.clk(clk), .rst_n(rst_n));
  floonoc_port_if pif [NumRouters] (.clk(clk), .rst_n(rst_n));

  logic  [NumRouters-1:0] mesh_valid_in, mesh_ready_in, mesh_valid_out, mesh_ready_out;
  flit_t [NumRouters-1:0] mesh_data_in, mesh_data_out;

  for (genvar r = 0; r < NumRouters; r++) begin : gen_ep
    assign mesh_valid_in[r]  = pif[r].valid_in;
    assign mesh_data_in[r]   = pif[r].data_in;
    assign mesh_ready_out[r] = pif[r].ready_out;
    assign pif[r].ready_in   = mesh_ready_in[r];
    assign pif[r].valid_out  = mesh_valid_out[r];
    assign pif[r].data_out   = mesh_data_out[r];
    // Time-0 initial, no delay before the set: it runs before UVM's build
    // phase. Exact "ep_<r>.*" path: "ep_1*" would also match ep_10..ep_19.
    initial uvm_config_db#(virtual floonoc_port_if)::set(
        null, $sformatf("uvm_test_top.env.ep_%0d.*", r), "port_vif", pif[r]);
  end

  // ---------------------------------------------------------------------------
  // +ep0_stub: a wire-level stand-in for a real NI on router 0's Eject port,
  // only for floonoc_mesh_passive_test (which makes env.ep_0 passive, so no
  // UVM driver writes these pins). Sends one flit from R0 to every other
  // router back to back, holding valid/data until ready, and is an always-
  // ready sink. valid_in is set once per flit at the top of the loop and
  // cleared once after it: the same shape as tb_top's eject stub, which stays
  // clear of KI-11 (two NBAs to one variable across a loop back-edge).
  // ---------------------------------------------------------------------------
  initial begin : ep0_stub
    floonoc_mesh_flit_item it;
    if ($test$plusargs("ep0_stub")) begin
      string tn;
      if (!$value$plusargs("UVM_TESTNAME=%s", tn) || tn != "floonoc_mesh_passive_test") begin
        $fatal(1, "+ep0_stub drives router 0's Eject pins and is only valid with +UVM_TESTNAME=floonoc_mesh_passive_test (got '%s')", tn);
      end
      pif[0].valid_in  = 1'b0;
      pif[0].data_in   = '0;
      pif[0].ready_out = 1'b1;
      wait (rst_n === 1'b1);
      @(posedge clk);
      for (int unsigned d = 1; d < NumRouters; d++) begin
        it = new($sformatf("stub_%0d", d));
        it.src_router = 0;
        it.dst_router = d;
        it.payload    = payload_t'(64'h5700_0000_0000_0000 + 64'(d));
        it.prepare();
        pif[0].valid_in <= 1'b1;
        pif[0].data_in  <= it.as_flit();
        do @(posedge clk); while (!(pif[0].valid_in === 1'b1 && pif[0].ready_in === 1'b1));
      end
      pif[0].valid_in <= 1'b0;
    end
  end

  floonoc_mesh_dut i_mesh (
    .clk_i   ( clk            ),
    .rst_ni  ( rst_n          ),
    .valid_i ( mesh_valid_in  ),
    .ready_o ( mesh_ready_in  ),
    .data_i  ( mesh_data_in   ),
    .valid_o ( mesh_valid_out ),
    .ready_i ( mesh_ready_out ),
    .data_o  ( mesh_data_out  )
  );

  assign rif.valid_in  = mesh_valid_in;
  assign rif.ready_in  = mesh_ready_in;
  assign rif.data_in   = mesh_data_in;
  assign rif.valid_out = mesh_valid_out;
  assign rif.ready_out = mesh_ready_out;
  assign rif.data_out  = mesh_data_out;

  // ---------------------------------------------------------------------------
  // Inter-router link observation (read-only, for the per-hop path check)
  //
  // Hierarchical references into our own wrapper's internal per-router
  // arrays; nothing is driven back into i_mesh. See floonoc_mesh_link_if.
  // ---------------------------------------------------------------------------
  floonoc_mesh_link_if lif (.clk(clk), .rst_n(rst_n));

  for (genvar r = 0; r < NumRouters; r++) begin : gen_link_obs
    for (genvar d = 0; d < 4; d++) begin : gen_dir
      assign lif.valid[r][d] = i_mesh.dut_valid_out[r][d][0];
      assign lif.ready[r][d] = i_mesh.dut_ready_out[r][d][0];
      assign lif.data[r][d]  = i_mesh.dut_data_out[r][d][0];
    end
  end

  // ---------------------------------------------------------------------------
  // Protocol assertions (per-router Eject ports)
  //
  // One instance covers the whole mesh: floonoc_mesh_router_sva generates the
  // single-router bench's property set once per router index. Only Eject
  // ports are reachable from here — the inter-router handshakes are internal
  // to floonoc_mesh_dut — and only Eject ports carry a TB-side obligation
  // anyway; see that module's header.
  // ---------------------------------------------------------------------------
  floonoc_mesh_router_sva i_sva (
    .clk       ( clk           ),
    .rst_n     ( rst_n         ),
    .valid_in  ( rif.valid_in  ),
    .ready_in  ( rif.ready_in  ),
    .valid_out ( rif.valid_out ),
    .ready_out ( rif.ready_out ),
    .data_in   ( rif.data_in   ),
    .data_out  ( rif.data_out  ),
    .lk_valid  ( lif.valid     ),
    .lk_ready  ( lif.ready     ),
    .lk_data   ( lif.data      )
  );

  // ---------------------------------------------------------------------------
  // UVM entry
  //
  // (The Phase-1 hand-rolled directed smoke check that used to live here was
  // temporary scaffolding for the RTL wiring checkpoint, never a regression
  // test. Its job is fully subsumed by the directed phase of
  // floonoc_mesh_smoke_seq, which exercises every link in both directions and
  // both mesh diagonals, with a scoreboard behind it.)
  // ---------------------------------------------------------------------------
  initial begin
    uvm_config_db#(virtual floonoc_mesh_if)::set(null, "*", "mesh_vif", rif);
    uvm_config_db#(virtual floonoc_mesh_link_if)::set(null, "*", "link_vif", lif);
    run_test();
  end

  // ---------------------------------------------------------------------------
  // Waves: enable at runtime with +trace. The container format (FST or VCD)
  // is fixed at compile time (--trace-fst / --trace-vcd); +tracefile=<path>
  // selects the output file (default waves/tb_top_mesh.fst).
  // ---------------------------------------------------------------------------
  initial begin
    string tracefile;
    if ($test$plusargs("trace")) begin
      if (!$value$plusargs("tracefile=%s", tracefile)) begin
        tracefile = "waves/tb_top_mesh.fst";
      end
      $dumpfile(tracefile);
      $dumpvars(0, tb_top_mesh);
    end
  end

  // ---------------------------------------------------------------------------
  // Last-resort watchdog (UVM-level drain watchdog reports first)
  // ---------------------------------------------------------------------------
  initial begin
    #1ms;
    $display("[tb_top_mesh] FATAL: global watchdog expired");
    $fatal(1);
  end

endmodule : tb_top_mesh
