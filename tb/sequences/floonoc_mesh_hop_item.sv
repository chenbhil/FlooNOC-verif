// -----------------------------------------------------------------------------
// One observed router-to-router hop: a valid && ready handshake on router
// `router`'s output toward `dir` (North/East/South/West), with the header
// fields decoded from the wire. Published by floonoc_mesh_link_monitor and
// checked by the scoreboard against the XY model one hop at a time.
//
// Carries no flit identity on purpose: flits have no ID field, and the
// per-hop check is stateless — "a flit for dst leaving (x,y) must go the way
// xy_out_port says" needs only the header and the location.
// -----------------------------------------------------------------------------
class floonoc_mesh_hop_item extends uvm_sequence_item;

  int unsigned      router;   // router the flit is LEAVING
  floo_pkg::route_direction_e dir;      // output direction it left on (N/E/S/W)
  xy_id_t           dst_id;   // hdr.dst_id as seen on the link (a body flit's OWN dst_id)
  // Effective destination: dst_id of the head of the packet this flit belongs
  // to, attributed by the link monitor from per-link open-packet state (the
  // wire alone: the previous flit's `last` on this link). Equal to dst_id for
  // heads and for every flit of a single-flit packet.
  xy_id_t           eff_dst;
  bit               last;     // hdr.last of this flit
  bit               is_head;  // first flit of a packet on this link
  xy_id_t           src_id;   // hdr.src_id, for diagnostics only
  payload_t         payload;

  `uvm_object_utils(floonoc_mesh_hop_item)

  function new(string name = "floonoc_mesh_hop_item");
    super.new(name);
  endfunction

  // Hand-written, not field macros: Verilator 5.052 + UVM 1800.2-2017 emit
  // WIDTHEXPAND/WIDTHTRUNC warnings on every narrow field through the macro form.
  virtual function void do_copy(uvm_object rhs);
    floonoc_mesh_hop_item rhs_;
    if (!$cast(rhs_, rhs)) begin
      `uvm_fatal("DO_COPY", "floonoc_mesh_hop_item::do_copy: $cast of rhs failed")
    end
    super.do_copy(rhs);
    router  = rhs_.router;
    dir     = rhs_.dir;
    dst_id  = rhs_.dst_id;
    eff_dst = rhs_.eff_dst;
    last    = rhs_.last;
    is_head = rhs_.is_head;
    src_id  = rhs_.src_id;
    payload = rhs_.payload;
  endfunction

  virtual function string convert2string();
    string extra = "";
    if (eff_dst !== dst_id) extra = $sformatf(" eff_dst=(%0d,%0d)", 32'(eff_dst.x), 32'(eff_dst.y));
    if (!last) extra = {extra, " [!L]"};
    return $sformatf("R%0d(%0d,%0d) -> %s: src=(%0d,%0d) dst=(%0d,%0d) payload=0x%016h%s",
                     router, router_x(router), router_y(router), dir_name(32'(dir)),
                     32'(src_id.x), 32'(src_id.y), 32'(dst_id.x), 32'(dst_id.y), payload, extra);
  endfunction

endclass : floonoc_mesh_hop_item
