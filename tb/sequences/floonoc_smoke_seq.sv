// -----------------------------------------------------------------------------
// Smoke virtual sequence (runs on env.vsqr): 10 deterministic directed flits
// (every input port and every output direction at least once), then
// num_random constrained-random legal flits, then num_concurrent rounds of
// 2..NumPorts flits started on different ports in the same cycle. Each flit is
// sent on its own input port's sequencer. The directed and random phases are
// SERIAL (one flit in flight); the concurrent phase has several in flight.
// N-test injection indices must land in the directed phase.
// n_sent counts every FLIT handed to a driver (a packet of L flits adds L);
// n_pkts_sent counts packets (one per send() call). The test derives its
// expected match count from n_sent and cross-checks the scoreboard's
// wire-derived packet count against n_pkts_sent.
//
// Multi-flit (opt-in): with max_pkt_len > 1 every send() draws the packet
// length uniformly from 1..max_pkt_len and, for length > 1, sends the item as
// the head of a floonoc_packet_seq (bodies repeat the head's header, random
// payloads, gap probability pkt_gap_pct per body flit). With the default
// max_pkt_len = 1 send() takes exactly today's single-item path and draws
// nothing extra, so default runs (and the trace gate) are unchanged. The two
// knobs are set by the test from +max_pkt_len / +pkt_gap_pct; rung sequences
// built on this class keep the defaults.
// -----------------------------------------------------------------------------
class floonoc_smoke_seq extends uvm_sequence;

  `uvm_object_utils(floonoc_smoke_seq)
  `uvm_declare_p_sequencer(floonoc_router_vsequencer)

  int unsigned num_random = 15;

  // Concurrent phase: rounds of 2..NumPorts flits started on different ports
  // in the same cycle. Multiple flits in flight; arbitration and contention.
  int unsigned num_concurrent = 8;

  // Flits actually handed to a driver (counted in send()).
  int unsigned n_sent = 0;
  int unsigned n_pkts_sent = 0;

  int unsigned max_pkt_len = 1;
  int unsigned pkt_gap_pct = 0;

  // src_port, dst_x, dst_y — each row justified in docs/verification_plan.md.
  // Directions: North=0 East=1 South=2 West=3 Eject=4; router at (1,1).
  typedef struct {
    int unsigned src;
    bit [1:0]    x;
    bit [1:0]    y;
  } directed_t;

  localparam directed_t DirectedFlits [10] = '{
    '{4, 2'd2, 2'd1},  // Eject -> East
    '{4, 2'd0, 2'd1},  // Eject -> West
    '{4, 2'd1, 2'd2},  // Eject -> North
    '{4, 2'd1, 2'd0},  // Eject -> South
    '{0, 2'd1, 2'd1},  // North -> Eject
    '{0, 2'd1, 2'd0},  // North -> South
    '{1, 2'd0, 2'd1},  // East  -> West
    '{2, 2'd1, 2'd2},  // South -> North
    '{3, 2'd2, 2'd1},  // West  -> East
    '{3, 2'd1, 2'd1}   // West  -> Eject
  };

  function new(string name = "floonoc_smoke_seq");
    super.new(name);
  endfunction

  function floonoc_router_flit_item directed(int unsigned src, bit [1:0] x, bit [1:0] y,
                                             longint unsigned pl, string name);
    floonoc_router_flit_item it = floonoc_router_flit_item::type_id::create(name);
    it.src_port = src;
    it.dst_x    = x;
    it.dst_y    = y;
    it.payload  = payload_t'(pl);
    it.fill_wire();
    return it;
  endfunction

  // Send one flit on its input port's sequencer; returns after the handshake.
  task send(floonoc_router_flit_item it);
    floonoc_port_send_seq s;
    if (p_sequencer.sqr[it.src_port] == null) begin
      `uvm_fatal("SEQ", $sformatf("port %0d(%s) is passive in this env; it cannot inject",
                                  it.src_port, dir_name(it.src_port)))
    end
    n_pkts_sent++;
    if (max_pkt_len > 1) begin
      int unsigned len = $urandom_range(max_pkt_len, 1);
      if (len > 1) begin
        send_packet(it, len);
        return;
      end
    end
    n_sent++;
    s = floonoc_port_send_seq::type_id::create($sformatf("send_%s", it.get_name()));
    s.items.push_back(it);
    s.start(p_sequencer.sqr[it.src_port], this);
  endtask

  // Send `it` as the head of a len-flit packet on its input port; returns
  // after the last flit's handshake. Optional per-flit gaps / payloads and the
  // lying body (body_dst[k] = dst_id of flit k+1) as in floonoc_packet_seq.
  // Counts flits but NOT the packet (send() counts that).
  task send_packet(floonoc_router_flit_item it, int unsigned len, int unsigned gap_pct = 0,
                   int unsigned gaps[$] = '{}, xy_id_t body_dst[$] = '{});
    floonoc_packet_seq ps;
    if (p_sequencer.sqr[it.src_port] == null) begin
      `uvm_fatal("SEQ", $sformatf("port %0d(%s) is passive in this env; it cannot inject",
                                  it.src_port, dir_name(it.src_port)))
    end
    n_sent += len;
    ps = floonoc_packet_seq::type_id::create($sformatf("pkt_%s", it.get_name()));
    ps.proto    = it;
    ps.len      = len;
    ps.gap_pct  = (gap_pct != 0) ? gap_pct : pkt_gap_pct;
    ps.gaps     = gaps;
    ps.body_dst = body_dst;
    ps.start(p_sequencer.sqr[it.src_port], this);
  endtask

  // Start several flits on DIFFERENT ports in the same clock cycle.
  task send_parallel(floonoc_router_flit_item its[$]);
    @(posedge p_sequencer.vif.clk);
    foreach (its[i]) begin
      fork
        automatic int k = i;
        send(its[k]);
      join_none
    end
    wait fork;
  endtask

  virtual task body();
    floonoc_router_flit_item it;
    foreach (DirectedFlits[i]) begin
      it = directed(DirectedFlits[i].src, DirectedFlits[i].x, DirectedFlits[i].y,
                    64'hFACE_0000_0000_0000 + 64'(i), $sformatf("directed_%0d", i));
      send(it);
      `uvm_info("SEQ", {"directed: ", it.convert2string()}, UVM_MEDIUM)
    end
    repeat (num_random) begin
      it = floonoc_router_flit_item::type_id::create("rand_item");
      if (it.randomize() == 0) begin
        `uvm_error("SEQ", "randomize() failed")
      end
      send(it);
      `uvm_info("SEQ", {"random:   ", it.convert2string()}, UVM_MEDIUM)
    end
    // A concurrent round needs at least 2 active (driver-backed) ports.
    // With fewer, $urandom_range(ports.size(), 2) below would pick k=2 from
    // a 0/1-entry list. Skip the phase rather than index past the end.
    if (num_concurrent > 0) begin
      int unsigned n_active = 0;
      for (int unsigned p = 0; p < NumPorts; p++) if (p_sequencer.sqr[p] != null) n_active++;
      if (n_active < 2) begin
        `uvm_warning("SEQ", $sformatf("concurrent phase skipped: %0d active port(s), need 2", n_active))
        return;
      end
    end
    repeat (num_concurrent) begin
      floonoc_router_flit_item its[$];
      int unsigned ports[$];
      int unsigned k;
      for (int unsigned p = 0; p < NumPorts; p++) if (p_sequencer.sqr[p] != null) ports.push_back(p);
      ports.shuffle();
      k = $urandom_range(ports.size(), 2);
      for (int unsigned j = 0; j < k; j++) begin
        it = floonoc_router_flit_item::type_id::create("conc_item");
        if (it.randomize() with { src_port == ports[j]; } == 0) begin
          `uvm_error("SEQ", "randomize() with src_port failed")
        end
        its.push_back(it);
      end
      send_parallel(its);
      `uvm_info("SEQ", $sformatf("concurrent: %0d flits in one cycle", k), UVM_MEDIUM)
    end
  endtask

endclass : floonoc_smoke_seq
