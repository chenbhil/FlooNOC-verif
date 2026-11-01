// -----------------------------------------------------------------------------
// Mesh scoreboard. Checks (traceability in docs/verification_plan.md):
//  R1 routing      — every flit is ejected at the router its own header
//                    names as the destination. Note what this is and is not:
//                    it compares two INDEPENDENT sources — the wire-decoded
//                    hdr.dst_id and the physical Eject port the monitor saw
//                    it on — so it catches a real DUT misroute. It is not a
//                    check of the XY routing MODEL: per D6 the eject router
//                    is the destination by definition, so router_of(hdr.dst_id)
//                    makes no prediction. The XY routing MODEL is checked
//                    separately, hop by hop, by RM8 below.
//  R2 payload      — payload and destination header arrive unmodified
//  R5 no loss/dup  — every accepted flit is delivered exactly once; any
//                    output flit without a pending expectation is an error
//  R6 ordering     — flits of the same (src router -> dst router) pair are
//                    delivered in acceptance order (per-pair FIFO)
//  RM8 XY path     — every router-to-router hop (valid && ready on a
//                    North/East/South/West output, observed by
//                    floonoc_mesh_link_monitor) leaves in the direction
//                    xy_out_port(router x, router y, hdr.dst_id) predicts.
//                    Stateless: no flit identity is needed. If every hop
//                    decision matches the model, the path equals exp_path()
//                    by induction; the final Eject decision is R1. Plus a
//                    completeness invariant at check_phase: total observed
//                    hops == sum of exp_hops() over accepted flits, which
//                    catches a hop the link monitor missed. TB-owned and
//                    independent of the DUT's own XYDirectionNotAllowed /
//                    NoLoopback assertions, so it still runs under
//                    -D ASSERTS_OFF (the xezim configuration).
//
// R6 on a mesh: two flits sharing (src, dst) take the SAME route, because
// dimension-order XY routing is deterministic and stateless. They therefore
// enter each intermediate router on the same input port and leave on the
// same output port, and every stage between them is a FIFO (input
// stream_fifo, output fifo). Nothing can reorder them relative to each
// other. Cross-pair order is deliberately NOT assumed — see
// docs/assumptions.md A4-M.
//
// The expectation side is fed by the endpoint MONITORS' in_ap (what the DUT
// accepted), so the scoreboard works on passive ports too. A driver-side
// encode bug cannot self-certify on an ACTIVE port: each active agent's
// floonoc_stim_checker compares the driver's intent with the wire (A8, NM6).
// Router indices are derived from the wire IDs (router_of, id_in_mesh),
// never read from item fields: every item here is a base floonoc_flit_item.
//
// Path correctness is checked via a SEPARATE read-only link interface
// (floonoc_mesh_link_if), not floonoc_mesh_if, which exposes only Eject
// endpoints. See RM8 above.
// -----------------------------------------------------------------------------

// Distinct suffixes from the single-router bench's _in/_out: these macros
// define GLOBAL class names (uvm_analysis_imp_mesh_in, ...), so unique names
// keep the two packages independent even if they ever met in one compile.
`uvm_analysis_imp_decl(_mesh_in)
`uvm_analysis_imp_decl(_mesh_out)
`uvm_analysis_imp_decl(_mesh_hop)

// Accept-to-deliver latency accumulator (cycles), one per group.
class floonoc_mesh_lat_stat;
  int unsigned n;
  int unsigned min_c = 32'hFFFF_FFFF;
  int unsigned max_c;
  longint unsigned sum;
  function void add(int unsigned c);
    n++;
    sum += 64'(c);
    if (c < min_c) min_c = c;
    if (c > max_c) max_c = c;
  endfunction
  function string str();
    return $sformatf("n=%0d min=%0d avg=%0.1f max=%0d", n, min_c, real'(sum) / real'(n), max_c);
  endfunction
endclass : floonoc_mesh_lat_stat

class floonoc_mesh_scoreboard extends uvm_scoreboard;

  `uvm_component_utils(floonoc_mesh_scoreboard)

  uvm_analysis_imp_mesh_in  #(floonoc_flit_item,     floonoc_mesh_scoreboard) in_imp;
  uvm_analysis_imp_mesh_out #(floonoc_flit_item,     floonoc_mesh_scoreboard) out_imp;
  uvm_analysis_imp_mesh_hop #(floonoc_mesh_hop_item, floonoc_mesh_scoreboard) hop_imp;

  // Per (source router, destination router) FIFO of expected flits
  protected floonoc_flit_item expected [NumRouters][NumRouters][$];

  int unsigned n_accepted;
  int unsigned n_delivered;
  int unsigned n_matched;
  int unsigned n_mismatched;
  int unsigned n_hops;             // RM8: link hops observed
  int unsigned n_path_violations;  // RM8: hops that disagreed with the XY model
  int unsigned exp_hop_sum;        // RM8: sum of exp_hops() over accepted flits

  // Latency metrics (a measurement, not a check): accept-to-deliver cycles
  // per matched flit, from the input monitor's accept_time (input handshake edge)
  // to the monitor's obs_time (output handshake edge).
  floonoc_mesh_lat_stat lat_by_hops [int unsigned];
  floonoc_mesh_lat_stat lat_by_src  [int unsigned];

  // Fault-injection knobs for negative self-tests ONLY (prove the checkers
  // are not vacuous — see docs/verification_plan.md N1/N2). Default -1: off.
  // Indices are 0-based over ACCEPTED flits (compared before n_accepted++).
  int corrupt_payload_idx = -1;  // corrupt this accepted flit's expected payload
  int corrupt_route_idx   = -1;  // model this accepted flit at the wrong router
  // NM4: perturb the XY model's expected direction for this OBSERVED hop
  // (0-based over hops, compared before n_hops++). The DUT is untouched.
  int corrupt_hop_idx     = -1;

  // Trace gate (floonoc_mesh_trace_test only): one [TRACE] line per matched
  // flit, integers only, so the text survives the item-class change in SP2.
  bit trace_en = 1'b0;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    in_imp  = new("in_imp", this);
    out_imp = new("out_imp", this);
    hop_imp = new("hop_imp", this);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    void'(uvm_config_db#(int)::get(this, "", "corrupt_payload_idx", corrupt_payload_idx));
    void'(uvm_config_db#(int)::get(this, "", "corrupt_route_idx", corrupt_route_idx));
    void'(uvm_config_db#(int)::get(this, "", "corrupt_hop_idx", corrupt_hop_idx));
    void'(uvm_config_db#(bit)::get(this, "", "trace_en", trace_en));
  endfunction

  // N2 helper: pick a router that is neither the true destination nor the
  // source, so the corrupted expectation stays legal-shaped AND is
  // guaranteed to differ from the truth. A silent no-op here would make the
  // negative test vacuously "pass", which is precisely what it exists to
  // disprove — so failing to find one is fatal, not a warning.
  protected function int unsigned wrong_router(int unsigned src, int unsigned truth);
    for (int unsigned k = 1; k < NumRouters; k++) begin
      int unsigned cand = (truth + k) % NumRouters;
      if (cand != src && cand != truth) return cand;
    end
    `uvm_fatal("SB_NEG", $sformatf(
      "cannot build a wrong-router expectation on a %0d-router mesh: N2 would be vacuous",
      NumRouters))
    return truth;
  endfunction

  // Input handshake accepted by the DUT -> predict the ejecting router.
  //
  // `t` is cloned before anything is stored or mutated. The driver already
  // publishes a clone, so today `t` is ours alone — but uvm_analysis_port
  // hands the SAME handle to every subscriber in connection order, so the
  // moment a second subscriber is attached to sent_ap, whether it sees the
  // true or the N1-corrupted payload would depend on connection order.
  // One clone here removes that ordering dependency permanently.
  // Input handshake accepted by the DUT (an endpoint monitor's in_ap) ->
  // file an expectation under (source router, destination router).
  //
  // `t` is cloned before anything is stored or mutated: an analysis port hands
  // the SAME handle to every subscriber, so mutating it here (N1) would leak
  // into the hotspot monitor or a stimulus checker.
  virtual function void write_mesh_in(floonoc_flit_item orig);
    floonoc_flit_item t;
    int unsigned      src, eo;
    if (!$cast(t, orig.clone())) begin
      `uvm_fatal("SB", "floonoc_mesh_scoreboard::write_mesh_in: $cast of clone() failed")
    end
    // R5 guard: both IDs must name endpoints of this mesh before they index
    // the FIFOs (an out-of-range index is SILENTLY discarded in SV, and the
    // expectation would resurface as a misleading "unexpected flit").
    if (!id_in_mesh(t.src_id) || !id_in_mesh(t.dst_id)) begin
      n_mismatched++;
      `uvm_error("SB", $sformatf("accepted flit with an ID outside the %0dx%0d mesh: %s",
                                 MeshX, MeshY, t.convert2string()))
      return;
    end
    src = router_of(t.src_id);
    eo  = router_of(t.dst_id);   // XY routing ejects at the destination (D6)
    if (int'(n_accepted) == corrupt_payload_idx) begin
      t.payload = t.payload ^ payload_t'(1);
      `uvm_info("SB_NEG", $sformatf("injected payload corruption on accepted flit #%0d",
                                    n_accepted), UVM_LOW)
    end
    if (int'(n_accepted) == corrupt_route_idx) begin
      eo = wrong_router(src, eo);
      `uvm_info("SB_NEG", $sformatf("injected wrong-router expectation (R%0d) on accepted flit #%0d",
                                    eo, n_accepted), UVM_LOW)
    end
    n_accepted++;
    // RM8 completeness, from the TRUE IDs (before any N2 corruption of eo):
    // the flit on the wire still follows its real path.
    exp_hop_sum += hops_between(t.src_id, t.dst_id);
    expected[src][eo].push_back(t);
  endfunction

  // RM8: one router-to-router hop observed on a link -> compare the direction
  // it left on with the XY model's one-hop decision at that router.
  virtual function void write_mesh_hop(floonoc_mesh_hop_item h);
    floo_pkg::route_direction_e exp_dir;
    exp_dir = xy_out_port(router_x(h.router), router_y(h.router), h.dst_id);
    if (int'(n_hops) == corrupt_hop_idx) begin
      exp_dir = floo_pkg::route_direction_e'((32'(exp_dir) + 1) % 4);
      `uvm_info("SB_NEG", $sformatf("injected wrong XY-model direction (%s) on observed hop #%0d",
                                    dir_name(32'(exp_dir)), n_hops), UVM_LOW)
    end
    n_hops++;
    if (h.dir != exp_dir) begin
      n_mismatched++;
      n_path_violations++;
      `uvm_error("SB", $sformatf(
        "path violation: flit for R%0d(%0d,%0d) at R%0d(%0d,%0d) left %s, XY model says %s: %s",
        router_idx(32'(h.dst_id.x), 32'(h.dst_id.y)), 32'(h.dst_id.x), 32'(h.dst_id.y),
        h.router, router_x(h.router), router_y(h.router),
        dir_name(32'(h.dir)), dir_name(32'(exp_dir)), h.convert2string()))
    end
  endfunction

  // Output handshake delivered by the DUT -> match oldest expectation
  // Output handshake delivered by the DUT -> match the oldest expectation.
  virtual function void write_mesh_out(floonoc_flit_item t);
    floonoc_flit_item exp;
    int unsigned      src, dst;
    n_delivered++;

    // R5: an ID outside the mesh must never be used as a FIFO index.
    if (!id_in_mesh(t.src_id) || !id_in_mesh(t.dst_id)) begin
      n_mismatched++;
      `uvm_error("SB", $sformatf("malformed output flit at router %0d (ID outside the %0dx%0d mesh): %s",
                                 t.out_port, MeshX, MeshY, t.convert2string()))
      return;
    end
    src = router_of(t.src_id);
    dst = router_of(t.dst_id);

    // R1: the flit must eject at the router its own header names. Checked
    // FIRST, before the expectation lookup: a misrouted flit usually lands
    // where nothing is pending ("unexpected flit": the right count, the wrong
    // story), and testing after the pop could consume an innocent expectation.
    if (dst != t.out_port) begin
      n_mismatched++;
      `uvm_error("SB", $sformatf(
        "routing violation: flit for router %0d(%0d,%0d) ejected at router %0d(%0d,%0d)",
        dst, router_x(dst), router_y(dst),
        t.out_port, router_x(t.out_port), router_y(t.out_port)))
      return;
    end

    // R5: spurious flit, nothing pending for this (src, exit) pair
    if (expected[src][t.out_port].size() == 0) begin
      n_mismatched++;
      `uvm_error("SB", $sformatf(
        "unexpected flit at router %0d (nothing pending from input router %0d): %s",
        t.out_port, src, t.convert2string()))
      return;
    end

    // R6: per-pair ordering, the oldest pending flit must be this one
    exp = expected[src][t.out_port].pop_front();

    // R2: payload integrity. Destination integrity is enforced by the FIFO
    // KEY (a corrupted destination lands where nothing is filed), not by a
    // comparison that could never fail.
    if (t.payload !== exp.payload) begin
      n_mismatched++;
      `uvm_error("SB", $sformatf("integrity/order mismatch:\n  expected: %s\n  observed: %s",
                                 exp.convert2string(), t.convert2string()))
      return;
    end

    n_matched++;
    if (trace_en) begin
      `uvm_info("TRACE", $sformatf("t=%0t src=R%0d dst=R%0d out=R%0d acc=%0t payload=0x%016h",
                t.obs_time, src, dst, t.out_port, exp.accept_time, t.payload), UVM_LOW)
    end
    record_latency(exp, t);
  endfunction

  protected function void record_latency(floonoc_flit_item exp, floonoc_flit_item obs);
    int unsigned c   = int'((obs.obs_time - exp.accept_time) / 10ns);
    int unsigned h   = hops_between(exp.src_id, exp.dst_id);
    int unsigned src = router_of(exp.src_id);
    if (!lat_by_hops.exists(h))  lat_by_hops[h] = new();
    if (!lat_by_src.exists(src)) lat_by_src[src] = new();
    lat_by_hops[h].add(c);
    lat_by_src[src].add(c);
  endfunction

  function int unsigned pending_count();
    int unsigned n = 0;
    foreach (expected[i, o]) n += expected[i][o].size();
    return n;
  endfunction

  function void dump_pending(string ctx = "TIMEOUT");
    foreach (expected[i, o]) begin
      foreach (expected[i][o][k]) begin
        `uvm_info(ctx, $sformatf("stuck in-flight [R%0d->R%0d]: %s",
                  i, o, expected[i][o][k].convert2string()), UVM_NONE)
      end
    end
  endfunction

  // R5: nothing may remain in flight at the end of test
  virtual function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    if (pending_count() != 0) begin
      dump_pending("SB");
      `uvm_error("SB", $sformatf("%0d accepted flit(s) never delivered", pending_count()))
    end
    if (n_delivered != n_accepted) begin
      `uvm_error("SB", $sformatf("accepted %0d != delivered %0d", n_accepted, n_delivered))
    end
    // RM8 completeness. Only meaningful once the mesh has drained: a flit
    // still stuck in flight (NM3, or a real stall already reported above)
    // has legitimately not crossed all its links yet, and flagging that too
    // would be a second report of the same fault.
    if (pending_count() == 0 && n_delivered == n_accepted) begin
      if (n_hops != exp_hop_sum) begin
        `uvm_error("SB", $sformatf(
          "link hop count mismatch: observed %0d router-to-router hops, XY model predicts %0d for the %0d accepted flits",
          n_hops, exp_hop_sum, n_accepted))
      end
    end
  endfunction

  virtual function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    `uvm_info("SB", $sformatf(
      "accepted=%0d delivered=%0d matched=%0d mismatched=%0d pending=%0d",
      n_accepted, n_delivered, n_matched, n_mismatched, pending_count()), UVM_LOW)
    `uvm_info("SB", $sformatf(
      "hops checked=%0d (XY model predicts %0d) path_violations=%0d",
      n_hops, exp_hop_sum, n_path_violations), UVM_LOW)
    foreach (lat_by_hops[h])
      `uvm_info("LAT", $sformatf("accept-to-deliver cycles, %0d hop(s): %s", h, lat_by_hops[h].str()), UVM_LOW)
    foreach (lat_by_src[s])
      `uvm_info("LAT", $sformatf("accept-to-deliver cycles, src R%0d: %s", s, lat_by_src[s].str()), UVM_LOW)
  endfunction

endclass : floonoc_mesh_scoreboard
