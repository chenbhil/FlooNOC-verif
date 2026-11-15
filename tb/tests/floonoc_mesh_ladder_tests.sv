// -----------------------------------------------------------------------------
// Mesh ladder (tb_top_mesh). Each rung adds one shape over the rung below;
// scripts/run_ladder.sh mesh runs them in order and stops at the first
// failure. Rungs 6-8 are existing tests (passive smoke, smoke, hotspot
// ring+fill), then NM1-NM6. Traffic rungs 2-7 set exp_matched, so "passed
// with fewer flits than intended" is a failure. Rung 8 (hotspot) does not:
// its pass rule is the smoke test default (n_matched > 0).
// -----------------------------------------------------------------------------
class floonoc_mesh_rung_base extends floonoc_mesh_smoke_test;

  `uvm_component_utils(floonoc_mesh_rung_base)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  protected function floonoc_mesh_flit_item mk(int unsigned src, int unsigned dst, int unsigned k);
    floonoc_mesh_flit_item it = floonoc_mesh_flit_item::type_id::create($sformatf("rung_%0d", k));
    it.src_router = src;
    it.dst_router = dst;
    it.payload    = payload_t'(64'hBEEF_0000_0000_0000 + 64'(k));
    return it;
  endfunction

  // One item on its source router's agent, blocking until accepted.
  protected task send(floonoc_mesh_flit_item it);
    floonoc_port_send_seq s = floonoc_port_send_seq::type_id::create({"send_", it.get_name()});
    s.items.push_back(it);
    s.start(env.ep[it.src_router].sqr);
  endtask

  protected function void expect_hops(int unsigned n);
    if (env.sb.n_hops != n) begin
      `uvm_error("RUNG", $sformatf("observed %0d link hops, expected %0d", env.sb.n_hops, n))
    end
  endfunction

endclass : floonoc_mesh_rung_base


// Rung 1: the mesh item and the ID helpers, no traffic. Shapes: subclass of
// the VIP item, post_randomize -> prepare, inherited do_copy, package helpers.
class floonoc_mesh_rung1_item_test extends floonoc_mesh_rung_base;

  `uvm_component_utils(floonoc_mesh_rung1_item_test)

  int unsigned n_checks;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    exp_matched = 0;
  endfunction

  function void check(bit ok, string what);
    n_checks++;
    if (!ok) `uvm_error("RUNG", {"check failed: ", what})
  endfunction

  virtual task run_stimulus();
    floonoc_mesh_flit_item it, d, c;
    floonoc_flit_item      b;
    uvm_object             o;
    xy_id_t                id, lit;
    // Randomized items: constraint holds and wire fields follow.
    it = floonoc_mesh_flit_item::type_id::create("it");
    for (int k = 0; k < 200; k++) begin
      if (!it.randomize()) `uvm_fatal("RUNG", "randomize() failed")
      check(it.src_router < NumRouters && it.dst_router < NumRouters && it.src_router != it.dst_router,
            "c_legal_route holds");
      check(it.src_id == router_id(it.src_router) && it.dst_id == router_id(it.dst_router),
            "post_randomize fills src_id/dst_id");
      check(it.in_port == it.src_router, "in_port is the source router (port_idx in the mesh)");
      check(id_in_mesh(it.src_id) && id_in_mesh(it.dst_id), "randomized IDs are inside the mesh");
    end
    // Directed item: prepare() fills it, twice is harmless.
    d = floonoc_mesh_flit_item::type_id::create("d");
    d.src_router = NumRouters - 1;
    d.dst_router = 0;
    d.prepare();
    d.prepare();
    check(d.src_id == router_id(NumRouters - 1) && d.dst_id == router_id(0) && d.in_port == NumRouters - 1,
          "prepare() is idempotent and fills the wire fields");
    // Clone keeps both layers; identity is same_flit, across types too.
    o = d.clone();
    check($cast(c, o), "clone of a mesh item is a mesh item");
    if (c != null) begin
      check(c.src_router == d.src_router && c.dst_router == d.dst_router, "clone keeps src/dst_router");
      check(c.same_flit(d) && c.in_port == d.in_port, "clone keeps the base fields");
    end
    b = floonoc_flit_item::type_id::create("b");
    b.from_flit(d.as_flit(), d.src_router, 1'b0, 1'b0, "R?");
    check(d.same_flit(b), "an observed base item of the same flit is same_flit");
    // Helpers.
    for (int unsigned r = 0; r < NumRouters; r++) begin
      check(router_of(router_id(r)) == r, $sformatf("router_of(router_id(%0d))", r));
      check(hops_between(router_id(r), router_id(r)) == 0, "zero hops to itself");
    end
    check(hops_between(router_id(0), router_id(NumRouters - 1)) == MeshDiameter,
          "corner to corner is the diameter");
    // Literal coordinates: an oracle independent of router_id and router_of
    // agreeing with each other (both could be wrong in the same way).
    if (MeshX >= 2) begin
      id = router_id(1);
      check(id.x == 1 && id.y == 0 && id.port_id == 0, "router_id(1) is (1,0,0)");
    end
    if (MeshY >= 2) begin
      id = router_id(MeshX);
      check(id.x == 0 && id.y == 1 && id.port_id == 0, "router_id(MeshX) is (0,1,0)");
      lit.x = 0; lit.y = 1; lit.port_id = 0;
      check(router_of(lit) == MeshX, "router_of of literal (0,1,0) is MeshX");
    end
    id = router_id(0);
    id.port_id = 1'b1;
    check(!id_in_mesh(id), "port_id 1 is not an endpoint (one endpoint per router)");
    `uvm_info("RUNG", $sformatf("%0d item/helper checks", n_checks), UVM_LOW)
  endtask

endclass : floonoc_mesh_rung1_item_test


// Rung 2: one flit, one hop (R(0,0) -> R(1,0), East).
class floonoc_mesh_rung2_one_hop_test extends floonoc_mesh_rung_base;
  `uvm_component_utils(floonoc_mesh_rung2_one_hop_test)
  function new(string name, uvm_component parent); super.new(name, parent); exp_matched = 1; endfunction
  virtual task run_stimulus();
    send(mk(router_idx(0, 0), router_idx(1, 0), 0));
  endtask
  virtual function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    expect_hops(1);
  endfunction
endclass : floonoc_mesh_rung2_one_hop_test


// Rung 3: one flit, two hops with an X-then-Y turn (R(0,0) -> R(1,1)).
class floonoc_mesh_rung3_two_hops_test extends floonoc_mesh_rung_base;
  `uvm_component_utils(floonoc_mesh_rung3_two_hops_test)
  function new(string name, uvm_component parent); super.new(name, parent); exp_matched = 1; endfunction
  virtual task run_stimulus();
    send(mk(router_idx(0, 0), router_idx(1, 1), 0));
  endtask
  virtual function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    expect_hops(2);
  endfunction
endclass : floonoc_mesh_rung3_two_hops_test


// Rung 4: every directed link once (smoke phase A only), serial.
class floonoc_mesh_rung4_every_link_test extends floonoc_mesh_rung_base;
  `uvm_component_utils(floonoc_mesh_rung4_every_link_test)
  function new(string name, uvm_component parent); super.new(name, parent); exp_matched = int'(NumLinks); endfunction
  virtual task run_stimulus();
    floonoc_mesh_smoke_seq seq = floonoc_mesh_smoke_seq::type_id::create("seq");
    seq.links_only = 1'b1;
    run_smoke_seq(seq);
  endtask
  virtual function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    expect_hops(NumLinks);
  endfunction
endclass : floonoc_mesh_rung4_every_link_test


// Rung 5: two routers inject in the same cycle on disjoint paths
// (R(0,0) -> R(1,0) and R(X-1,Y-1) -> R(X-2,Y-1)); both must be accepted on
// the same clock edge.
class floonoc_mesh_rung5_parallel_test extends floonoc_mesh_rung_base;
  `uvm_component_utils(floonoc_mesh_rung5_parallel_test)
  function new(string name, uvm_component parent); super.new(name, parent); exp_matched = 2; endfunction
  virtual task run_stimulus();
    floonoc_mesh_flit_item a = mk(router_idx(0, 0), router_idx(1, 0), 0);
    floonoc_mesh_flit_item b = mk(router_idx(MeshX - 1, MeshY - 1), router_idx(MeshX - 2, MeshY - 1), 1);
    // After reset every driver is idle in get_next_item; align to an edge.
    wait (env.vsqr.vif.rst_n === 1'b1);
    repeat (3) @(posedge env.vsqr.vif.clk);
    fork
      send(a);
      send(b);
    join
    if (a.accept_time != b.accept_time) begin
      `uvm_error("RUNG", $sformatf("started in the same cycle but accepted at t=%0t and t=%0t",
                                   a.accept_time, b.accept_time))
    end else begin
      `uvm_info("RUNG", $sformatf("both accepted at t=%0t", a.accept_time), UVM_LOW)
    end
  endtask
endclass : floonoc_mesh_rung5_parallel_test


// -----------------------------------------------------------------------------
// Rungs 9-12: multi-flit packets. All run with every Eject output always ready
// (so timing asserts are tight and deterministic) and watch the DUT's route
// lock and output arbiter lock through the env's per-link / per-Eject packet
// trackers. Two tiny recorders let a rung look at what a tracker or an Eject
// monitor published.
// -----------------------------------------------------------------------------
class floonoc_mesh_pkt_rec extends uvm_subscriber #(floonoc_packet_obs);
  `uvm_component_utils(floonoc_mesh_pkt_rec)
  floonoc_packet_obs obs[$];
  function new(string name, uvm_component parent); super.new(name, parent); endfunction
  virtual function void write(floonoc_packet_obs t); obs.push_back(t); endfunction
endclass : floonoc_mesh_pkt_rec

class floonoc_mesh_flit_rec extends uvm_subscriber #(floonoc_flit_item);
  `uvm_component_utils(floonoc_mesh_flit_rec)
  floonoc_flit_item items[$];
  function new(string name, uvm_component parent); super.new(name, parent); endfunction
  virtual function void write(floonoc_flit_item t); items.push_back(t); endfunction
endclass : floonoc_mesh_flit_rec


class floonoc_mesh_pkt_rung_base extends floonoc_mesh_rung_base;

  `uvm_component_utils(floonoc_mesh_pkt_rung_base)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    uvm_config_db#(int)::set(this, "env.ep_*.drv", "ready_pct", 100);
  endfunction

  // Tracker t saw exactly the packets whose lengths are in `want`, in order.
  protected function void expect_lens(floonoc_packet_tracker t, int unsigned want[$], string what);
    bit ok = (t.pkt_lens.size() == want.size());
    if (ok) foreach (want[i]) if (t.pkt_lens[i] != want[i]) ok = 1'b0;
    if (!ok) begin
      `uvm_error("RUNG", $sformatf("%s: tracker saw %0d packet(s) %p, expected %p",
                                   what, t.pkt_lens.size(), t.pkt_lens, want))
    end
  endfunction

  protected function void expect_none(floonoc_packet_tracker t, string what);
    if (t.n_packets != 0 || t.packet_open()) begin
      `uvm_error("RUNG", $sformatf("%s: saw %0d packet(s), expected none", what, t.n_packets))
    end
  endfunction

  protected function void expect_sb_packets(int unsigned n, int unsigned multi);
    if (env.sb.n_packets != n || env.sb.n_multi != multi) begin
      `uvm_error("RUNG", $sformatf("scoreboard saw %0d packet(s) / %0d multi-flit, expected %0d / %0d",
                                   env.sb.n_packets, env.sb.n_multi, n, multi))
    end
  endfunction

  protected function floonoc_packet_tracker lnk(int unsigned r, floo_pkg::route_direction_e d);
    return env.trk_link[r][int'(d)];
  endfunction

endclass : floonoc_mesh_pkt_rung_base


// Rung 9: a 2-flit packet, one hop (R(0,0) -> R(1,0)). The lock opens on the
// head and closes on the last flit: both trackers close exactly one packet of
// length 2, the scoreboard matches both flits, two link hops are observed.
class floonoc_mesh_rung9_pkt2_test extends floonoc_mesh_pkt_rung_base;
  `uvm_component_utils(floonoc_mesh_rung9_pkt2_test)
  function new(string name, uvm_component parent); super.new(name, parent); exp_matched = 2; endfunction
  virtual task run_stimulus();
    start_pkt(mk_pkt(mk(router_idx(0, 0), router_idx(1, 0), 0), 2));
  endtask
  virtual function void check_phase(uvm_phase phase);
    int unsigned w2[$] = '{2};
    super.check_phase(phase);
    expect_hops(2);
    expect_sb_packets(1, 1);
    expect_lens(lnk(router_idx(0, 0), floo_pkg::East), w2, "link R(0,0).East");
    expect_lens(env.trk_eject[router_idx(1, 0)], w2, "Eject R(1,0)");
    for (int unsigned r = 0; r < NumRouters; r++)
      if (r != router_idx(1, 0)) expect_none(env.trk_eject[r], $sformatf("Eject R%0d", r));
  endfunction
endclass : floonoc_mesh_rung9_pkt2_test


// Rung 10: a 4-flit packet over two hops with an X-then-Y turn and an idle gap
// inside it (valid low for 2 cycles before flit 2). The packet stays one
// packet on both links and at the Eject, nothing is lost or reordered, and
// the gap survives to the Eject output (the lock held across the idle cycles).
class floonoc_mesh_rung10_pkt4_gap_test extends floonoc_mesh_pkt_rung_base;
  `uvm_component_utils(floonoc_mesh_rung10_pkt4_gap_test)
  function new(string name, uvm_component parent); super.new(name, parent); exp_matched = 4; endfunction
  virtual task run_stimulus();
    floonoc_packet_seq ps = mk_pkt(mk(router_idx(0, 0), router_idx(1, 1), 0), 4);
    ps.gaps.push_back(0);
    ps.gaps.push_back(0);
    ps.gaps.push_back(2);
    ps.gaps.push_back(0);
    start_pkt(ps);
  endtask
  virtual function void check_phase(uvm_phase phase);
    int unsigned w4[$] = '{4};
    super.check_phase(phase);
    expect_hops(8);
    expect_sb_packets(1, 1);
    expect_lens(lnk(router_idx(0, 0), floo_pkg::East), w4, "link R(0,0).East");
    expect_lens(lnk(router_idx(1, 0), floo_pkg::North), w4, "link R(1,0).North");
    expect_lens(env.trk_eject[router_idx(1, 1)], w4, "Eject R(1,1)");
    if (env.trk_eject[router_idx(1, 1)].n_gapped < 1) begin
      `uvm_error("RUNG", "the idle gap inside the packet is not visible at the Eject output")
    end
  endfunction
endclass : floonoc_mesh_rung10_pkt4_gap_test


// Rung 11: two sources, 4-flit packets each, sharing one link. A = R(0,0) and
// B = R(1,0) both go to R(1,1); both packets leave R(1,0) through its North
// output, A arriving from the West input, B from the Eject input. They start in
// the same cycle. Asserts: the shared link carries two packets of length 4 (the
// tracker would report an interleave as a src_id change), the second one's head
// crosses the link only after the first one's last flit, AND the second packet
// really waited: it was already at the router (A: its head crossed R(0,0).East,
// B: its head was accepted) before the first packet's last flit left. Breaking
// the arbiter lock breaks the first; no contention breaks the last.
class floonoc_mesh_rung11_contend_test extends floonoc_mesh_pkt_rung_base;
  `uvm_component_utils(floonoc_mesh_rung11_contend_test)
  floonoc_mesh_pkt_rec shared, a_first;
  floonoc_mesh_flit_item b_head;
  function new(string name, uvm_component parent); super.new(name, parent); exp_matched = 8; endfunction
  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    shared  = floonoc_mesh_pkt_rec::type_id::create("shared", this);
    a_first = floonoc_mesh_pkt_rec::type_id::create("a_first", this);
  endfunction
  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    lnk(router_idx(1, 0), floo_pkg::North).pkt_ap.connect(shared.analysis_export);
    lnk(router_idx(0, 0), floo_pkg::East).pkt_ap.connect(a_first.analysis_export);
  endfunction
  virtual task run_stimulus();
    floonoc_packet_seq pa = mk_pkt(mk(router_idx(0, 0), router_idx(1, 1), 0), 4);
    floonoc_packet_seq pb = mk_pkt(mk(router_idx(1, 0), router_idx(1, 1), 1), 4);
    if (!$cast(b_head, pb.proto)) `uvm_fatal("RUNG", "cast")
    wait (env.vsqr.vif.rst_n === 1'b1);
    repeat (3) @(posedge env.vsqr.vif.clk);
    fork
      start_pkt(pa);
      start_pkt(pb);
    join
  endtask
  virtual function void check_phase(uvm_phase phase);
    int unsigned w44[$] = '{4, 4};
    floonoc_packet_obs first, second;
    realtime arrival;
    super.check_phase(phase);
    expect_hops(12);   // A: 4 flits x 2 hops, B: 4 flits x 1 hop
    expect_sb_packets(2, 2);
    expect_lens(lnk(router_idx(1, 0), floo_pkg::North), w44, "shared link R(1,0).North");
    if (shared.obs.size() != 2 || a_first.obs.size() != 1) begin
      `uvm_error("RUNG", $sformatf("expected 2 packets on the shared link and 1 on A's first link, saw %0d / %0d",
                                   shared.obs.size(), a_first.obs.size()))
      return;
    end
    first  = shared.obs[0];
    second = shared.obs[1];
    if (!(second.t_head > first.t_last)) begin
      `uvm_error("RUNG", $sformatf("second packet's head (t=%0t) is not after the first packet's last flit (t=%0t) on the shared link",
                                   second.t_head, first.t_last))
    end
    arrival = (second.head.src_id == router_id(router_idx(0, 0))) ? a_first.obs[0].t_head : b_head.accept_time;
    if (!(arrival < first.t_last)) begin
      `uvm_error("RUNG", $sformatf("second packet was not contending: it reached the router at t=%0t, after the first packet's last flit (t=%0t)",
                                   arrival, first.t_last))
    end else begin
      `uvm_info("RUNG", $sformatf("second packet (src (%0d,%0d)) waited: at the router t=%0t, link free t=%0t, its head crossed t=%0t",
                second.head.src_id.x, second.head.src_id.y, arrival, first.t_last, second.t_head), UVM_LOW)
    end
  endfunction
endclass : floonoc_mesh_rung11_contend_test


// Rung 12: lying body over two hops. 4-flit packet R(0,0) -> R(1,1) whose body
// flits carry OTHER routers' dst_ids on the wire (R(0,1) and R(1,0), the
// neighbours a per-flit re-route would send them to). With the route lock
// every flit follows the head's path (X then Y): 8 hops, all four flits at
// R(1,1), none on the links a re-route would use, bodies unmodified.
class floonoc_mesh_rung12_lying_body_test extends floonoc_mesh_pkt_rung_base;
  `uvm_component_utils(floonoc_mesh_rung12_lying_body_test)
  floonoc_mesh_flit_rec rec;
  function new(string name, uvm_component parent); super.new(name, parent); exp_matched = 4; endfunction
  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    rec = floonoc_mesh_flit_rec::type_id::create("rec", this);
  endfunction
  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    env.ep[router_idx(1, 1)].mon.out_ap.connect(rec.analysis_export);
  endfunction
  virtual task run_stimulus();
    floonoc_packet_seq ps = mk_pkt(mk(router_idx(0, 0), router_idx(1, 1), 0), 4);
    ps.body_dst.push_back(router_id(router_idx(0, 1)));
    ps.body_dst.push_back(router_id(router_idx(1, 0)));
    ps.body_dst.push_back(router_id(router_idx(0, 1)));
    start_pkt(ps);
  endtask
  virtual function void check_phase(uvm_phase phase);
    int unsigned w4[$] = '{4};
    super.check_phase(phase);
    expect_hops(8);
    expect_sb_packets(1, 1);
    expect_lens(lnk(router_idx(0, 0), floo_pkg::East), w4, "link R(0,0).East");
    expect_lens(lnk(router_idx(1, 0), floo_pkg::North), w4, "link R(1,0).North");
    expect_lens(env.trk_eject[router_idx(1, 1)], w4, "Eject R(1,1)");
    expect_none(lnk(router_idx(0, 0), floo_pkg::North), "link R(0,0).North (a re-routed body's path)");
    expect_none(env.trk_eject[router_idx(0, 1)], "Eject R(0,1)");
    expect_none(env.trk_eject[router_idx(1, 0)], "Eject R(1,0)");
    if (rec.items.size() != 4) begin
      `uvm_error("RUNG", $sformatf("%0d flits reached R(1,1), expected 4", rec.items.size()))
      return;
    end
    if (rec.items[0].dst_id != router_id(router_idx(1, 1))) `uvm_error("RUNG", "head does not carry the destination dst_id")
    // The bodies really lied on the wire (otherwise this rung proves nothing).
    for (int i = 1; i < 4; i++) begin
      if (rec.items[i].dst_id == rec.items[0].dst_id) begin
        `uvm_error("RUNG", $sformatf("body flit %0d carries the head's dst_id: the lie never reached the wire", i))
      end
    end
  endfunction
endclass : floonoc_mesh_rung12_lying_body_test
