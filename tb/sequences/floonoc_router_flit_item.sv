// -----------------------------------------------------------------------------
// Router-bench stimulus item: the router bench's view of a flit (which input
// port, which destination coordinates) plus the legality rules of a floo_router
// at (RouterX, RouterY). fill_wire() turns that view into the base item's wire
// fields; post_randomize() calls it, directed code calls it explicitly.
//
// Legality (docs/dut_scope.md "Legal traffic"): with NoLoopback=1 and
// XYRouteOpt=1 some input/destination pairs have their crossbar connection
// tied off; driving them would deadlock and violate the DUT's own
// XYDirectionNotAllowed / NoLoopback assertions.
//  - North(0): X already resolved, not back North => x==RX && y<=RY
//  - East(1):  not back East                      => x<=RX
//  - South(2): X already resolved, not back South => x==RX && y>=RY
//  - West(3):  not back West                      => x>=RX
//  - Eject(4): must not eject at this router      => dst != (RX,RY)
// -----------------------------------------------------------------------------
class floonoc_router_flit_item extends floonoc_flit_item;

  rand int unsigned                  src_port;
  rand bit [`FLOO_VERIF_X_BITS-1:0]  dst_x;
  rand bit [`FLOO_VERIF_Y_BITS-1:0]  dst_y;

  `uvm_object_utils(floonoc_router_flit_item)

  constraint c_legal_route {
    src_port < NumPorts;
    (src_port == 0) -> (32'(dst_x) == RouterX && 32'(dst_y) <= RouterY);
    (src_port == 1) -> (32'(dst_x) <= RouterX);
    (src_port == 2) -> (32'(dst_x) == RouterX && 32'(dst_y) >= RouterY);
    (src_port == 3) -> (32'(dst_x) >= RouterX);
    (src_port == 4) -> !(32'(dst_x) == RouterX && 32'(dst_y) == RouterY);
  }

  function new(string name = "floonoc_router_flit_item");
    super.new(name);
  endfunction

  function void fill_wire();
    in_port        = src_port;
    src_id         = port_tag(src_port);
    dst_id.x       = dst_x;
    dst_id.y       = dst_y;
    dst_id.port_id = '0;
  endfunction

  virtual function void prepare();
    fill_wire();
  endfunction

  function void post_randomize();
    super.post_randomize();
    fill_wire();
  endfunction

  virtual function void do_copy(uvm_object rhs);
    floonoc_router_flit_item rhs_;
    if (!$cast(rhs_, rhs)) begin
      `uvm_fatal("DO_COPY", "floonoc_router_flit_item::do_copy: $cast of rhs failed")
    end
    super.do_copy(rhs);
    src_port = rhs_.src_port;
    dst_x    = rhs_.dst_x;
    dst_y    = rhs_.dst_y;
  endfunction

  virtual function string convert2string();
    int unsigned eo = 32'(exp_out_port(dst_id));
    return $sformatf("src=%0d(%s) dst=(%0d,%0d) exp_out=%0d(%s) payload=0x%016h wire: in=%0d src_id=(%0d,%0d,%0d) dst_id=(%0d,%0d,%0d)%s",
                     src_port, dir_name(src_port), dst_x, dst_y, eo, dir_name(eo), payload,
                     in_port, src_id.x, src_id.y, src_id.port_id,
                     dst_id.x, dst_id.y, dst_id.port_id,
                     {pkt_marker(), dst_override_en ? $sformatf(" [lying dst=(%0d,%0d)]", dst_override.x, dst_override.y) : ""});
  endfunction

endclass : floonoc_router_flit_item
