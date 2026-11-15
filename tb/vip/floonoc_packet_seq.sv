// -----------------------------------------------------------------------------
// Sends ONE packet (len flits) on ONE port sequencer.
//
//   proto      prototype head item. Must be prepare()-able; its src/dst
//              stimulus fields are repeated on every body flit (normal
//              traffic: bodies repeat the head's header). The head is `proto`
//              itself, the bodies are clones made before the head is sent.
//   len        flits in the packet (>= 1); hdr.last is set on the final one
//   gap_pct    per non-head flit, probability (%) of a 1..3 cycle pre_gap
//   gaps[$]    optional explicit pre_gap per flit index (overrides gap_pct)
//   payloads[$] optional explicit payload per flit index (head included);
//              flits without an entry get a random payload. The head keeps
//              proto's payload unless listed.
//   body_dst[$] optional dst_id for body flit k (flit index k+1): the lying
//              body. Applied through dst_override (the driver replaces the
//              wire dst_id after prepare()).
//   no_lock    skip lock()/unlock(). Only the interleave negative sets it.
//   pkt_id     0 = take the next value of a global counter
//
// len == 1 takes the same path as a direct start_item/finish_item of the
// caller's own item: no lock (nothing to interleave), no clone, no random
// draw, no gap. It still runs as an extra child sequence, so whether a bench's
// trace stays identical is decided by that bench's trace gate, not here.
//
// The caller's proto IS the head and is mutated: last, pkt_id, flit_idx,
// pkt_len, and pre_gap / dst_override_en are reset before sending (a reused
// proto must not carry a stale gap or override). pkt_id is debug-only: it is
// never on the wire and the monitor side cannot see it.
// Typed on the BASE item (see floonoc_port_send_seq).
// -----------------------------------------------------------------------------
class floonoc_packet_seq extends uvm_sequence #(floonoc_flit_item);

  `uvm_object_utils(floonoc_packet_seq)

  floonoc_flit_item proto;
  int unsigned      len = 1;
  int unsigned      gap_pct;
  int unsigned      gaps[$];
  payload_t         payloads[$];
  xy_id_t           body_dst[$];
  bit               no_lock;
  int unsigned      pkt_id;

  protected static int unsigned next_pkt_id = 1;

  function new(string name = "floonoc_packet_seq");
    super.new(name);
  endfunction

  virtual task body();
    floonoc_flit_item fl[$];
    floonoc_flit_item b;
    int unsigned      id;
    if (proto == null) `uvm_fatal("PKTSEQ", "proto item not set")
    if (len == 0)      `uvm_fatal("PKTSEQ", "len must be >= 1")
    if (pkt_id != 0) begin
      id = pkt_id;
    end else begin
      id = next_pkt_id;
      next_pkt_id++;
    end
    proto.pre_gap         = 0;       // gaps[0], if given, is applied below
    proto.dst_override_en = 1'b0;    // before the clones are taken
    fl.push_back(proto);
    for (int unsigned i = 1; i < len; i++) begin
      if (!$cast(b, proto.clone())) `uvm_fatal("PKTSEQ", "$cast of proto.clone() failed")
      fl.push_back(b);
    end
    foreach (fl[i]) begin
      fl[i].pkt_id   = id;
      fl[i].flit_idx = i;
      fl[i].pkt_len  = len;
      fl[i].last     = (i == len - 1);
      if (i > 0) begin
        fl[i].payload = payload_t'({$urandom(), $urandom()});
        if (gaps.size() == 0 && gap_pct > 0 && $urandom_range(99) < gap_pct) begin
          fl[i].pre_gap = $urandom_range(3, 1);
        end
      end
      if (i < gaps.size())     fl[i].pre_gap = gaps[i];
      if (i < payloads.size()) fl[i].payload = payloads[i];
      if (i > 0 && (i - 1) < body_dst.size()) begin
        fl[i].dst_override_en = 1'b1;
        fl[i].dst_override    = body_dst[i - 1];
      end
    end
    if (len > 1 && !no_lock) lock(m_sequencer);
    foreach (fl[i]) begin
      start_item(fl[i]);
      finish_item(fl[i]);
    end
    if (len > 1 && !no_lock) unlock(m_sequencer);
  endtask

endclass : floonoc_packet_seq
