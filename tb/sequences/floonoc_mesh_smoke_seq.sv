// -----------------------------------------------------------------------------
// Mesh smoke sequence — a VIRTUAL sequence (run on floonoc_mesh_vsequencer).
//
// Each flit is sent as a one-item floonoc_port_send_seq on the sequencer of
// its own src_router, and each send blocks until the driver has seen the
// input handshake — so the stimulus is exactly as serial, and in exactly the
// same order, as when one driver served every router. NM1/NM2 index accepted
// flits, so that serial order is what keeps their injection points valid.
//
// Directed phase A: every physical inter-router link, in both directions,
//   as a 1-hop case (inject at r's Eject, destination is r's neighbor).
// Directed phase B: both mesh diagonals, both directions each — guarantees
//   at least one full-diameter (MeshDiameter-hop) case, and on a 2-D mesh
//   exercises both X-then-Y turn senses (on a 1-D mesh there are no turns,
//   and the two diagonals coincide).
// Directed phase C: three flits on one repeated (src,dst) pair, so the
//   per-pair ordering check has two entries to order by construction rather
//   than by whatever the random phase happens to draw.
// Random phase: constrained-random legal flits (src != dst).
//
// Multi-flit: with max_pkt_len > 1 (+max_pkt_len=N, via floonoc_mesh_env_cfg)
// EVERY send above (directed and random) becomes one floonoc_packet_seq of
// 1..N flits (length drawn uniformly, after the item's own randomize), the
// body flits repeating the head's header; pkt_gap_pct is the per-body-flit
// probability of an idle gap. n_sent still counts PACKETS (expected_sends());
// n_flits counts flits (= n_sent in the default single-flit mode) and is what
// the test's matched-count check uses. With max_pkt_len == 1 the code path,
// the random draws and the log are exactly the old ones.
//
// Generated from floo_tb_mesh_pkg's topology helpers rather than from
// a literal table, so a larger mesh needs no change here. The illegal
// src == dst case is deliberately NOT tested: c_legal_route makes it
// unconstructible, and Phase 1's RTL-level smoke check already confirmed the
// DUT's own NoLoopback assertion fires for it.
// -----------------------------------------------------------------------------
class floonoc_mesh_smoke_seq extends uvm_sequence;

  `uvm_object_utils(floonoc_mesh_smoke_seq)
  `uvm_declare_p_sequencer(floonoc_mesh_vsequencer)

  // Enough draws that the (src, dst) cross sees repeated pairs, which is
  // what actually exercises the per-pair ordering check R6.
  int unsigned num_random = 15;

  // Phase A only (every link once): mesh ladder rung 4.
  bit links_only = 1'b0;

  // Packet stimulus (see header). Set by the test from floonoc_mesh_env_cfg.
  int unsigned max_pkt_len = 1;
  int unsigned pkt_gap_pct = 0;

  // Packets handed to a driver (= flits when max_pkt_len == 1); also the
  // directed payload signature index.
  int unsigned n_sent  = 0;
  // Flits handed to the drivers.
  int unsigned n_flits = 0;

  // What body() sends with the current knobs: NumLinks (phase A), then
  // 4 (two diagonals, both directions) + 3 (ordering burst) + num_random.
  // On a 1x1 mesh phases B and C send nothing.
  function int unsigned expected_sends();
    if (links_only) return NumLinks;
    return NumLinks + ((NumRouters > 1) ? 7 : 0) + num_random;
  endfunction

  function new(string name = "floonoc_mesh_smoke_seq");
    super.new(name);
  endfunction

  // Send one prepared item on its source router's sequencer, blocking until
  // the input handshake. A passive port has no sequencer (null).
  task send_item(floonoc_mesh_flit_item item);
    floonoc_port_send_seq s;
    floonoc_packet_seq    ps;
    int unsigned          len;
    if (p_sequencer.sqr[item.src_router] == null) begin
      `uvm_fatal("SEQ", $sformatf("router %0d is passive in this env; it cannot inject", item.src_router))
    end
    if (max_pkt_len > 1) begin
      len = $urandom_range(max_pkt_len, 1);
      ps  = floonoc_packet_seq::type_id::create($sformatf("pkt_%0d", n_sent));
      ps.proto   = item;
      ps.len     = len;
      ps.gap_pct = pkt_gap_pct;
      ps.start(p_sequencer.sqr[item.src_router], this);
      n_flits += len;
      return;
    end
    n_flits++;
    s = floonoc_port_send_seq::type_id::create($sformatf("send_%0d", n_sent));
    s.items.push_back(item);
    s.start(p_sequencer.sqr[item.src_router], this);
  endtask

  // One directed flit with a recognizable payload (0xFACE_....).
  task send_directed(int unsigned src, int unsigned dst, string why);
    floonoc_mesh_flit_item item;
    item = floonoc_mesh_flit_item::type_id::create($sformatf("directed_%0d", n_sent));
    item.src_router = src;
    item.dst_router = dst;
    item.payload    = payload_t'(64'hFACE_0000_0000_0000 + 64'(n_sent));
    send_item(item);
    `uvm_info("SEQ", $sformatf("directed[%0s]: %s", why, item.convert2string()), UVM_MEDIUM)
    n_sent++;
  endtask

  // Both directions of one pair, skipped if the pair degenerates. That only
  // happens on a 1x1 mesh: on a 1xN or Nx1 mesh the two diagonals are
  // distinct pairs that happen to be THE SAME pair as each other, so the
  // anti-diagonal re-sends the main one rather than degenerating (harmless,
  // and it is the only thing that gives R6 a depth-2 FIFO on a 1-D mesh).
  task send_pair(int unsigned a, int unsigned b, string why);
    if (a == b) begin
      `uvm_info("SEQ", $sformatf("skipping degenerate %0s pair R%0d", why, a), UVM_MEDIUM)
      return;
    end
    send_directed(a, b, why);
    send_directed(b, a, why);
  endtask

  virtual task body();
    floonoc_mesh_flit_item item;

    // --- Directed phase A: every physical link, both directions ------------
    // Injecting at r for destination neighbor_idx(r, dir) routes out of r's
    // `dir` port and ejects at the neighbor, so the r -> neighbor half of
    // that link is exercised. The (neighbor, opposite_dir) iteration covers
    // the other half.
    for (int unsigned r = 0; r < NumRouters; r++) begin
      for (int unsigned d = 0; d < 4; d++) begin
        // Explicitly qualified: the direction enum lives in floo_pkg, and
        // floo_tb_mesh_pkg imports it without re-exporting, so the
        // type name is not visible here through that package alone.
        floo_pkg::route_direction_e dir = floo_pkg::route_direction_e'(d);
        if (!has_neighbor(r, dir)) continue;
        send_directed(r, neighbor_idx(r, dir),
                      $sformatf("link R%0d.%0s", r, dir_name(d)));
      end
    end

    if (links_only) return;

    // --- Directed phase B: both diagonals, both directions -----------------
    send_pair(router_idx(0, 0), router_idx(MeshX-1, MeshY-1), "diag-main");
    send_pair(router_idx(MeshX-1, 0), router_idx(0, MeshY-1), "diag-anti");

    // --- Directed phase C: a same-pair burst, for the ordering check -------
    // R6 (per-pair delivery order) can only fail if some (src,dst) FIFO ever
    // holds two entries at once. Phases A and B use exclusively DISTINCT
    // pairs, and the sequence is serial, so on their own they leave R6 with
    // nothing to order — a checker that cannot fail. The random phase does
    // produce repeated pairs, but by probability and seed, not by
    // construction. This burst makes R6 non-vacuous at every seed and every
    // mesh shape: three flits, same source, same destination, back to back,
    // with distinct payloads (ordering is detected via the payload compare,
    // since flits carry no sequence number).
    if (router_idx(0, 0) != router_idx(MeshX-1, MeshY-1)) begin
      for (int unsigned k = 0; k < 3; k++) begin
        send_directed(router_idx(0, 0), router_idx(MeshX-1, MeshY-1), "order-burst");
      end
    end else begin
      `uvm_info("SEQ", "1x1 mesh: no legal pair, ordering burst skipped", UVM_MEDIUM)
    end

    // --- Random phase: constrained-random legal traffic --------------------
    repeat (num_random) begin
      item = floonoc_mesh_flit_item::type_id::create("rand_item");
      // Randomized BEFORE start_item, and fatal on failure. A failed solve
      // leaves the item at its defaults, src_router == dst_router == 0 —
      // the one combination c_legal_route exists to forbid. Driving it
      // trips the DUT's own NoLoopback assertion and the flit is never
      // ejected, so a one-line solver failure would surface as a watchdog
      // timeout behind a cascade of "never delivered". c_legal_route is two
      // range bounds and one inequality; the only way it becomes
      // unsatisfiable is a degenerate (1x1) mesh, which is a config error,
      // not something to limp past.
      if (item.randomize() == 0) begin
        `uvm_fatal("SEQ", $sformatf(
          "randomize() failed on a %0d-router mesh — c_legal_route is unsatisfiable (1x1 mesh?)",
          NumRouters))
      end
      send_item(item);
      `uvm_info("SEQ", {"random:   ", item.convert2string()}, UVM_MEDIUM)
      n_sent++;
    end
  endtask

endclass : floonoc_mesh_smoke_seq
