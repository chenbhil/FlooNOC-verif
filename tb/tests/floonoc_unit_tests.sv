// -----------------------------------------------------------------------------
// Unit ladder (tb_top_unit, no DUT). Each rung is one small self-checking
// test that adds one new SystemVerilog/UVM shape over the rung below it.
// scripts/run_ladder.sh unit runs them in order and stops at the first
// failure, which names the shape that broke.
// -----------------------------------------------------------------------------
// Catches the stimulus checker's STIM errors/warnings that a rung PROVOKES on
// purpose: counts them and demotes them to INFO so the run-unit criterion
// (0 UVM_ERROR) still means "nothing unexpected". A rung asserts the counts.
class floonoc_unit_stim_catcher extends uvm_report_catcher;
  int unsigned n_mismatch;   // "stimulus mismatch ..."
  int unsigned n_left;       // "stimulus left unmatched ..."
  int unsigned n_idle;       // warning: checker compared nothing
  int unsigned n_pkt_closure; // PKT error "packet closure" (packet tracker)
  int unsigned n_pkt_contig;  // PKT error "packet contiguity"
  bit          expect_pkt_errs; // a rung sets this when it PROVOKES PKT errors; otherwise they stay errors

  function new(string name = "floonoc_unit_stim_catcher");
    super.new(name);
  endfunction

  function bit has(string s, string sub);
    for (int i = 0; i + sub.len() <= s.len(); i++) begin
      if (s.substr(i, i + sub.len() - 1) == sub) return 1;
    end
    return 0;
  endfunction

  virtual function action_e catch();
    if (get_id() == "STIM") begin
      if (get_severity() == UVM_ERROR) begin
        if (has(get_message(), "stimulus mismatch"))             n_mismatch++;
        else if (has(get_message(), "stimulus left unmatched"))  n_left++;
        else return THROW;
        set_severity(UVM_INFO);
      end else if (get_severity() == UVM_WARNING && has(get_message(), "compared nothing")) begin
        n_idle++;
        set_severity(UVM_INFO);
      end
    end
    if (get_id() == "PKT" && get_severity() == UVM_ERROR && expect_pkt_errs) begin
      if (has(get_message(), "packet closure"))         n_pkt_closure++;
      else if (has(get_message(), "packet contiguity")) n_pkt_contig++;
      else return THROW;
      set_severity(UVM_INFO);
    end
    return THROW;
  endfunction
endclass : floonoc_unit_stim_catcher


class floonoc_unit_test_base extends uvm_test;

  `uvm_component_utils(floonoc_unit_test_base)

  int unsigned n_checks;
  int unsigned n_fail;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void check(bit ok, string what);
    n_checks++;
    if (!ok) begin
      n_fail++;
      `uvm_error("UNIT", {"check failed: ", what})
    end
  endfunction

  // Each rung overrides this.
  virtual task checks();
  endtask

  virtual task run_phase(uvm_phase phase);
    phase.raise_objection(this);
    checks();
    phase.drop_objection(this);
  endtask

  virtual function void report_phase(uvm_phase phase);
    uvm_report_server svr = uvm_report_server::get_server();
    super.report_phase(phase);
    if (svr.get_severity_count(UVM_ERROR) > 0 || svr.get_severity_count(UVM_FATAL) > 0 ||
        n_checks == 0 || n_fail > 0) begin
      `uvm_info("RESULT", "*** TEST FAILED ***", UVM_NONE)
    end else begin
      `uvm_info("RESULT", $sformatf("*** TEST PASSED *** (%0d checks)", n_checks), UVM_NONE)
    end
  endfunction

endclass : floonoc_unit_test_base


// Rung 1: as_flit / from_flit round trip on the base item, both sides.
class floonoc_unit_item_wire_test extends floonoc_unit_test_base;

  `uvm_component_utils(floonoc_unit_item_wire_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function bit contains(string s, string sub);
    for (int i = 0; i + sub.len() <= s.len(); i++) begin
      if (s.substr(i, i + sub.len() - 1) == sub) return 1;
    end
    return 0;
  endfunction

  virtual task checks();
    floonoc_flit_item a, b, c, d;
    flit_t f;
    a = floonoc_flit_item::type_id::create("a");
    a.src_id  = '{x: 2'd3, y: 2'd0, port_id: 1'b1};
    a.dst_id  = '{x: 2'd2, y: 2'd1, port_id: 1'b0};
    a.payload = payload_t'(64'hDEAD_BEEF_0123_4567);
    f = a.as_flit();
    check(f.hdr.last === 1'b1, "as_flit sets hdr.last");
    check(f.hdr.src_id == a.src_id && f.hdr.dst_id == a.dst_id && f.payload == a.payload,
          "as_flit carries src_id, dst_id, payload");
    b = floonoc_flit_item::type_id::create("b");
    b.from_flit(f, 3, /*is_output*/ 1'b0, /*bp*/ 1'b1);
    check(b.same_flit(a), "input-side from_flit gives the same flit");
    check(b.in_port == 3 && !b.is_output_obs && b.backpressured, "input-side observation fields");
    c = floonoc_flit_item::type_id::create("c");
    c.from_flit(f, 2, /*is_output*/ 1'b1, /*bp*/ 1'b0);
    check(c.same_flit(a) && c.out_port == 2 && c.is_output_obs, "output-side from_flit");
    c.payload = c.payload ^ payload_t'(1);
    check(!c.same_flit(a), "same_flit sees a payload difference");
    d = floonoc_flit_item::type_id::create("d");
    d.from_flit(f, 2, /*is_output*/ 1'b1, /*bp*/ 1'b0, "R7");
    check(d.port_name == "R7", "from_flit stores the port label");
    check(contains(d.convert2string(), "out=2(R7)"), "convert2string prints the port label");
    // multi-flit fields: last is a wire field, the bookkeeping is not
    check(a.last === 1'b1 && a.pkt_len == 1 && a.flit_idx == 0 && a.pkt_id == 0 && a.pre_gap == 0,
          "defaults: last=1, single-flit packet, no gap");
    check(!contains(a.convert2string(), "[") && !contains(c.convert2string(), "["),
          "convert2string of a single-flit packet prints no packet marker");
    a.last = 1'b0;
    f = a.as_flit();
    check(f.hdr.last === 1'b0, "as_flit writes last = 0");
    b.from_flit(f, 3, 1'b0, 1'b0);
    check(b.last === 1'b0 && !b.same_flit(c), "from_flit reads last = 0; same_flit sees the last difference");
    check(contains(b.convert2string(), "[!L]"), "observed non-last flit is marked");
    a.pkt_len = 3; a.flit_idx = 0;
    check(contains(a.convert2string(), "[H]"), "head marker");
    a.flit_idx = 1;
    check(contains(a.convert2string(), "[B]"), "body marker");
    a.flit_idx = 2; a.last = 1'b1;
    check(contains(a.convert2string(), "[L]"), "last marker");
    // bookkeeping is not part of identity
    c.src_id = a.src_id; c.dst_id = a.dst_id; c.payload = a.payload; c.last = 1'b1;
    a.pkt_id = 9; a.pre_gap = 4;
    check(a.same_flit(c), "same_flit ignores pkt_id/flit_idx/pkt_len/pre_gap");
  endtask

endclass : floonoc_unit_item_wire_test


// Rung 2: clone() is a full copy, for the base class and through the router
// subclass (catches a missing super.do_copy call).
class floonoc_unit_item_copy_test extends floonoc_unit_test_base;

  `uvm_component_utils(floonoc_unit_item_copy_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual task checks();
    floonoc_flit_item        a, ac;
    floonoc_router_flit_item r, rc;
    uvm_object               o;
    a = floonoc_flit_item::type_id::create("a");
    a.src_id = '{x: 2'd1, y: 2'd2, port_id: 1'b1};
    a.dst_id = '{x: 2'd3, y: 2'd0, port_id: 1'b0};
    a.payload = payload_t'(64'h1111_2222_3333_4444);
    a.in_port = 3; a.out_port = 1; a.is_output_obs = 1; a.backpressured = 1;
    a.accept_time = 120; a.obs_time = 170; a.port_name = "R7";
    a.last = 1'b0; a.pkt_id = 7; a.flit_idx = 2; a.pkt_len = 5; a.pre_gap = 3;
    a.dst_override_en = 1'b1; a.dst_override = '{x: 2'd1, y: 2'd1, port_id: 1'b0};
    $cast(ac, a.clone());
    check(ac.same_flit(a), "base clone keeps identity");
    check(ac.in_port == 3 && ac.out_port == 1 && ac.is_output_obs && ac.backpressured,
          "base clone keeps observation fields");
    check(ac.accept_time == 120 && ac.obs_time == 170, "base clone keeps timestamps");
    check(ac.port_name == "R7", "base clone keeps the observed port's label");
    check(ac.last === 1'b0 && ac.pkt_id == 7 && ac.flit_idx == 2 && ac.pkt_len == 5 && ac.pre_gap == 3,
          "base clone keeps last and the packet bookkeeping");
    check(ac.dst_override_en && ac.dst_override == a.dst_override, "base clone keeps the dst override");
    r = floonoc_router_flit_item::type_id::create("r");
    r.src_port = 2; r.dst_x = 2'd1; r.dst_y = 2'd3; r.payload = payload_t'(64'h55);
    r.fill_wire();
    r.last = 1'b0; r.pkt_id = 4; r.flit_idx = 1; r.pkt_len = 2; r.pre_gap = 2;
    o = r.clone();
    check($cast(rc, o), "clone of a router item is a router item");
    if (rc != null) begin
      check(rc.src_port == 2 && rc.dst_x == 2'd1 && rc.dst_y == 2'd3, "router clone keeps its own fields");
      check(rc.same_flit(r) && rc.in_port == 2, "router clone keeps base fields");
      check(rc.last === 1'b0 && rc.pkt_id == 4 && rc.flit_idx == 1 && rc.pkt_len == 2 && rc.pre_gap == 2,
            "router clone keeps last and the packet bookkeeping");
    end
    check(r.same_flit(rc), "same_flit across clone");
    begin
      // Equal values, different types: compare() must fail (UVM type check),
      // which is why identity goes through same_flit().
      floonoc_flit_item b2 = floonoc_flit_item::type_id::create("b2");
      b2.copy(r);   // not used for the check below; plain base item with r's values
      b2.set_name("b2");
      check(r.same_flit(b2) && !r.compare(b2), "equal values, different types: same_flit true, compare() false");
      check(ac.compare(a), "compare() of two equal base items is true");
    end
    // prepare() (the driver's hook) fills the wire fields of a directed item
    // that never called fill_wire(), and calling it twice is harmless.
    begin
      floonoc_router_flit_item d = floonoc_router_flit_item::type_id::create("d");
      d.src_port = 3; d.dst_x = 2'd2; d.dst_y = 2'd1;
      d.prepare(); d.prepare();
      check(d.in_port == 3 && d.src_id == port_tag(3) && d.dst_id.x == 2'd2 && d.dst_id.y == 2'd1,
            "prepare() fills wire fields, idempotent");
    end
  endtask

endclass : floonoc_unit_item_copy_test


// Rung 3: router item randomize — legality constraints hold and
// post_randomize fills the wire fields from the stimulus fields.
class floonoc_unit_router_item_rand_test extends floonoc_unit_test_base;

  `uvm_component_utils(floonoc_unit_router_item_rand_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual task checks();
    floonoc_router_flit_item r;
    int unsigned seen_src [NumPorts];
    r = floonoc_router_flit_item::type_id::create("r");
    repeat (200) begin
      check(r.randomize() == 1, "randomize succeeds");
      check(r.src_port < NumPorts, "src_port in range");
      check(!(r.src_port == 32'(Eject) && 32'(r.dst_x) == RouterX && 32'(r.dst_y) == RouterY),
            "Eject input never targets this router");
      check(!(r.src_port == 32'(North) && 32'(r.dst_x) != RouterX), "North input already X-resolved");
      check(!(r.src_port == 32'(North) && 32'(r.dst_y) >  RouterY), "North input never routes back North (y)");
      check(!(r.src_port == 32'(East)  && 32'(r.dst_x) >  RouterX), "East input never routes back East");
      check(!(r.src_port == 32'(South) && 32'(r.dst_x) != RouterX), "South input already X-resolved");
      check(!(r.src_port == 32'(South) && 32'(r.dst_y) <  RouterY), "South input never routes back South (y)");
      check(!(r.src_port == 32'(West)  && 32'(r.dst_x) <  RouterX), "West input never routes back West");
      check(r.in_port == r.src_port && r.src_id == port_tag(r.src_port), "post_randomize fills in_port and src_id");
      check(r.dst_id.x == r.dst_x && r.dst_id.y == r.dst_y && r.dst_id.port_id == '0,
            "post_randomize fills dst_id");
      seen_src[r.src_port]++;
    end
    foreach (seen_src[p]) check(seen_src[p] > 0, $sformatf("src_port %0d drawn at least once", p));
  endtask

endclass : floonoc_unit_router_item_rand_test


// Rung 4: stimulus checker fed hand-made writes. Four independent checkers:
// in order, observed-first, a mismatch (STIM error demoted to info and
// counted), and a leftover.
class floonoc_unit_stim_checker_test extends floonoc_unit_test_base;

  `uvm_component_utils(floonoc_unit_stim_checker_test)

  floonoc_stim_checker chk_ok, chk_obs_first, chk_bad, chk_left;
  floonoc_unit_stim_catcher catcher;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    chk_ok        = floonoc_stim_checker::type_id::create("chk_ok", this);
    chk_obs_first = floonoc_stim_checker::type_id::create("chk_obs_first", this);
    chk_bad       = floonoc_stim_checker::type_id::create("chk_bad", this);
    chk_left      = floonoc_stim_checker::type_id::create("chk_left", this);
    catcher       = new("catcher");
    uvm_report_cb::add(null, catcher);
  endfunction

  // The checkers' own check_phase (leftover error, idle warning) runs before
  // this test's (children first), so the counts are final here.
  virtual function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    check(catcher.n_mismatch == 1, "exactly one stimulus-mismatch error reported (chk_bad)");
    check(catcher.n_left == 1, "exactly one leftover error reported by check_phase (chk_left)");
    check(catcher.n_idle == 1, "exactly one idle-checker warning (chk_left compared nothing)");
  endfunction

  function floonoc_flit_item mk(int unsigned dx, int unsigned dy, longint unsigned pl);
    floonoc_flit_item t = floonoc_flit_item::type_id::create("t");
    t.src_id  = port_tag(4);
    t.dst_id  = '{x: x_bits_t'(dx), y: y_bits_t'(dy), port_id: '0};
    t.payload = payload_t'(pl);
    t.in_port = 4;
    return t;
  endfunction

  virtual task checks();
    chk_ok.write_stim_exp(mk(2, 1, 1));
    chk_ok.write_stim_obs(mk(2, 1, 1));
    chk_ok.write_stim_exp(mk(0, 1, 2));
    chk_ok.write_stim_obs(mk(0, 1, 2));
    check(chk_ok.n_checked == 2 && chk_ok.n_bad == 0 && chk_ok.n_unmatched() == 0, "in-order match");

    chk_obs_first.write_stim_obs(mk(1, 2, 3));
    check(chk_obs_first.n_unmatched() == 1, "observed-first waits");
    chk_obs_first.write_stim_exp(mk(1, 2, 3));
    check(chk_obs_first.n_checked == 1 && chk_obs_first.n_bad == 0, "observed-first then matched");

    chk_bad.write_stim_exp(mk(2, 1, 4));
    chk_bad.write_stim_obs(mk(1, 2, 4));   // x/y swapped on the wire
    check(chk_bad.n_checked == 1 && chk_bad.n_bad == 1, "mismatch detected");

    chk_left.write_stim_exp(mk(2, 1, 5));
    check(chk_left.n_unmatched() == 1, "leftover counted");
  endtask

endclass : floonoc_unit_stim_checker_test


// Rung 5: xy_out_port against a hand-written table, corner and interior.
class floonoc_unit_xy_model_test extends floonoc_unit_test_base;

  `uvm_component_utils(floonoc_unit_xy_model_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void row(int unsigned cx, int unsigned cy, int unsigned dx, int unsigned dy,
                    route_direction_e exp);
    xy_id_t d = '{x: x_bits_t'(dx), y: y_bits_t'(dy), port_id: '0};
    route_direction_e got = xy_out_port(cx, cy, d);
    check(got == exp, $sformatf("at (%0d,%0d) to (%0d,%0d): got %s, want %s",
                                cx, cy, dx, dy, dir_name(32'(got)), dir_name(32'(exp))));
  endfunction

  virtual task checks();
    // interior (1,1)
    row(1, 1, 1, 1, Eject); row(1, 1, 2, 1, East);  row(1, 1, 0, 1, West);
    row(1, 1, 1, 2, North); row(1, 1, 1, 0, South);
    row(1, 1, 3, 0, East);  row(1, 1, 0, 3, West);   // X resolved before Y
    // corner (0,0)
    row(0, 0, 0, 0, Eject); row(0, 0, 1, 0, East);   row(0, 0, 0, 1, North); row(0, 0, 3, 3, East);
    // far corner (3,3)
    row(3, 3, 3, 3, Eject); row(3, 3, 2, 3, West);   row(3, 3, 3, 2, South); row(3, 3, 0, 0, West);
    // router-bench wrapper agrees at (RouterX, RouterY)
    check(exp_out_port('{x: x_bits_t'(2), y: y_bits_t'(1), port_id: '0}) ==
          xy_out_port(RouterX, RouterY, '{x: x_bits_t'(2), y: y_bits_t'(1), port_id: '0}),
          "exp_out_port == xy_out_port at the router position");
  endtask

endclass : floonoc_unit_xy_model_test


// Rung 6: per-port virtual interfaces set from a generate loop at time 0 are
// found in build_phase, and writes through one do not reach another.
class floonoc_unit_port_vif_test extends floonoc_unit_test_base;

  `uvm_component_utils(floonoc_unit_port_vif_test)

  virtual floonoc_port_if v [3];

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    foreach (v[p]) begin
      if (!uvm_config_db#(virtual floonoc_port_if)::get(this, $sformatf("probe_%0d", p), "port_vif", v[p])) begin
        `uvm_fatal("UNIT", $sformatf("port_vif for probe_%0d not found", p))
      end
    end
  endfunction

  virtual task checks();
    v[0].valid_in = 1'b1;
    v[1].valid_in = 1'b0;
    v[2].valid_in = 1'b0;
    #1;
    check(v[0].valid_in === 1'b1 && v[1].valid_in === 1'b0 && v[2].valid_in === 1'b0, "writes stay on their port");
    v[2].valid_in = 1'b1;
    #1;
    check(v[0].valid_in === 1'b1 && v[1].valid_in === 1'b0 && v[2].valid_in === 1'b1, "second write independent");
  endtask

endclass : floonoc_unit_port_vif_test



// Rung 7 / 7b: one ACTIVE port agent on a DUT-less loopback port (tb_top_unit's
// loop_if responder: random ready_in with multi-cycle stalls, accepted flits
// looped back on the output side with valid held until ready_out). Exercises
// driver, monitor, stimulus checker and send sequence together, in a UVM tree.
`uvm_analysis_imp_decl(_lb_in)
`uvm_analysis_imp_decl(_lb_out)

class floonoc_unit_loopback_test extends floonoc_unit_test_base;

  `uvm_component_utils(floonoc_unit_loopback_test)

  localparam int unsigned N    = 24;
  localparam int unsigned Port = 4;   // Eject

  uvm_analysis_imp_lb_in  #(floonoc_flit_item, floonoc_unit_loopback_test) in_imp;
  uvm_analysis_imp_lb_out #(floonoc_flit_item, floonoc_unit_loopback_test) out_imp;

  floonoc_port_agent        agt;
  floonoc_unit_stim_catcher catcher;
  floonoc_flit_item         got_in[$];
  floonoc_flit_item         got_out[$];
  int unsigned              n_bp_in;

  // 7b overrides: drive the Nth flit with x/y swapped on the wire.
  int corrupt_idx = -1;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    in_imp  = new("in_imp", this);
    out_imp = new("out_imp", this);
  endfunction

  function void write_lb_in(floonoc_flit_item t);
    got_in.push_back(t);
    if (t.backpressured) n_bp_in++;
  endfunction

  function void write_lb_out(floonoc_flit_item t);
    got_out.push_back(t);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    uvm_config_db#(int unsigned)::set(this, "lb_agt", "port_idx", Port);
    uvm_config_db#(uvm_active_passive_enum)::set(this, "lb_agt", "is_active", UVM_ACTIVE);
    uvm_config_db#(xy_id_t)::set(this, "lb_agt.mon", "exp_src_id", port_tag(Port));
    if (corrupt_idx >= 0) uvm_config_db#(int)::set(this, "lb_agt.drv", "corrupt_encode_idx", corrupt_idx);
    agt     = floonoc_port_agent::type_id::create("lb_agt", this);
    catcher = new("catcher");
    uvm_report_cb::add(null, catcher);
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    agt.mon.in_ap.connect(in_imp);
    agt.mon.out_ap.connect(out_imp);
  endfunction

  virtual task checks();
    floonoc_port_send_seq    seq;
    floonoc_router_flit_item it[$];
    floonoc_router_flit_item r;
    seq = floonoc_port_send_seq::type_id::create("seq");
    repeat (N) begin
      r = floonoc_router_flit_item::type_id::create("r");
      // x != y so a swapped-x/y fault (7b) always changes the header
      if (!r.randomize() with { src_port == Port; dst_x != dst_y; }) begin
        `uvm_fatal("UNIT", "randomize failed")
      end
      it.push_back(r);
      seq.items.push_back(r);
    end
    seq.start(agt.sqr);
    repeat (400) begin
      if (got_out.size() >= N) break;
      #10;
    end

    check(agt.stim_chk.n_checked == N, $sformatf("stim_chk compared %0d flits, want %0d", agt.stim_chk.n_checked, N));
    check(got_in.size() == N, $sformatf("monitor saw %0d input handshakes, want %0d", got_in.size(), N));
    check(got_out.size() == N, $sformatf("monitor saw %0d output handshakes, want %0d", got_out.size(), N));
    check(n_bp_in > 0, "monitor saw at least one backpressured input handshake");
    if (corrupt_idx < 0) begin
      check(agt.stim_chk.n_bad == 0, "stim_chk found no mismatch");
      check(catcher.n_mismatch == 0, "no STIM error reported");
      foreach (it[i]) begin
        if (i < got_out.size()) check(got_out[i].same_flit(it[i]), $sformatf("looped-back flit %0d matches the sent one, in order", i));
      end
    end else begin
      check(agt.stim_chk.n_bad == 1, $sformatf("stim_chk found exactly one mismatch (got %0d)", agt.stim_chk.n_bad));
      check(catcher.n_mismatch == 1, "exactly one STIM mismatch error was reported (and caught)");
      foreach (it[i]) begin
        if (i < got_out.size()) begin
          if (i == corrupt_idx) check(!got_out[i].same_flit(it[i]), "corrupted flit differs from intent on the wire");
          else                  check(got_out[i].same_flit(it[i]), $sformatf("looped-back flit %0d matches the sent one, in order", i));
        end
      end
    end
  endtask

endclass : floonoc_unit_loopback_test


class floonoc_unit_loopback_corrupt_test extends floonoc_unit_loopback_test;

  `uvm_component_utils(floonoc_unit_loopback_corrupt_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
    corrupt_idx = 3;
  endfunction

endclass : floonoc_unit_loopback_corrupt_test


// -----------------------------------------------------------------------------
// Rungs 9-12: packets on the loopback port. One base class, four scenarios.
// Two packet trackers (input side, output side of the loopback) watch the
// same agent; the stimulus checker compares intent with the wire.
// -----------------------------------------------------------------------------
class floonoc_unit_packet_test extends floonoc_unit_test_base;

  `uvm_component_utils(floonoc_unit_packet_test)

  localparam int unsigned Port = 4;   // Eject

  uvm_analysis_imp_lb_in  #(floonoc_flit_item, floonoc_unit_packet_test) in_imp;
  uvm_analysis_imp_lb_out #(floonoc_flit_item, floonoc_unit_packet_test) out_imp;

  floonoc_port_agent        agt;
  floonoc_packet_tracker    trk_in, trk_out;
  floonoc_unit_stim_catcher catcher;
  floonoc_flit_item         got_in[$];
  floonoc_flit_item         got_out[$];
  int unsigned              exp_flits;   // flits the scenario sends
  int                       drop_idx = -1;
  bit                       expect_pkt_errs;   // droplast rung only
  realtime                  period;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    in_imp  = new("in_imp", this);
    out_imp = new("out_imp", this);
  endfunction

  function void write_lb_in(floonoc_flit_item t);
    got_in.push_back(t);
  endfunction

  function void write_lb_out(floonoc_flit_item t);
    got_out.push_back(t);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    uvm_config_db#(int unsigned)::set(this, "lb_agt", "port_idx", Port);
    uvm_config_db#(uvm_active_passive_enum)::set(this, "lb_agt", "is_active", UVM_ACTIVE);
    uvm_config_db#(xy_id_t)::set(this, "lb_agt.mon", "exp_src_id", port_tag(Port));
    if (drop_idx >= 0) uvm_config_db#(int)::set(this, "lb_agt.drv", "drop_last_idx", drop_idx);
    agt     = floonoc_port_agent::type_id::create("lb_agt", this);
    trk_in  = floonoc_packet_tracker::type_id::create("trk_in", this);
    trk_out = floonoc_packet_tracker::type_id::create("trk_out", this);
    catcher = new("catcher");
    catcher.expect_pkt_errs = expect_pkt_errs;
    uvm_report_cb::add(null, catcher);
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    agt.mon.in_ap.connect(in_imp);
    agt.mon.out_ap.connect(out_imp);
    agt.mon.in_ap.connect(trk_in.analysis_export);
    agt.mon.out_ap.connect(trk_out.analysis_export);
  endfunction

  function floonoc_router_flit_item mk_proto();
    floonoc_router_flit_item r = floonoc_router_flit_item::type_id::create("proto");
    if (!r.randomize() with { src_port == Port; dst_x != dst_y; }) `uvm_fatal("UNIT", "randomize failed")
    return r;
  endfunction

  function floonoc_packet_seq mk_pkt(int unsigned len, bit no_lock = 0);
    floonoc_packet_seq ps = floonoc_packet_seq::type_id::create("ps");
    ps.proto   = mk_proto();
    ps.len     = len;
    ps.no_lock = no_lock;
    return ps;
  endfunction

  function bit lens_are(floonoc_packet_tracker t, int unsigned want[$]);
    if (t.pkt_lens.size() != want.size()) return 0;
    foreach (want[i]) if (t.pkt_lens[i] != want[i]) return 0;
    return 1;
  endfunction

  // Scenario hooks.
  virtual task scenario();
  endtask
  virtual task verify();
  endtask

  virtual task checks();
    // one clock period, measured on the loopback clock
    realtime t0;
    @(posedge agt.drv.vif.clk);
    t0 = $realtime;
    @(posedge agt.drv.vif.clk);
    period = $realtime - t0;
    trk_in.clk_period  = period;
    trk_out.clk_period = period;
    scenario();
    repeat (600) begin
      if (got_out.size() >= exp_flits) break;
      #10;
    end
    #50;
    check(got_in.size() == exp_flits && got_out.size() == exp_flits,
          $sformatf("monitor saw %0d in / %0d out handshakes, want %0d", got_in.size(), got_out.size(), exp_flits));
    verify();
  endtask

endclass : floonoc_unit_packet_test


// Rung 9: packets through the packet sequence: a 3-flit packet, a 1-flit
// packet through the same sequence, and two concurrent locked packets that
// must not interleave. Trackers on both sides count them.
class floonoc_unit_packet_loopback_test extends floonoc_unit_packet_test;

  `uvm_component_utils(floonoc_unit_packet_loopback_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
    exp_flits = 3 + 1 + 3 + 2;
  endfunction

  virtual task scenario();
    floonoc_packet_seq a, b, c, d;
    a = mk_pkt(3);
    a.start(agt.sqr);
    c = mk_pkt(1);
    c.start(agt.sqr);
    // two locked packets from two sequences on one sequencer
    b = mk_pkt(3);
    d = mk_pkt(2);
    fork
      b.start(agt.sqr);
      d.start(agt.sqr);
    join
  endtask

  virtual task verify();
    int unsigned want[$] = '{3, 1, 3, 2};
    int unsigned want2[$] = '{3, 1, 2, 3};
    check(trk_in.n_packets == 4 && trk_out.n_packets == 4,
          $sformatf("trackers closed %0d / %0d packets, want 4", trk_in.n_packets, trk_out.n_packets));
    check(trk_in.n_multi == 3 && trk_out.n_multi == 3, "three multi-flit packets");
    check(trk_in.max_len == 3 && trk_out.max_len == 3, "max length 3");
    check(trk_in.n_gapped == 0, $sformatf("no gap requested: no input packet is gapped (got %0d)", trk_in.n_gapped));
    check(got_in[1].idle_before == 0 && got_in[2].idle_before == 0,
          "body flits of the first packet have no idle cycle before them");
    check(lens_are(trk_in, want) || lens_are(trk_in, want2), "input packet lengths atomic: {3,1,3,2} or {3,1,2,3}");
    check(lens_are(trk_out, want) || lens_are(trk_out, want2), "output packet lengths atomic");
    check(got_in[0].last === 1'b0 && got_in[1].last === 1'b0 && got_in[2].last === 1'b1, "wire last: 0,0,1");
    check(got_in[3].last === 1'b1, "single-flit packet has last = 1");
    check(got_in[0].dst_id == got_in[1].dst_id && got_in[1].dst_id == got_in[2].dst_id,
          "body flits repeat the head's dst_id");
    check(agt.stim_chk.n_checked == exp_flits && agt.stim_chk.n_bad == 0, "stim_chk: wire equals intent");
    check(catcher.n_mismatch == 0 && catcher.n_pkt_closure == 0 && catcher.n_pkt_contig == 0, "no error provoked");
    foreach (got_out[i]) check(got_out[i].same_flit(got_in[i]), $sformatf("loopback flit %0d equals the input", i));
  endtask

endclass : floonoc_unit_packet_loopback_test


// Rung 10: an explicit idle gap inside a packet: the driver holds valid low
// for pre_gap cycles before flit 2, and the tracker marks the packet gapped.
class floonoc_unit_packet_gap_test extends floonoc_unit_packet_test;

  `uvm_component_utils(floonoc_unit_packet_gap_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
    exp_flits = 4 + 2;
  endfunction

  virtual task scenario();
    floonoc_packet_seq a, b;
    a = mk_pkt(4);
    a.gaps = '{0, 0, 3, 0};
    a.start(agt.sqr);
    // second packet: random gaps from gap_pct (only bounds are asserted)
    b = mk_pkt(2);
    b.gap_pct = 100;
    b.start(agt.sqr);
  endtask

  virtual task verify();
    int unsigned want[$] = '{4, 2};
    check(lens_are(trk_in, want) && lens_are(trk_out, want), "packet lengths {4,2} on both sides");
    // wire-measured idle cycles (monitor's idle_before), not handshake spacing
    check(got_in[1].idle_before == 0 && got_in[3].idle_before == 0,
          "ungapped body flits of the first packet have 0 idle cycles on the input side");
    check(got_in[2].idle_before == 3,
          $sformatf("flit 2 follows exactly the requested 3 idle cycles on the input side (got %0d)", got_in[2].idle_before));
    check(got_in[4].idle_before == 0, "head of the second packet follows back to back");
    check(got_in[5].idle_before >= 1 && got_in[5].idle_before <= 3,
          $sformatf("gap_pct=100 gaps the body flit by 1..3 idle cycles (got %0d)", got_in[5].idle_before));
    check(got_out[2].idle_before >= 1, "the gap is visible on the output side too");
    check(trk_in.n_gapped == 2 && trk_out.n_gapped >= 1,
          $sformatf("both input packets gapped (in %0d, out %0d)", trk_in.n_gapped, trk_out.n_gapped));
    check(agt.stim_chk.n_checked == exp_flits && agt.stim_chk.n_bad == 0, "stim_chk: wire equals intent");
    check(catcher.n_mismatch == 0 && catcher.n_pkt_closure == 0 && catcher.n_pkt_contig == 0, "no error provoked");
  endtask

endclass : floonoc_unit_packet_gap_test


// Rung 11 (negative): the driver drops hdr.last on the third flit of a 3-flit
// packet. The stimulus checker reports a mismatch and both trackers report
// an unclosed packet; the rung catches and counts them.
class floonoc_unit_packet_droplast_test extends floonoc_unit_packet_test;

  `uvm_component_utils(floonoc_unit_packet_droplast_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
    exp_flits = 3;
    drop_idx  = 2;
    expect_pkt_errs = 1;
  endfunction

  virtual task scenario();
    floonoc_packet_seq a = mk_pkt(3);
    a.start(agt.sqr);
  endtask

  virtual task verify();
    check(got_in[2].last === 1'b0, "the wire carried last = 0 on the final flit");
    check(trk_in.n_packets == 0 && trk_in.packet_open() && trk_out.packet_open(), "both trackers hold an open packet");
    check(agt.stim_chk.n_bad == 1, $sformatf("stim_chk found exactly one mismatch (got %0d)", agt.stim_chk.n_bad));
  endtask

  // Provoked errors land in the checkers' own check_phase, which runs before
  // this test's (children first), so the catcher counts are final here.
  virtual function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    check(catcher.n_mismatch == 1, "one stimulus mismatch reported (and caught)");
    check(catcher.n_pkt_closure == 2, $sformatf("two packet-closure errors reported (and caught), got %0d", catcher.n_pkt_closure));
    check(catcher.n_pkt_contig == 0, "no contiguity error");
  endfunction

endclass : floonoc_unit_packet_droplast_test


// Rung 12 (negative): the same two packets as rung 9 but both sequences skip
// the lock. The sequencer interleaves their flits; the tracker sees lengths
// that are neither {3,2} nor {2,3}, so the lock demonstrably matters.
class floonoc_unit_packet_interleave_test extends floonoc_unit_packet_test;

  `uvm_component_utils(floonoc_unit_packet_interleave_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
    exp_flits = 3 + 2;
  endfunction

  virtual task scenario();
    floonoc_packet_seq a, b;
    a = mk_pkt(3, /*no_lock*/ 1);
    b = mk_pkt(2, /*no_lock*/ 1);
    fork
      a.start(agt.sqr);
      b.start(agt.sqr);
    join
  endtask

  virtual task verify();
    int unsigned ok1[$] = '{3, 2};
    int unsigned ok2[$] = '{2, 3};
    int unsigned total;
    foreach (trk_out.pkt_lens[i]) total += trk_out.pkt_lens[i];
    check(total == 5, "tracker accounts for all five flits");
    check(!lens_are(trk_out, ok1) && !lens_are(trk_out, ok2),
          $sformatf("interleaving visible to the tracker: lengths are not {3,2}/{2,3} (got %0d packets)", trk_out.n_packets));
    check(!lens_are(trk_in, ok1) && !lens_are(trk_in, ok2), "same on the input side");
    check(agt.stim_chk.n_bad == 0, "stimulus itself is intact (every flit matches its intent)");
  endtask

endclass : floonoc_unit_packet_interleave_test


// Rung 13: lying body. A 3-flit packet whose body flits carry a different
// dst_id than the head. The input monitor must see the head's own dst_id on
// flit 0 and each override on its own flit; the stimulus checker (intent is
// cloned after the driver applied the override) must stay clean. A driver
// that ignores dst_override_en, or a sequence index off by one, fails.
class floonoc_unit_packet_lie_test extends floonoc_unit_packet_test;

  `uvm_component_utils(floonoc_unit_packet_lie_test)

  xy_id_t head_dst, lie1, lie2;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    exp_flits = 3 + 2;
  endfunction

  virtual task scenario();
    floonoc_packet_seq       a, b;
    floonoc_router_flit_item p;
    a = mk_pkt(3);
    if (!$cast(p, a.proto)) `uvm_fatal("UNIT", "proto is not a router item")
    p.dst_x = 2'd1; p.dst_y = 2'd2;
    head_dst = '{x: 2'd1, y: 2'd2, port_id: 1'b0};
    lie1     = '{x: 2'd3, y: 2'd0, port_id: 1'b0};
    lie2     = '{x: 2'd0, y: 2'd3, port_id: 1'b0};
    a.body_dst = '{lie1, lie2};
    a.start(agt.sqr);
    // reused proto: the override must NOT leak into the next packet
    b = floonoc_packet_seq::type_id::create("b");
    b.proto = a.proto;
    b.len   = 2;
    b.start(agt.sqr);
  endtask

  virtual task verify();
    check(got_in[0].dst_id == head_dst, "head carries the head's dst_id");
    check(got_in[1].dst_id == lie1, "body flit 1 carries body_dst[0]");
    check(got_in[2].dst_id == lie2, "body flit 2 carries body_dst[1]");
    check(got_in[3].dst_id == head_dst && got_in[4].dst_id == head_dst,
          "a reused proto carries no stale override into the next packet");
    check(agt.stim_chk.n_checked == exp_flits && agt.stim_chk.n_bad == 0, "stim_chk: wire equals intent");
    check(trk_in.n_packets == 2 && trk_in.pkt_lens[0] == 3 && trk_in.pkt_lens[1] == 2, "packets {3,2}");
    check(catcher.n_mismatch == 0 && catcher.n_pkt_closure == 0 && catcher.n_pkt_contig == 0, "no error provoked");
  endtask

endclass : floonoc_unit_packet_lie_test


// Rung 14 (negative, zero time): the tracker's contiguity check is live.
// Synthetic items straight into write(): a head with last = 0 and a following
// flit with a different src_id raise exactly one PKT contiguity error
// (caught and counted); a same-source packet raises none; reset() drops an
// open packet so check_phase stays quiet.
class floonoc_unit_packet_contig_test extends floonoc_unit_test_base;

  `uvm_component_utils(floonoc_unit_packet_contig_test)

  floonoc_packet_tracker    trk, trk2;
  floonoc_unit_stim_catcher catcher;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    trk     = floonoc_packet_tracker::type_id::create("trk", this);
    trk2    = floonoc_packet_tracker::type_id::create("trk2", this);
    catcher = new("catcher");
    catcher.expect_pkt_errs = 1;
    uvm_report_cb::add(null, catcher);
  endfunction

  function floonoc_flit_item mk(int unsigned sx, bit last);
    floonoc_flit_item t = floonoc_flit_item::type_id::create("t");
    t.src_id = '{x: x_bits_t'(sx), y: y_bits_t'(0), port_id: 1'b0};
    t.last   = last;
    return t;
  endfunction

  virtual task checks();
    trk.write(mk(1, 0));
    check(catcher.n_pkt_contig == 0 && trk.packet_open(), "same-source head opens a packet, no error");
    trk.write(mk(2, 1));   // different src_id inside the packet
    check(catcher.n_pkt_contig == 1, $sformatf("exactly one contiguity error (got %0d)", catcher.n_pkt_contig));
    check(trk.n_packets == 1 && !trk.packet_open(), "the packet still closes");
    trk.write(mk(1, 0)); trk.write(mk(1, 1));
    check(catcher.n_pkt_contig == 1 && trk.n_packets == 2, "a same-source packet adds no error");
    trk2.write(mk(1, 0));
    check(trk2.packet_open(), "open packet");
    trk2.reset();
    check(!trk2.packet_open(), "reset() clears the open packet (check_phase stays quiet)");
  endtask

  virtual function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    check(catcher.n_pkt_closure == 0, "no closure error (trk2 was reset, trk closed)");
  endfunction

endclass : floonoc_unit_packet_contig_test
