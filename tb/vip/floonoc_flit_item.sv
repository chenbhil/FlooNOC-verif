// -----------------------------------------------------------------------------
// Base flit item: WHAT IS ON THE WIRE at one port, nothing bench-specific.
//
//   src_id / dst_id / payload   the flit's identity (hdr.src_id, hdr.dst_id,
//                               payload); each bench decides what src_id
//                               means (router bench: input port number;
//                               mesh: source router coordinates)
//   in_port                     stimulus: the port to drive; input-side
//                               observation: the port it was seen on
//   out_port                    output-side observation: the port it left on
//   port_name                   label of the observed port, set by the
//                               monitor ("" = use dir_name(); the mesh sets
//                               "R<r>" because its port index is a router)
//
//   last                        wire field hdr.last (default 1: a single-flit
//                               packet). A packet is a run of flits ending with
//                               the first one that has last = 1.
//
// Sequence-side bookkeeping, NEVER on the wire and NOT compared by same_flit():
//   pkt_id / flit_idx / pkt_len this flit's packet, position, packet length
//                               (defaults 0 / 0 / 1; set by floonoc_packet_seq)
//   pre_gap                     idle clock cycles the driver waits, valid low,
//                               before presenting this flit (default 0)
//   dst_override_en/dst_override  lying-body stimulus: the driver replaces the
//                               wire dst_id AFTER prepare() (a bench subclass's
//                               prepare() rebuilds dst_id from its own fields,
//                               so the override cannot live in dst_id itself)
//   idle_before                 observation only: clock cycles the port had valid
//                               low between the previous handshake on this
//                               stream (input or output side) and this one;
//                               set by floonoc_port_monitor, never printed.
// All of these are plain (non-rand) fields so randomization of the existing
// rand fields is unchanged.
//
// Identity is same_flit(), NOT uvm_object::compare(): UVM's default comparer
// checks that both objects have the same type, so comparing a bench subclass
// (the sequence's intent) with a base item built by a monitor would always
// fail. do_compare also delegates to same_flit for anyone who does call
// compare() on two items of one class.
//
// Hand-written do_copy (no field macros): Verilator 5.052 + UVM 1800.2-2017
// trips WIDTHEXPAND/WIDTHTRUNC on every narrow field with the macro form.
// Subclasses copy only their own fields and call super.do_copy first.
// -----------------------------------------------------------------------------
class floonoc_flit_item extends uvm_sequence_item;

  xy_id_t        src_id;
  xy_id_t        dst_id;
  rand payload_t payload;
  bit            last = 1'b1;   // wire: hdr.last

  int unsigned   pkt_id;
  int unsigned   flit_idx;
  int unsigned   pkt_len = 1;
  int unsigned   pre_gap;
  int unsigned   idle_before;   // observed: clocks with valid low since the previous handshake
  bit            dst_override_en;
  xy_id_t        dst_override;

  int unsigned in_port;
  int unsigned out_port;
  bit          is_output_obs;
  bit          backpressured;
  realtime     accept_time;   // input handshake edge
  realtime     obs_time;      // output handshake edge
  string       port_name;     // observed port's label ("" = dir_name)

  `uvm_object_utils(floonoc_flit_item)

  function new(string name = "floonoc_flit_item");
    super.new(name);
  endfunction

  // Hook called by the driver right before it encodes the item. Bench
  // subclasses override it to derive the wire fields (src_id, dst_id, in_port)
  // from their own stimulus fields, so a directed item that forgot to do so
  // cannot reach the wire half-filled. Must be idempotent.
  virtual function void prepare();
  endfunction

  function bit same_flit(floonoc_flit_item rhs);
    return rhs != null && src_id == rhs.src_id && dst_id == rhs.dst_id && payload == rhs.payload &&
           last == rhs.last;
  endfunction

  virtual function void do_copy(uvm_object rhs);
    floonoc_flit_item rhs_;
    if (!$cast(rhs_, rhs)) begin
      `uvm_fatal("DO_COPY", "floonoc_flit_item::do_copy: $cast of rhs failed")
    end
    super.do_copy(rhs);
    src_id        = rhs_.src_id;
    dst_id        = rhs_.dst_id;
    payload       = rhs_.payload;
    last          = rhs_.last;
    pkt_id        = rhs_.pkt_id;
    flit_idx      = rhs_.flit_idx;
    pkt_len       = rhs_.pkt_len;
    pre_gap       = rhs_.pre_gap;
    idle_before   = rhs_.idle_before;
    dst_override_en = rhs_.dst_override_en;
    dst_override  = rhs_.dst_override;
    in_port       = rhs_.in_port;
    out_port      = rhs_.out_port;
    is_output_obs = rhs_.is_output_obs;
    backpressured = rhs_.backpressured;
    accept_time   = rhs_.accept_time;
    obs_time      = rhs_.obs_time;
    port_name     = rhs_.port_name;
  endfunction

  virtual function bit do_compare(uvm_object rhs, uvm_comparer comparer);
    floonoc_flit_item rhs_;
    if (!$cast(rhs_, rhs)) return 0;
    return super.do_compare(rhs, comparer) && same_flit(rhs_);
  endfunction

  function flit_t as_flit();
    flit_t f;
    f            = '0;
    f.hdr.src_id = src_id;
    f.hdr.dst_id = dst_id;
    f.hdr.last   = last;
    f.payload    = payload;
    return f;
  endfunction

  // Decode an observed flit. `port` is the physical port it was seen on,
  // `name` its label (the monitor's "port_name").
  function void from_flit(flit_t f, int unsigned port, bit is_output, bit bp, string name = "");
    src_id        = f.hdr.src_id;
    dst_id        = f.hdr.dst_id;
    payload       = f.payload;
    last          = f.hdr.last;
    backpressured = bp;
    is_output_obs = is_output;
    port_name     = name;
    if (is_output) out_port = port;
    else           in_port  = port;
  endfunction

  // " [H]"/" [B]"/" [L]" for a sequence-side item of a multi-flit packet; for
  // an observed item (no position known) only " [!L]" when last = 0. Empty for
  // every single-flit packet, so default-run logs are unchanged. Subclasses
  // that override convert2string() may append it.
  function string pkt_marker();
    if (pkt_len > 1) return (flit_idx == 0) ? " [H]" : (last ? " [L]" : " [B]");
    return last ? "" : " [!L]";
  endfunction

  protected function string port_label(int unsigned p);
    return (port_name != "") ? port_name : dir_name(p);
  endfunction

  // Prints only the side this item describes: an output observation never
  // filled in_port, so printing it would name a port the flit was not seen on.
  virtual function string convert2string();
    string side;
    if (is_output_obs) side = $sformatf("out=%0d(%s)", out_port, port_label(out_port));
    else               side = $sformatf("in=%0d(%s)", in_port, port_label(in_port));
    return $sformatf("%s src_id=(%0d,%0d,%0d) dst=(%0d,%0d) payload=0x%016h%s%s",
                     side, src_id.x, src_id.y, src_id.port_id, dst_id.x, dst_id.y,
                     payload, backpressured ? string'(" [bp]") : string'(""), pkt_marker());
  endfunction

endclass : floonoc_flit_item
