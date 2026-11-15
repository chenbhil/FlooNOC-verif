// -----------------------------------------------------------------------------
// Packet-level functional coverage, fed by the per-Eject-output packet
// trackers (floonoc_packet_obs, one per delivered packet). NEW covergroup
// only: flit_cg / link_cg are untouched, so their percentages do not move.
// The env creates this component only when the run can produce multi-flit
// packets (cfg.max_pkt_len > 1), so default runs carry no extra bins at all.
//
//   cp_len       packet length: 1, 2, 3..4, 5 and up
//   cp_hops      router-to-router hops of the head's route (1..MeshDiameter)
//   x_len_hops   length x hops
//   cp_gapped    a non-head flit had idle_before > 0 on the wire: valid was low
//                for at least one clock inside the packet (measured by the
//                port/link monitor, so backpressure does NOT count)
//   cp_stretched some two consecutive flits were handshaken more than 1.5
//                clocks apart: idle OR backpressure (the old spacing rule)
//
// Ceiling, stated plainly: cp_len has 4 bins (one, two, three_four, five_up).
// The five_up bin ([5:$]) is reachable only with +max_pkt_len >= 5. Under the
// documented +max_pkt_len=4 it can never fill, so cp_len tops out at 3 of 4
// bins (75%), and x_len_hops at 3 of 4 len rows (the five_up row of the cross
// stays empty; the cross is 75% of its bins at most). That is a stimulus
// limit, not a hole to close by deleting the bin: read those percentages
// against that ceiling.
// Tool constraint (see floonoc_cov.sv): sample() arguments, no class members in coverpoints.
// -----------------------------------------------------------------------------
class floonoc_mesh_pkt_cov extends uvm_subscriber #(floonoc_packet_obs);

  `uvm_component_utils(floonoc_mesh_pkt_cov)

  int unsigned n_sampled;
  int unsigned n_multi;

  covergroup pkt_cg with function sample(int unsigned len, int unsigned hops, bit gapped, bit stretched);
    option.per_instance = 1;
    cp_len : coverpoint len {
      bins one        = {1};
      bins two        = {2};
      bins three_four = {[3:4]};
      bins five_up    = {[5:$]};
    }
    cp_hops : coverpoint hops {
      bins h[] = {[1:MeshDiameter]};
    }
    cp_gapped : coverpoint gapped {
      bins yes = {1};
      bins no  = {0};
    }
    cp_stretched : coverpoint stretched {
      bins yes = {1};
      bins no  = {0};
    }
    x_len_hops : cross cp_len, cp_hops;
  endgroup

  function new(string name, uvm_component parent);
    super.new(name, parent);
    pkt_cg = new();
  endfunction

  virtual function void write(floonoc_packet_obs t);
    if (t.head == null || !id_in_mesh(t.head.src_id) || !id_in_mesh(t.head.dst_id)) return;
    pkt_cg.sample(t.len, hops_between(t.head.src_id, t.head.dst_id), t.gapped, t.stretched);
    n_sampled++;
    if (t.len > 1) n_multi++;
  endfunction

  virtual function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    `uvm_info("COV", $sformatf("sampled %0d packets (%0d multi-flit), pkt_cg coverage = %0.1f%%",
              n_sampled, n_multi, pkt_cg.get_inst_coverage()), UVM_LOW)
  endfunction

endclass : floonoc_mesh_pkt_cov
