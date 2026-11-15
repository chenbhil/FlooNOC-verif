// -----------------------------------------------------------------------------
// Router ladder rungs 7-10: multi-flit packets (design: docs/superpowers/specs/
// 2026-11-15-multi-flit-packets-design.md, router rows). Appended to the router
// ladder by scripts/run_ladder.sh. Each rung asserts something that fails if
// the DUT's wormhole lock (route lock in floo_route_select, output lock in
// floo_wormhole_arbiter) or the bench's open-packet model were broken; "no
// errors" alone proves nothing.
//
// Router at (1,1): North=0 East=1 South=2 West=3 Eject=4.
// Evidence that must not depend on the packet tracker's `gapped` flag (its
// definition is being reworked in the VIP) is sampled straight from the port
// interface pins (idle / stalled cycle counters below).
// -----------------------------------------------------------------------------

function automatic xy_id_t rung_xy(int unsigned x, int unsigned y);
  xy_id_t d;
  d.x       = x_bits_t'(x);
  d.y       = y_bits_t'(y);
  d.port_id = '0;
  return d;
endfunction

// Keeps a clone of every item written to it (with its handshake times).
class floonoc_flit_rec extends uvm_subscriber #(floonoc_flit_item);
  `uvm_component_utils(floonoc_flit_rec)
  floonoc_flit_item items [$];
  function new(string name, uvm_component parent); super.new(name, parent); endfunction
  virtual function void write(floonoc_flit_item t);
    floonoc_flit_item c;
    if (!$cast(c, t.clone())) `uvm_fatal("REC", "$cast of clone() failed")
    items.push_back(c);
  endfunction
endclass

// Shared plumbing for the packet rungs: tests set exp_matched, run a sequence,
// and check with chk()/lens_are(). Sink ready is held at 100% so timing
// evidence (who stalled, who went first) is deterministic.
class floonoc_pkt_rung_base extends floonoc_smoke_test;
  `uvm_component_utils(floonoc_pkt_rung_base)
  string rung = "RUNG";
  function new(string name, uvm_component parent); super.new(name, parent); endfunction
  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    uvm_config_db#(int)::set(this, "env.port_*.drv", "ready_pct", 100);
  endfunction
  function void chk(bit ok, string msg);
    if (!ok) `uvm_error(rung, msg)
  endfunction
  function bit lens_are(floonoc_packet_tracker t, int unsigned want[$]);
    if (t.pkt_lens.size() != want.size()) return 0;
    foreach (want[i]) if (t.pkt_lens[i] != want[i]) return 0;
    return 1;
  endfunction
  // every output other than `o` delivered no packet at all
  function bit only_output(int unsigned o);
    for (int unsigned p = 0; p < NumPorts; p++) if (p != o && env.trk_out[p].n_packets != 0) return 0;
    return 1;
  endfunction
endclass

// ---- sequences --------------------------------------------------------------

// Rung 7: Eject -> East, 2-flit packet.
class floonoc_rung7_seq extends floonoc_smoke_seq;
  `uvm_object_utils(floonoc_rung7_seq)
  function new(string name = "floonoc_rung7_seq"); super.new(name); endfunction
  virtual task body();
    int unsigned g[$];
    xy_id_t      nb[$];
    send_packet(directed(4, 2, 1, 64'h7100, "r7"), 2, 0, g, nb);
  endtask
endclass

// Rung 8: Eject -> East, 6 flits (longer than the 2-deep input FIFO and the
// 2-deep output FIFO), with an 8-cycle idle gap before flit 3.
class floonoc_rung8_seq extends floonoc_smoke_seq;
  `uvm_object_utils(floonoc_rung8_seq)
  function new(string name = "floonoc_rung8_seq"); super.new(name); endfunction
  virtual task body();
    int unsigned g[$] = '{0, 0, 0, 8, 0, 0};
    xy_id_t      nb[$];
    send_packet(directed(4, 2, 1, 64'h8100, "r8"), 6, 0, g, nb);
  endtask
endclass

// Rung 8 competitor: a single flit West -> East, injected into the gap.
class floonoc_rung8c_seq extends floonoc_smoke_seq;
  `uvm_object_utils(floonoc_rung8c_seq)
  function new(string name = "floonoc_rung8c_seq"); super.new(name); endfunction
  virtual task body();
    send(directed(3, 2, 1, 64'h8200, "r8c"));
  endtask
endclass

// Rung 9: a 4-flit packet from `src` to East.
class floonoc_rung9_seq extends floonoc_smoke_seq;
  `uvm_object_utils(floonoc_rung9_seq)
  int unsigned src = 3;
  function new(string name = "floonoc_rung9_seq"); super.new(name); endfunction
  virtual task body();
    int unsigned g[$];
    xy_id_t      nb[$];
    send_packet(directed(src, 2, 1, 64'h9100 + 64'(src), $sformatf("r9_%0d", src)), 4, 0, g, nb);
  endtask
endclass

// Rung 10: Eject -> East head (dst (2,1)); body flits carry dst_id of West
// (0,1), North (1,2), South (1,0): all legal turns from Eject, none the head's
// route. The route lock must send every flit East.
class floonoc_rung10_seq extends floonoc_smoke_seq;
  `uvm_object_utils(floonoc_rung10_seq)
  function new(string name = "floonoc_rung10_seq"); super.new(name); endfunction
  virtual task body();
    xy_id_t      nb[$] = '{rung_xy(0, 1), rung_xy(1, 2), rung_xy(1, 0)};
    int unsigned g[$];
    send_packet(directed(4, 2, 1, 64'hA100, "r10"), 4, 0, g, nb);
  endtask
endclass

// Negative stimulus (floonoc_negative_tests.sv): a 3-flit Eject -> East packet
// whose body flits lie (dst West, North) when `lie` is set, optionally
// followed by a West -> East single flit that the output lock holds back.
class floonoc_neglie_seq extends floonoc_smoke_seq;
  `uvm_object_utils(floonoc_neglie_seq)
  bit lie = 1;
  bit follow;
  function new(string name = "floonoc_neglie_seq"); super.new(name); endfunction
  virtual task body();
    xy_id_t      nb[$];
    int unsigned g[$];
    if (lie) nb = '{rung_xy(0, 1), rung_xy(1, 2)};
    send_packet(directed(4, 2, 1, 64'hB100, "neg"), 3, 0, g, nb);
    if (follow) send(directed(3, 2, 1, 64'hB200, "neg_f"));
  endtask
endclass

// ---- tests ------------------------------------------------------------------

// Rung 7: 2-flit packet on one input. The lock opens on the head and closes on
// the last; scoreboard, trackers and wire-derived packet counts agree.
class floonoc_rung7_two_flit_test extends floonoc_pkt_rung_base;
  `uvm_component_utils(floonoc_rung7_two_flit_test)
  function new(string name, uvm_component parent); super.new(name, parent); exp_matched = 2; rung = "RUNG7"; endfunction
  virtual task run_stimulus();
    floonoc_rung7_seq s = floonoc_rung7_seq::type_id::create("s");
    s.start(env.vsqr);
  endtask
  virtual function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    chk(lens_are(env.trk_out[1], '{2}), $sformatf("East output must show exactly one packet of 2 flits (got %0d packets, max_len %0d)",
        env.trk_out[1].n_packets, env.trk_out[1].max_len));
    chk(lens_are(env.trk_in[4], '{2}), "Eject input must show exactly one packet of 2 flits");
    chk(only_output(1), "a packet left an output other than East");
    chk(env.sb.n_packets == 1 && env.sb.n_multi == 1,
        $sformatf("scoreboard packets=%0d multi=%0d, want 1/1", env.sb.n_packets, env.sb.n_multi));
  endfunction
endclass

// Rung 8: 6-flit packet with an idle gap, plus a West single flit to the SAME
// output injected during the gap. The output arbiter must keep East locked to
// Eject across the idle cycles: the West flit may only leave after the 6th
// Eject flit, although it arrived (input handshake) before the 4th was sent.
// The gap itself is measured on the Eject input pins (valid_in low while
// exactly 3 flits have been accepted), not from handshake spacing.
class floonoc_rung8_gap_lock_test extends floonoc_pkt_rung_base;
  `uvm_component_utils(floonoc_rung8_gap_lock_test)
  floonoc_flit_rec in4, in3, out1;
  int unsigned     idle_in_gap;   // cycles Eject valid_in was low between flits 2 and 3
  function new(string name, uvm_component parent); super.new(name, parent); exp_matched = 7; rung = "RUNG8"; endfunction
  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    in4  = floonoc_flit_rec::type_id::create("in4", this);
    in3  = floonoc_flit_rec::type_id::create("in3", this);
    out1 = floonoc_flit_rec::type_id::create("out1", this);
  endfunction
  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    env.port[4].mon.in_ap.connect(in4.analysis_export);
    env.port[3].mon.in_ap.connect(in3.analysis_export);
    env.port[1].mon.out_ap.connect(out1.analysis_export);
  endfunction
  virtual task run_stimulus();
    floonoc_rung8_seq  s = floonoc_rung8_seq::type_id::create("s");
    floonoc_rung8c_seq c = floonoc_rung8c_seq::type_id::create("c");
    virtual floonoc_port_if v = env.port[4].drv.vif;
    bit s_done = 1'b0;
    fork
      begin s.start(env.vsqr); s_done = 1'b1; end
      forever begin   // idle pins while the packet is mid-way (3 of 6 flits in)
        @(posedge v.clk);
        if (in4.items.size() == 3 && v.valid_in !== 1'b1) idle_in_gap++;
      end
    join_none
    wait (env.sb.n_accepted >= 3);   // flits 0..2 are in; flit 3 is 8 idle cycles away
    c.start(env.vsqr);
    wait (s_done);   // the idle-pin sampler above runs on harmlessly
  endtask
  virtual function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    chk(lens_are(env.trk_out[1], '{6, 1}), $sformatf("East must deliver packets {6,1} in order (got %0d packets, max_len %0d)",
        env.trk_out[1].n_packets, env.trk_out[1].max_len));
    chk(idle_in_gap >= 8, $sformatf("Eject input must idle >= 8 cycles inside the packet (saw %0d)", idle_in_gap));
    chk(in4.items.size() == 6 && in3.items.size() == 1 && out1.items.size() == 7, "unexpected handshake counts");
    if (in4.items.size() == 6 && in3.items.size() == 1 && out1.items.size() == 7) begin
      chk(in3.items[0].accept_time < in4.items[3].accept_time,
          "the West flit must have been accepted DURING the gap (before Eject flit 3)");
      for (int i = 0; i < 6; i++) chk(tag_port(out1.items[i].src_id) == 4,
          $sformatf("East output flit %0d is not from Eject: lock broke across the gap", i));
      chk(tag_port(out1.items[6].src_id) == 3, "the West flit must leave East after the whole Eject packet");
    end
  endfunction
endclass

// Rung 9: West and Eject inject 4-flit packets to East in the same cycle. The
// output must show two whole packets (lengths {4,4}, one source each, never
// interleaved) and the loser must have been stalled while the winner held the
// output: exactly one of the two inputs shows valid_in && !ready_in cycles
// (counted on the pins). The lock-stall SVA cover (C_LOCK_STALL) fires too.
class floonoc_rung9_contend_test extends floonoc_pkt_rung_base;
  `uvm_component_utils(floonoc_rung9_contend_test)
  floonoc_flit_rec out1;
  int unsigned     stall [NumPorts];
  function new(string name, uvm_component parent); super.new(name, parent); exp_matched = 8; rung = "RUNG9"; endfunction
  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    out1 = floonoc_flit_rec::type_id::create("out1", this);
  endfunction
  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    env.port[1].mon.out_ap.connect(out1.analysis_export);
  endfunction
  virtual task run_stimulus();
    floonoc_rung9_seq a = floonoc_rung9_seq::type_id::create("a");
    floonoc_rung9_seq b = floonoc_rung9_seq::type_id::create("b");
    virtual floonoc_port_if v3 = env.port[3].drv.vif;
    virtual floonoc_port_if v4 = env.port[4].drv.vif;
    a.src = 3;
    b.src = 4;
    @(posedge env.vsqr.vif.clk);
    fork
      forever begin
        @(posedge v3.clk);
        if (v3.valid_in === 1'b1 && v3.ready_in === 1'b0) stall[3]++;
        if (v4.valid_in === 1'b1 && v4.ready_in === 1'b0) stall[4]++;
      end
    join_none
    fork
      a.start(env.vsqr);
      b.start(env.vsqr);
    join
  endtask
  virtual function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    chk(lens_are(env.trk_out[1], '{4, 4}), $sformatf("East must show exactly two packets of 4 flits (got %0d packets, max_len %0d): interleave?",
        env.trk_out[1].n_packets, env.trk_out[1].max_len));
    chk(only_output(1), "a packet left an output other than East");
    if (out1.items.size() == 8) begin
      for (int i = 1; i < 4; i++) begin
        chk(out1.items[i].src_id == out1.items[0].src_id, $sformatf("flit %0d of the first packet has another source", i));
        chk(out1.items[4 + i].src_id == out1.items[4].src_id, $sformatf("flit %0d of the second packet has another source", i));
      end
      chk(out1.items[4].src_id != out1.items[0].src_id, "both packets came from the same input");
    end else begin
      chk(0, "East did not deliver 8 flits");
    end
    chk((stall[3] > 0) != (stall[4] > 0),
        $sformatf("exactly the losing input must be stalled (West stall cycles=%0d, Eject stall cycles=%0d)", stall[3], stall[4]));
    `uvm_info("RUNG9", $sformatf("stall cycles: West=%0d Eject=%0d", stall[3], stall[4]), UVM_LOW)
  endfunction
endclass

// Rung 10: lying body. Head routes Eject -> East; body flits name West, North
// and South in their dst_id. All four flits must leave East (route lock).
class floonoc_rung10_lying_body_test extends floonoc_pkt_rung_base;
  `uvm_component_utils(floonoc_rung10_lying_body_test)
  floonoc_flit_rec out1;
  function new(string name, uvm_component parent); super.new(name, parent); exp_matched = 4; rung = "RUNG10"; endfunction
  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    out1 = floonoc_flit_rec::type_id::create("out1", this);
  endfunction
  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    env.port[1].mon.out_ap.connect(out1.analysis_export);
  endfunction
  virtual task run_stimulus();
    floonoc_rung10_seq s = floonoc_rung10_seq::type_id::create("s");
    s.start(env.vsqr);
  endtask
  virtual function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    chk(lens_are(env.trk_out[1], '{4}), "East must deliver the whole 4-flit packet");
    chk(only_output(1), "a body flit followed its own dst_id instead of the route lock");
    if (out1.items.size() == 4) begin
      chk(out1.items[0].dst_id == rung_xy(2, 1), "head dst_id changed");
      chk(out1.items[1].dst_id == rung_xy(0, 1) && out1.items[2].dst_id == rung_xy(1, 2) && out1.items[3].dst_id == rung_xy(1, 0),
          "body flits did not carry their lying dst_id on the wire (the stimulus is not lying)");
    end else begin
      chk(0, "East did not deliver 4 flits");
    end
  endfunction
endclass
