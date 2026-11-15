// -----------------------------------------------------------------------------
// Groups the flits of ONE observed stream (a port's input side, a port's
// output side, a mesh link) into packets, from the wire only: the first flit
// after reset or after a flit with last = 1 is a head; the packet closes on
// the next flit with last = 1.
//
// Checks (uvm_error id "PKT"):
//   contiguity  src_id must not change inside a packet
//               message contains "packet contiguity"
//               Limits: it only sees a src_id change. It is vacuous on a
//               router input stream (the monitor already pins every input
//               src_id), it cannot see two same-source packets interleaving
//               (the lengths are then wrong, nothing more), and in-packet
//               order / loss is the scoreboard's FIFO check, not this one's.
//   closure     at check_phase no packet may be open
//               message contains "packet closure"
// A closed packet is published on pkt_ap as a floonoc_packet_obs.
//
// Counters: n_packets, n_multi (len > 1), n_gapped, n_stretched, max_len;
// pkt_lens[$] is the length of every closed packet in order (rungs and
// negatives assert it).
//
// gapped    some non-head flit has idle_before > 0: valid was low for at
//           least one clock between two flits of the packet on this stream
//           (measured on the wire by the monitor, not from handshake spacing).
// stretched some two consecutive flits were handshaken more than 1.5 clocks
//           apart, idle OR backpressure. Needs clk_period (same time unit as
//           $realtime in the VIP); 0 = use the smallest spacing seen.
//           gapped implies stretched only when clk_period is set: with 0 the
//           learned "clock" can be shorter than an idle gap (see pkt_cov).
//
// reset() clears the open-packet state (not the counters), for a bench that
// resets mid-run.
// Flit time = obs_time on an output observation, accept_time on an input one.
// Feed it from mon.in_ap or mon.out_ap (never both into one tracker).
// -----------------------------------------------------------------------------
class floonoc_packet_tracker extends uvm_subscriber #(floonoc_flit_item);

  `uvm_component_utils(floonoc_packet_tracker)

  uvm_analysis_port #(floonoc_packet_obs) pkt_ap;

  realtime     clk_period;   // 0 = learn

  int unsigned n_packets;
  int unsigned n_multi;
  int unsigned n_gapped;
  int unsigned n_stretched;
  int unsigned max_len;
  int unsigned pkt_lens[$];

  protected bit               open_v;
  protected floonoc_flit_item head;
  protected int unsigned      cur_len;
  protected realtime          t_head, t_prev;
  protected bit               cur_gapped;
  protected bit               cur_stretched;
  protected realtime          min_dt;   // smallest spacing seen (learned period)

  function new(string name, uvm_component parent);
    super.new(name, parent);
    pkt_ap = new("pkt_ap", this);
  endfunction

  function bit packet_open();
    return open_v;
  endfunction

  function void reset();
    open_v        = 1'b0;
    cur_len       = 0;
    cur_gapped    = 1'b0;
    cur_stretched = 1'b0;
    head          = null;
  endfunction

  protected function bit is_gap(realtime dt);
    realtime p = (clk_period > 0) ? clk_period : min_dt;
    return p > 0 && dt > p * 1.5;
  endfunction

  virtual function void write(floonoc_flit_item t);
    realtime now = t.is_output_obs ? t.obs_time : t.accept_time;
    floonoc_packet_obs o;
    if (!open_v) begin
      open_v     = 1'b1;
      head       = t;
      cur_len    = 0;
      t_head     = now;
      cur_gapped = 1'b0;
      cur_stretched = 1'b0;
    end else begin
      realtime dt = now - t_prev;
      if (dt > 0 && (min_dt == 0 || dt < min_dt)) min_dt = dt;
      if (is_gap(dt)) cur_stretched = 1'b1;
      if (t.idle_before > 0) cur_gapped = 1'b1;
      if (t.src_id !== head.src_id) begin
        `uvm_error("PKT", $sformatf(
          "packet contiguity broken in %s: src_id (%0d,%0d,%0d) inside a packet that started with (%0d,%0d,%0d) (flit %0d of the open packet)",
          get_full_name(), t.src_id.x, t.src_id.y, t.src_id.port_id,
          head.src_id.x, head.src_id.y, head.src_id.port_id, cur_len))
      end
    end
    cur_len++;
    t_prev = now;
    if (t.last) begin
      open_v = 1'b0;
      n_packets++;
      if (cur_len > 1) n_multi++;
      if (cur_gapped)  n_gapped++;
      if (cur_stretched) n_stretched++;
      if (cur_len > max_len) max_len = cur_len;
      pkt_lens.push_back(cur_len);
      o = floonoc_packet_obs::type_id::create("pkt");
      o.head   = head;
      o.len    = cur_len;
      o.t_head = t_head;
      o.t_last = now;
      o.gapped = cur_gapped;
      o.stretched = cur_stretched;
      `uvm_info("PKT", {"closed: ", o.convert2string()}, UVM_HIGH)
      pkt_ap.write(o);
    end
  endfunction

  virtual function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    if (open_v) begin
      `uvm_error("PKT", $sformatf(
        "packet closure: %s ended with a packet still open (%0d flit(s) since head %s, no hdr.last)",
        get_full_name(), cur_len, head.convert2string()))
    end
  endfunction

  virtual function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    `uvm_info("PKT", $sformatf("%s: packets=%0d multi=%0d gapped=%0d max_len=%0d",
                               get_full_name(), n_packets, n_multi, n_gapped, max_len), UVM_MEDIUM)
  endfunction

endclass : floonoc_packet_tracker
