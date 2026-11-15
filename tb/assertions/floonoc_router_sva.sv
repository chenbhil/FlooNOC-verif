// -----------------------------------------------------------------------------
// Interface-level protocol assertions for the floo_router smoke bench.
//
// Every property is traceable to an upstream contract:
//  - A_IN_VALID_STABLE / A_OUT_VALID_STABLE mirror the DUT's own
//    StableValidIn/StableValidOut assertions (hw/floo_router.sv, lines
//    494-512 @ v0.8.4): once valid is asserted it must remain asserted
//    until the transfer completes (VcNaive configuration).
//  - A_OUT_QUIET_IN_RESET: all output/input buffering resets empty
//    (common_cells stream_fifo/fifo_v3 reset behavior), so no output
//    valid may be asserted while reset is active. See docs/assumptions.md A3.
//
// Deliberately NOT asserted (see docs/verification_plan.md deferred ideas):
//  - Output DATA stability under stall: upstream keeps its equivalent
//    StableDataIn assertion commented out, and the output arbiter may
//    switch payloads between competing inputs while valid is high.
// -----------------------------------------------------------------------------
module floonoc_router_sva
  import floo_tb_common_pkg::*;
(
  input logic                 clk,
  input logic                 rst_n,
  input logic [NumPorts-1:0]  valid_in,
  input logic [NumPorts-1:0]  ready_in,
  input logic [NumPorts-1:0]  valid_out,
  input logic [NumPorts-1:0]  ready_out,
  // Output-arbiter view, wired by tb_top from the DUT's own nets (read-only
  // hierarchical references, no vendor edit): per output o, the requests of
  // the crossbar (i_dut.merged_valid[o][0]) and their grants
  // (i_dut.merged_ready[o][0]), and the arbiter's output handshake into the
  // output FIFO (i_dut.out_valid/out_ready, i_dut.out_data[o][0].hdr.last).
  input logic [NumPorts-1:0][NumPorts-1:0] arb_valid,
  input logic [NumPorts-1:0][NumPorts-1:0] arb_ready,
  input logic [NumPorts-1:0]  arb_out_valid,
  input logic [NumPorts-1:0]  arb_out_ready,
  input logic [NumPorts-1:0]  arb_out_last
);

  logic [NumPorts-1:0]        lock_stall_vec;

  for (genvar p = 0; p < NumPorts; p++) begin : gen_port_sva

    // TB-side obligation: our driver must hold valid until the DUT accepts.
    A_IN_VALID_STABLE : assert property (@(posedge clk) disable iff (!rst_n)
      valid_in[p] && !ready_in[p] |=> valid_in[p])
      else $error("[SVA] input port %0d: valid_in dropped before handshake", p);

    // DUT-side guarantee: output valid held until we accept.
    A_OUT_VALID_STABLE : assert property (@(posedge clk) disable iff (!rst_n)
      valid_out[p] && !ready_out[p] |=> valid_out[p])
      else $error("[SVA] output port %0d: valid_out dropped before handshake", p);

    // DUT-side guarantee: outputs quiescent while in reset.
    A_OUT_QUIET_IN_RESET : assert property (@(posedge clk)
      !rst_n |-> !valid_out[p])
      else $error("[SVA] output port %0d: valid_out asserted during reset", p);

    // Handshake covers (also serve as sanity that traffic really flowed)
    C_IN_HANDSHAKE  : cover property (@(posedge clk) disable iff (!rst_n)
      valid_in[p] && ready_in[p]);
    C_OUT_HANDSHAKE : cover property (@(posedge clk) disable iff (!rst_n)
      valid_out[p] && ready_out[p]);
    C_OUT_BACKPRESSURE : cover property (@(posedge clk) disable iff (!rst_n)
      valid_out[p] && !ready_out[p]);

    // Wormhole lock witness (multi-flit packets). mid_q[p]: output p's
    // arbiter has passed a non-last flit of a packet and not yet its last;
    // owner_q[p] is the input that packet came from. While that holds, a
    // DIFFERENT input requesting p and not granted is the arbiter lock at
    // work (it cannot be plain single-flit contention: the owner is
    // mid-packet, possibly in an idle gap, and still keeps the output).
    logic                         mid_q;
    logic [NumPorts-1:0]          owner_q;   // one-hot input mask
    logic [NumPorts-1:0]          granted;
    assign granted = arb_valid[p] & arb_ready[p];
    always_ff @(posedge clk or negedge rst_n) begin
      if (!rst_n) begin
        mid_q   <= 1'b0;
        owner_q <= '0;
      end else if (arb_out_valid[p] && arb_out_ready[p]) begin
        mid_q <= !arb_out_last[p];
        if (!mid_q) owner_q <= granted;
      end
    end

    // Same condition as C_LOCK_STALL, as a wire, so the cover and the
    // counter below cannot drift apart.
    assign lock_stall_vec[p] = mid_q && ((arb_valid[p] & ~arb_ready[p] & ~owner_q) != '0);

    C_LOCK_STALL : cover property (@(posedge clk) disable iff (!rst_n)
      lock_stall_vec[p]);

  end

  // Checked witness of C_LOCK_STALL: counts port-cycles on which the cover
  // condition holds (sum over ports), outside reset. The rungs that must
  // exercise the lock read it through tb_top's floonoc_sva_probe and fail
  // when it is 0, so the cover cannot pass silently. Not printed by default:
  // the default log lines (and the trace gate) do not change.
  logic [31:0] lock_stall_cycles;
  always_ff @(posedge clk) begin
    if (!rst_n) lock_stall_cycles <= '0;
    else        lock_stall_cycles <= lock_stall_cycles + 32'($countones(lock_stall_vec));
  end

endmodule : floonoc_router_sva
