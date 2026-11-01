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
