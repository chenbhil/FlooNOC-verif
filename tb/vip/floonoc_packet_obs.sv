// -----------------------------------------------------------------------------
// One observed packet, published by floonoc_packet_tracker when it closes.
//   head     the first flit of the packet as observed (a base item)
//   len      flits in the packet
//   t_head   handshake time of the first flit, t_last of the last one
//   gapped   valid was low for at least one clock between two flits of the
//            packet on this stream (wire-measured, monitor's idle_before)
//   stretched some two consecutive flits were handshaken more than one clock
//            apart (idle OR backpressure; clk_period based)
// -----------------------------------------------------------------------------
class floonoc_packet_obs extends uvm_object;

  `uvm_object_utils(floonoc_packet_obs)

  floonoc_flit_item head;
  int unsigned      len;
  realtime          t_head;
  realtime          t_last;
  bit               gapped;
  bit               stretched;

  function new(string name = "floonoc_packet_obs");
    super.new(name);
  endfunction

  virtual function void do_copy(uvm_object rhs);
    floonoc_packet_obs rhs_;
    if (!$cast(rhs_, rhs)) begin
      `uvm_fatal("DO_COPY", "floonoc_packet_obs::do_copy: $cast of rhs failed")
    end
    super.do_copy(rhs);
    head   = rhs_.head;   // shared: observations are read-only
    len    = rhs_.len;
    t_head = rhs_.t_head;
    t_last = rhs_.t_last;
    gapped = rhs_.gapped;
    stretched = rhs_.stretched;
  endfunction

  virtual function string convert2string();
    return $sformatf("packet len=%0d t=[%0t..%0t]%s head: %s", len, t_head, t_last,
                     gapped ? " [gapped]" : "", (head != null) ? head.convert2string() : "<none>");
  endfunction

endclass : floonoc_packet_obs
