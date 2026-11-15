// -----------------------------------------------------------------------------
// Mesh stimulus item: one FLIT (hdr.last = 1 by default, i.e. a single-flit
// packet; floonoc_packet_seq clones it into the head and body flits of a
// multi-flit packet, see the shared floonoc_flit_item) injected at router
// src_router's Eject port for router dst_router. The stimulus fields describe
// the packet's HEAD; a lying body's wire dst_id comes from dst_override.
//
// Extends the shared wire-level floonoc_flit_item. The stimulus fields are
// router INDICES (the constraint stays solver-trivial: no % or / in the
// solver). prepare() derives the wire fields from them: src_id/dst_id = the
// routers' node IDs (port_id 0) and in_port = src_router, because in the mesh
// a port agent's port_idx IS its router index. The driver calls prepare()
// before encoding; post_randomize() calls it too.
//
// Observed items are BASE items built by the port monitors. Mesh code never
// reads router indices off item fields: it derives them from the wire IDs
// (floo_tb_mesh_pkg::router_of / id_in_mesh / hops_between), so an observed
// item never needs a $cast (spec Section 6).
//
// Intermediate hops stay legal automatically. floo_router ties off the
// N/S-input -> E/W-output crossbar cells under XYRouteOpt
// (hw/floo_router.sv:349-353) and asserts XYDirectionNotAllowed on them
// (:515). Dimension-order XY routing resolves X completely before it ever
// turns in Y, so a flit that arrived from North or South always has
// dst.x == cur.x and can only leave North, South or Eject. NoLoopback holds
// for the same reason: XY routing never sends a flit back out the port it
// arrived on.
// -----------------------------------------------------------------------------
class floonoc_mesh_flit_item extends floonoc_flit_item;

  rand int unsigned src_router;   // injection router (its Eject input)
  rand int unsigned dst_router;   // destination router (its Eject output)

  `uvm_object_utils(floonoc_mesh_flit_item)

  // The whole legality rule: two range bounds and one inequality.
  constraint c_legal_route {
    src_router < NumRouters;
    dst_router < NumRouters;
    dst_router != src_router;
  }

  function new(string name = "floonoc_mesh_flit_item");
    super.new(name);
  endfunction

  // Wire fields from the stimulus fields. Idempotent (the driver calls it
  // again on an item post_randomize already prepared).
  virtual function void prepare();
    src_id  = router_id(src_router);
    dst_id  = router_id(dst_router);
    in_port = src_router;
  endfunction

  function void post_randomize();
    super.post_randomize();
    prepare();
  endfunction

  virtual function void do_copy(uvm_object rhs);
    floonoc_mesh_flit_item rhs_;
    if (!$cast(rhs_, rhs)) begin
      `uvm_fatal("DO_COPY", "floonoc_mesh_flit_item::do_copy: $cast of rhs failed")
    end
    super.do_copy(rhs);
    src_router = rhs_.src_router;
    dst_router = rhs_.dst_router;
  endfunction

  function int unsigned exp_hops();
    return hops_between(router_id(src_router), router_id(dst_router));
  endfunction

  virtual function string convert2string();
    string extra = "";
    // Only multi-flit paths print anything extra: single-flit logs unchanged.
    if (pkt_len > 1) begin
      extra = pkt_marker();
      if (dst_override_en) extra = {extra, $sformatf(" [lie dst=(%0d,%0d)]", dst_override.x, dst_override.y)};
    end
    return $sformatf("src=R%0d(%0d,%0d) dst=R%0d(%0d,%0d) hops=%0d payload=0x%016h%s",
                     src_router, router_x(src_router), router_y(src_router),
                     dst_router, router_x(dst_router), router_y(dst_router),
                     exp_hops(), payload, extra);
  endfunction

endclass : floonoc_mesh_flit_item
