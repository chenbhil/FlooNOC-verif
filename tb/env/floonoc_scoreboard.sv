// -----------------------------------------------------------------------------
// Scoreboard. Checks (traceability in docs/verification_plan.md):
//  R1 routing      — every accepted flit appears at exactly the output port
//                    predicted by the documented XY routing rule
//  R2 payload      — payload and header fields arrive unmodified
//  R5 no loss/dup  — every accepted flit is delivered exactly once; any
//                    output flit without a pending expectation is an error
//  R6 ordering     — flits of the same (input port -> output port) pair are
//                    delivered in acceptance order (per-pair FIFO expectation;
//                    see docs/assumptions.md A4 — no cross-pair order assumed)
//
// Multi-flit packets: the flit stays the unit of expectation, but WHERE it is
// expected comes from its packet's head. Per input port the scoreboard keeps
// an open-packet state derived from the wire only (the previous accepted flit
// on that input had last = 0): the head's destination fixes the expected
// output for the whole packet (the DUT routes body flits by the route lock,
// never by their own dst_id). The expected output is stored with each queued
// flit (out_port of the stored clone, which is otherwise unused on an
// input-side item; same_flit ignores it).
//
// Fed from the port MONITORS: write_in gets every input handshake (keyed on
// the physical input port, item.in_port), write_out every output handshake
// (source port recovered from hdr.src_id via tag_port()).
//
// A bench that resets mid-run must call reset(): it clears the open-packet
// state on both sides (not the counters), like floonoc_packet_tracker::reset().
// -----------------------------------------------------------------------------
`uvm_analysis_imp_decl(_in)
`uvm_analysis_imp_decl(_out)

class floonoc_scoreboard extends uvm_scoreboard;

  `uvm_component_utils(floonoc_scoreboard)

  uvm_analysis_imp_in  #(floonoc_flit_item, floonoc_scoreboard) in_imp;
  uvm_analysis_imp_out #(floonoc_flit_item, floonoc_scoreboard) out_imp;

  // Per (input port, output port) FIFO of expected flits
  protected floonoc_flit_item expected [NumPorts][NumPorts][$];

  int unsigned n_accepted;
  int unsigned n_delivered;
  int unsigned n_matched;
  int unsigned n_mismatched;

  // Fault-injection knobs for negative self-tests ONLY (prove the checkers
  // are not vacuous — see docs/verification_plan.md N1/N2). Default -1: off.
  // Set via uvm_config_db by the floonoc_neg_* tests.
  int corrupt_payload_idx = -1;  // corrupt the Nth accepted flit's expected payload
  int corrupt_route_idx   = -1;  // model the Nth accepted flit at the wrong output
  int ignore_lock_idx     = -1;  // model the Nth accepted BODY flit by its own dst_id (0-based)

  // Trace gate (floonoc_trace_test only): one [TRACE] line per matched flit,
  // in a format that does not depend on the item class, so the trace before
  // and after a refactor can be diffed exactly (scripts/trace_gate.sh).
  // A refactored bench must keep the MEANING of each field: in = the input
  // port the flit entered on, out = the output port it left on, and t = the
  // time of the output handshake as the monitor reports it (same clock edge,
  // same time unit), or the diff will flag a testbench timing change.
  bit trace_en = 1'b0;

  // Open-packet state per input port (wire-derived) and packet counters.
  protected bit          open_v   [NumPorts];
  protected int unsigned open_eo  [NumPorts];
  protected int unsigned open_len [NumPorts];
  protected int unsigned n_body;      // BODY flits accepted so far (ignore_lock_idx)
  int unsigned           n_packets;   // packets closed on the input side
  int unsigned           n_multi;     // ... of which longer than one flit

  // Output-side packet state per (source input, output port), wire-derived and
  // independent of the input-side model above: is a packet from this source
  // open on this output? Keyed per output, not per source: packets from one
  // input can be in flight on two outputs at once (the input serialises them,
  // the outputs drain at their own pace), so a per-source record would
  // misattribute flits. Feeds the routing check in write_out.
  protected bit          out_open_v [NumPorts][NumPorts];

  // Clears the open-packet state of both sides: the input-side open flag,
  // expected output and length per input port, and the output-side open flag
  // per (source, output). Counters are kept. No caller in the current benches.
  function void reset();
    for (int p = 0; p < NumPorts; p++) begin
      open_v[p]   = 1'b0;
      open_eo[p]  = 0;
      open_len[p] = 0;
      for (int o = 0; o < NumPorts; o++) out_open_v[p][o] = 1'b0;
    end
  endfunction

  function new(string name, uvm_component parent);
    super.new(name, parent);
    in_imp  = new("in_imp", this);
    out_imp = new("out_imp", this);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    void'(uvm_config_db#(int)::get(this, "", "corrupt_payload_idx", corrupt_payload_idx));
    void'(uvm_config_db#(int)::get(this, "", "corrupt_route_idx", corrupt_route_idx));
    void'(uvm_config_db#(int)::get(this, "", "ignore_lock_idx", ignore_lock_idx));
    void'(uvm_config_db#(bit)::get(this, "", "trace_en", trace_en));
  endfunction

  // Input handshake accepted by the DUT -> predict destination port
  //
  // `t` is cloned before anything is stored or mutated: uvm_analysis_port
  // hands the SAME handle to every subscriber, so if a second subscriber is
  // ever attached to the monitor's in_ap (the same handle also reaches the
  // stimulus checker), whether it sees the true or the N1-corrupted payload
  // would otherwise depend on connection order.
  virtual function void write_in(floonoc_flit_item orig);
    floonoc_flit_item t;
    int unsigned eo;
    if (!$cast(t, orig.clone())) begin
      `uvm_fatal("SB", "floonoc_scoreboard::write_in: $cast of clone() failed")
    end
    if (!open_v[t.in_port]) begin
      eo = 32'(exp_out_port(t.dst_id));   // head: routed by its own dst_id
    end else begin
      eo = open_eo[t.in_port];            // body: follows its head's route
      if (int'(n_body) == ignore_lock_idx) begin
        eo = 32'(exp_out_port(t.dst_id));
        `uvm_info("SB_NEG", $sformatf("modelled body flit #%0d by its own dst_id, ignoring the route lock", n_body), UVM_LOW)
      end
      n_body++;
    end
    // open-packet bookkeeping uses the TRUE head route, before any injection
    if (!open_v[t.in_port]) begin
      open_eo[t.in_port]  = eo;
      open_len[t.in_port] = 0;
    end
    open_len[t.in_port]++;
    open_v[t.in_port] = !t.last;
    if (t.last) begin
      n_packets++;
      if (open_len[t.in_port] > 1) n_multi++;
    end
    if (int'(n_accepted) == corrupt_payload_idx) begin
      t.payload = t.payload ^ payload_t'(1);
      `uvm_info("SB_NEG", $sformatf("injected payload corruption on accepted flit #%0d", n_accepted), UVM_LOW)
    end
    if (int'(n_accepted) == corrupt_route_idx) begin
      eo = (eo + 1) % NumPorts;
      `uvm_info("SB_NEG", $sformatf("injected wrong-output expectation on accepted flit #%0d", n_accepted), UVM_LOW)
    end
    n_accepted++;
    t.out_port = eo;
    expected[t.in_port][eo].push_back(t);
  endfunction

  // Output handshake delivered by the DUT -> match oldest expectation
  virtual function void write_out(floonoc_flit_item t);
    floonoc_flit_item exp;
    bit out_was_open;
    bit head_here;
    int unsigned src = tag_port(t.src_id);
    n_delivered++;

    // R5: unexpected source or spurious flit
    if (src >= NumPorts) begin
      n_mismatched++;
      `uvm_error("SB", $sformatf("output flit with unknown src encoding: %s", t.convert2string()))
      return;
    end
    // Output-side wire state for (source, output), advanced BEFORE any early
    // return below so one bad flit does not turn the rest of its packet into
    // false heads.
    out_was_open = out_open_v[src][t.out_port];
    out_open_v[src][t.out_port] = !t.last;

    if (expected[src][t.out_port].size() == 0) begin
      n_mismatched++;
      `uvm_error("SB", $sformatf(
        "unexpected flit at output %0d(%s) (nothing pending from input %0d): %s",
        t.out_port, dir_name(t.out_port), src, t.convert2string()))
      return;
    end

    // R6: per-pair ordering — the oldest pending flit must be this one
    exp = expected[src][t.out_port].pop_front();

    // R1: routing, checked independently of the queue above (which is keyed
    // by the output the flit was observed on, so it cannot catch a misroute by
    // itself). A HEAD is the first flit of a packet from this source on this
    // output (output-side state above): its output must be the one XY routing
    // gives for the head's OWN dst_id. A BODY flit is accepted on this output
    // only because the open packet from this source took it here; its own
    // dst_id is never consulted (the lying-body rungs rely on that). A body that
    // a DUT sends to another output starts a "head" there and is caught by the
    // head check or by the expectation queue.
    head_here = !out_was_open;
    if (head_here && 32'(exp_out_port(t.dst_id)) != t.out_port) begin
      n_mismatched++;
      `uvm_error("SB", $sformatf(
        "routing violation: head from input %0d for (%0d,%0d) left at port %0d(%s), XY routing gives %0d(%s)",
        src, t.dst_id.x, t.dst_id.y, t.out_port, dir_name(t.out_port),
        32'(exp_out_port(t.dst_id)), dir_name(32'(exp_out_port(t.dst_id)))))
      return;
    end

    // R2: payload + header integrity
    if (!t.same_flit(exp)) begin
      n_mismatched++;
      `uvm_error("SB", $sformatf("integrity/order mismatch:\n  expected: %s\n  observed: %s",
                                 exp.convert2string(), t.convert2string()))
      return;
    end

    if (trace_en) begin
      `uvm_info("TRACE", $sformatf("t=%0t in=%0d out=%0d dst=(%0d,%0d) payload=0x%016h",
                $time, src, t.out_port, t.dst_id.x, t.dst_id.y, t.payload), UVM_LOW)
    end
    n_matched++;
  endfunction

  function int unsigned pending_count();
    int unsigned n = 0;
    foreach (expected[i, o]) n += expected[i][o].size();
    return n;
  endfunction

  function void dump_pending(string ctx = "TIMEOUT");
    foreach (expected[i, o]) begin
      foreach (expected[i][o][k]) begin
        `uvm_info(ctx, $sformatf("stuck in-flight [%0d->%0d]: %s",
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
  endfunction

  virtual function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    `uvm_info("SB", $sformatf(
      "accepted=%0d delivered=%0d matched=%0d mismatched=%0d pending=%0d%s",
      n_accepted, n_delivered, n_matched, n_mismatched, pending_count(),
      (n_multi > 0) ? $sformatf(" packets=%0d multi=%0d", n_packets, n_multi) : ""), UVM_LOW)
  endfunction

endclass : floonoc_scoreboard
