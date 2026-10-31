// -----------------------------------------------------------------------------
// Unit ladder (tb_top_unit, no DUT). Each rung is one small self-checking
// test that adds one new SystemVerilog/UVM shape over the rung below it.
// scripts/run_ladder.sh unit runs them in order and stops at the first
// failure, which names the shape that broke.
// -----------------------------------------------------------------------------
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

  virtual task checks();
    floonoc_flit_item a, b, c;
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
    a.accept_time = 120; a.obs_time = 170;
    $cast(ac, a.clone());
    check(ac.same_flit(a), "base clone keeps identity");
    check(ac.in_port == 3 && ac.out_port == 1 && ac.is_output_obs && ac.backpressured,
          "base clone keeps observation fields");
    check(ac.accept_time == 120 && ac.obs_time == 170, "base clone keeps timestamps");
    r = floonoc_router_flit_item::type_id::create("r");
    r.src_port = 2; r.dst_x = 2'd1; r.dst_y = 2'd3; r.payload = payload_t'(64'h55);
    r.fill_wire();
    o = r.clone();
    check($cast(rc, o), "clone of a router item is a router item");
    if (rc != null) begin
      check(rc.src_port == 2 && rc.dst_x == 2'd1 && rc.dst_y == 2'd3, "router clone keeps its own fields");
      check(rc.same_flit(r) && rc.in_port == 2, "router clone keeps base fields");
    end
    check(r.same_flit(rc) && !r.compare(a), "same_flit across classes; compare() of different types fails");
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
      check(!(r.src_port == 32'(East)  && 32'(r.dst_x) >  RouterX), "East input never routes back East");
      check(!(r.src_port == 32'(South) && 32'(r.dst_x) != RouterX), "South input already X-resolved");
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

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    chk_ok        = floonoc_stim_checker::type_id::create("chk_ok", this);
    chk_obs_first = floonoc_stim_checker::type_id::create("chk_obs_first", this);
    chk_bad       = floonoc_stim_checker::type_id::create("chk_bad", this);
    chk_left      = floonoc_stim_checker::type_id::create("chk_left", this);
  endfunction

  virtual function void end_of_elaboration_phase(uvm_phase phase);
    chk_bad.set_report_severity_id_override(UVM_ERROR, "STIM", UVM_INFO);
    chk_left.set_report_severity_id_override(UVM_ERROR, "STIM", UVM_INFO);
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
