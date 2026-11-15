// -----------------------------------------------------------------------------
// Interface-level protocol assertions for the FlooNoC mesh bench: the same
// property set as the single-router bench's floonoc_router_sva, applied to
// every router's Eject port instead of to one router's five ports.
//
// Every property is traceable to an upstream contract:
//  - A_IN_VALID_STABLE / A_OUT_VALID_STABLE mirror the DUT's own
//    StableValidIn/StableValidOut assertions (hw/floo_router.sv:494-512
//    @ v0.8.4): once valid is asserted it must remain asserted until the
//    transfer completes (VcNaive configuration).
//  - A_OUT_QUIET_IN_RESET: all output/input buffering resets empty
//    (common_cells stream_fifo/fifo_v3 reset behavior), so no output valid
//    may be asserted while reset is active. See docs/assumptions.md A3.
//
// Multi-flit cover C_BLOCKED_BY_OPEN_PACKET (per router, per input): an input
// presents valid && !ready while the router OUTPUT it requests is in the middle
// of a packet that belongs to a different source (a non-last flit went out and
// its last has not yet), i.e. the wormhole lock is visibly holding that output
// against a requester. Built only from observed handshakes (no router
// internals): the router's five input and output ports are rebuilt from the
// Eject taps plus the read-only link taps (an input from direction d is the
// neighbor's output toward the opposite direction, as in the hotspot monitor);
// the output a flit requests is the XY model's decision on its own dst_id
// (floo_tb_common_pkg::xy_out_port); "another packet" is a different src_id
// than the one that opened the output (one source never has two packets open).
// It is a cover, not an assert. What it really witnesses: a requester's input
// is HELD (valid, not accepted: its input FIFO is full, or it is waiting
// behind the lock) while another source's packet owns the output it asks for.
// It is therefore a FIFO-depth-dependent witness: with the input FIFO depth
// of 2 that rung 11 uses, the requester's FIFO fills within two cycles of the
// lock being held, so the count rises during an idle gap inside the owner's
// packet. A deeper input FIFO can absorb the wait and the cover stays at 0
// with the lock working correctly. It reads 0 in single-flit runs.
// Its hit count (c_blk_hits, per router and input) is printed by a `final`
// block as "[SVA] C_BLOCKED_BY_OPEN_PACKET ... hits=N", only when N > 0, so
// default logs are unchanged; scripts/run_ladder.sh requires hits > 0 for
// rung 11 (the contention rung), which is what makes that rung fail when the
// lock is never exercised.
// The ladder's hit check is defined only at MESH_IN_FIFO_DEPTH=2; at any other
// depth run_ladder.sh prints a skip line for it instead of stopping.
//
// Deliberately NOT asserted here:
//  - XYDirectionNotAllowed / NoLoopback. These are the DUT's OWN assertions
//    (hw/floo_router.sv:515, :537). They elaborate inside every router
//    instance and run under Verilator's --assert, so re-implementing them at
//    TB level would add no coverage — and could not be written at TB level
//    anyway, since they reference the router's internal route_mask.
//  - Inter-router link protocol. Both ends of every N/E/S/W link are DUT
//    ports, already covered by the DUT's own StableValidIn/Out. Only Eject
//    ports face the TB, and only those carry a TB-side obligation. They are
//    also not reachable from here: since the mesh RTL moved into
//    floonoc_mesh_dut, the inter-router handshakes are internal to that
//    module and no longer visible at tb_top_mesh. If they are ever wanted,
//    the answer is a `bind` inside floonoc_mesh_dut, not a hierarchical
//    reference into i_mesh.gen_routers[...].
//  - Output DATA stability under stall: upstream keeps its equivalent
//    StableDataIn assertion commented out, and the output arbiter may switch
//    payloads between competing inputs while valid is high.
//
// VACUITY OF A_IN_VALID_STABLE DEPENDS ON THE TEST. Its antecedent is
// `valid_in && !ready_in`, i.e. the DUT backpressuring the TB, witnessed by
// C_IN_BACKPRESSURE below.
//  - Smoke test (2x2, 30 flits): VACUOUS, C_IN_BACKPRESSURE reads 0. The mesh
//    holds NumRouters * NumPorts * (InFifoDepth + OutFifoDepth) = 80 flit
//    slots and the smoke stimulus is serial (one flit outstanding at a time),
//    so no Eject input FIFO can fill. Confirmed by experiment: with every
//    Eject output ready forced to 0, all flits were still accepted with
//    C_IN_BACKPRESSURE at 0.
//  - Hotspot test with +hs_fill (floonoc_mesh_hotspot_test): LIVE. Each
//    source sends enough flits to fill every buffer on its path to a stalled
//    target, so backpressure reaches the source's own Eject input and
//    C_IN_BACKPRESSURE is non-zero at every source router (measured, see
//    docs/compatibility.md). This is what makes the assertion do real work.
//
// C_IN_BACKPRESSURE is what keeps the vacuity VISIBLE per run instead of
// letting the assertion sit silently vacuous; do not delete the cover to make
// the assertion-coverage percentage look better.
// -----------------------------------------------------------------------------
module floonoc_mesh_router_sva
  import floo_tb_common_pkg::*;
  import floo_tb_mesh_pkg::*;
(
  input logic                   clk,
  input logic                   rst_n,
  input logic [NumRouters-1:0]  valid_in,
  input logic [NumRouters-1:0]  ready_in,
  input logic [NumRouters-1:0]  valid_out,
  input logic [NumRouters-1:0]  ready_out,
  // Eject data (for the multi-flit cover)
  input flit_t [NumRouters-1:0] data_in,
  input flit_t [NumRouters-1:0] data_out,
  // Read-only link taps, [router][direction] = that router's N/E/S/W OUTPUT
  // (floonoc_mesh_link_if)
  input logic  [NumRouters-1:0][3:0] lk_valid,
  input logic  [NumRouters-1:0][3:0] lk_ready,
  input flit_t [NumRouters-1:0][3:0] lk_data
);

  for (genvar r = 0; r < NumRouters; r++) begin : gen_router_sva

    // TB-side obligation: our driver must hold valid until the DUT accepts.
    A_IN_VALID_STABLE : assert property (@(posedge clk) disable iff (!rst_n)
      valid_in[r] && !ready_in[r] |=> valid_in[r])
      else $error("[SVA] router %0d Eject-in: valid_in dropped before handshake", r);

    // DUT-side guarantee: output valid held until we accept.
    A_OUT_VALID_STABLE : assert property (@(posedge clk) disable iff (!rst_n)
      valid_out[r] && !ready_out[r] |=> valid_out[r])
      else $error("[SVA] router %0d Eject-out: valid_out dropped before handshake", r);

    // DUT-side guarantee: outputs quiescent while in reset.
    A_OUT_QUIET_IN_RESET : assert property (@(posedge clk)
      !rst_n |-> !valid_out[r])
      else $error("[SVA] router %0d Eject-out: valid_out asserted during reset", r);

    // Handshake covers (also serve as sanity that traffic really flowed at
    // every router — a mesh-specific value the single-router bench cannot
    // have: these prove every router both injected and ejected).
    C_IN_HANDSHAKE  : cover property (@(posedge clk) disable iff (!rst_n)
      valid_in[r] && ready_in[r]);
    C_OUT_HANDSHAKE : cover property (@(posedge clk) disable iff (!rst_n)
      valid_out[r] && ready_out[r]);

    // The two backpressure covers are deliberately the exact ANTECEDENTS of
    // A_OUT_VALID_STABLE and A_IN_VALID_STABLE. An implication whose
    // antecedent never holds passes vacuously and proves nothing, so these
    // are the standing evidence that those two assertions are actually
    // being evaluated rather than silently skipped. If either reads zero,
    // the corresponding assertion is dead weight in that run — treat it as
    // a stimulus gap, not as a pass. (C_IN_BACKPRESSURE is an addition over
    // the single-router bench's property set, which covers only the output
    // side and therefore has no such evidence for its A_IN_VALID_STABLE.)
    C_OUT_BACKPRESSURE : cover property (@(posedge clk) disable iff (!rst_n)
      valid_out[r] && !ready_out[r]);
    C_IN_BACKPRESSURE  : cover property (@(posedge clk) disable iff (!rst_n)
      valid_in[r] && !ready_in[r]);

    // --- rebuilt router ports, index = floo_pkg direction (N,E,S,W,Eject) ---
    logic  [4:0] p_in_v, p_in_rdy, p_out_v, p_out_rdy, p_out_mid;
    flit_t [4:0] p_in_f, p_out_f;
    logic  [4:0][2:0] p_req;
    xy_id_t [4:0] p_out_src;

    for (genvar d = 0; d < 4; d++) begin : gen_port
      if (has_neighbor(r, floo_pkg::route_direction_e'(d))) begin : gen_nbr
        localparam int unsigned Nbr = neighbor_idx(r, floo_pkg::route_direction_e'(d));
        localparam int unsigned Opp = 32'(opposite_dir(floo_pkg::route_direction_e'(d)));
        assign p_in_v[d]   = lk_valid[Nbr][Opp];
        assign p_in_rdy[d] = lk_ready[Nbr][Opp];
        assign p_in_f[d]   = lk_data[Nbr][Opp];
      end else begin : gen_edge
        assign p_in_v[d]   = 1'b0;
        assign p_in_rdy[d] = 1'b0;
        assign p_in_f[d]   = '0;
      end
      assign p_out_v[d]   = lk_valid[r][d];
      assign p_out_rdy[d] = lk_ready[r][d];
      assign p_out_f[d]   = lk_data[r][d];
    end
    assign p_in_v[4]    = valid_in[r];
    assign p_in_rdy[4]  = ready_in[r];
    assign p_in_f[4]    = data_in[r];
    assign p_out_v[4]   = valid_out[r];
    assign p_out_rdy[4] = ready_out[r];
    assign p_out_f[4]   = data_out[r];

    for (genvar p = 0; p < 5; p++) begin : gen_pkt
      assign p_req[p] = 3'(xy_out_port(router_x(r), router_y(r), p_in_f[p].hdr.dst_id));

      // Output p is mid-packet from its first non-last handshake until its last.
      always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
          p_out_mid[p] <= 1'b0;
          p_out_src[p] <= '0;
        end else if (p_out_v[p] && p_out_rdy[p]) begin
          p_out_mid[p] <= !p_out_f[p].hdr.last;
          p_out_src[p] <= p_out_f[p].hdr.src_id;
        end
      end

      C_BLOCKED_BY_OPEN_PACKET : cover property (@(posedge clk) disable iff (!rst_n)
        p_in_v[p] && !p_in_rdy[p] && p_out_mid[p_req[p]] &&
        (p_out_src[p_req[p]] != p_in_f[p].hdr.src_id));

      // Hit counter for the same condition as the cover above (sampled on the
      // same clock, reset like it). Printed only when non-zero, see the header.
      int unsigned c_blk_hits;
      always @(posedge clk) begin
        if (!rst_n) c_blk_hits <= 0;
        else if (p_in_v[p] && !p_in_rdy[p] && p_out_mid[p_req[p]] &&
                 (p_out_src[p_req[p]] != p_in_f[p].hdr.src_id)) c_blk_hits <= c_blk_hits + 1;
      end
      final begin
        if (c_blk_hits > 0)
          $display("[SVA] C_BLOCKED_BY_OPEN_PACKET router=%0d input=%0d hits=%0d", r, p, c_blk_hits);
      end
    end

  end

endmodule : floonoc_mesh_router_sva
