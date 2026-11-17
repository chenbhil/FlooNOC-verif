// -----------------------------------------------------------------------------
// Packet-level functional coverage, fed by the output-side packet trackers
// (one per router output port). A separate subscriber with its OWN covergroup
// so flit_cg (floonoc_cov) and its percentage are untouched.
// The covergroup is built lazily, on the first packet longer than one flit. A
// run in which every packet is one flit (the default smoke) never instantiates
// it, so it adds no unreachable bins to the pooled functional number (same
// rule as the mesh, which gates floonoc_mesh_pkt_cov on cfg.max_pkt_len > 1).
// Single-flit packets seen before that point are replayed into it, so the
// len==1 bins are not undercounted. The packet rung tests send multi-flit
// packets without +max_pkt_len, which is why this is not a cfg knob.
//   cp_len     packet length bins 1, 2, [3:4], [5:$]
//   cp_out     output port the packet left on
//   x_len_out  length x output port
//   cp_gapped     valid was low for >= 1 clock between two flits of the
//                 packet on this stream (wire-measured by the monitor)
//   cp_stretched  two flits of the packet were handshaken more than 1.5 clocks
//                 apart (idle valid OR sink backpressure: the wire cannot tell)
// gapped implies stretched only when clk_period is set (an idle clock makes
// the handshake spacing >= 2 clocks against a known clock period). With
// clk_period = 0 the tracker learns the smallest spacing seen as its "clock",
// and then an idle gap can look like one clock and make the pair
// (gapped=1, stretched=0) possible. The envs always set clk_period, so the
// cross is declared for the reported pairs only. (gapped=0, stretched=1) is
// backpressure with no idle clock.
// Arguments via `with function sample` (Verilator: no coverpoint may reference
// an enclosing class member, see floonoc_cov.sv).
// -----------------------------------------------------------------------------
class floonoc_pkt_cov extends uvm_subscriber #(floonoc_packet_obs);

  `uvm_component_utils(floonoc_pkt_cov)

  int unsigned n_sampled;

  // Single-flit packets seen before the covergroup exists (replayed on build).
  protected int unsigned early_out [$];
  protected bit          early_gapped [$];
  protected bit          early_stretched [$];

  covergroup pkt_cg with function sample(int unsigned len, int unsigned out_p, bit gapped, bit stretched);
    option.per_instance = 1;
    cp_len : coverpoint len {
      bins one   = {1};
      bins two   = {2};
      bins three_four = {[3:4]};
      bins five_up    = {[5:$]};
    }
    cp_out : coverpoint out_p {
      bins north = {0};
      bins east  = {1};
      bins south = {2};
      bins west  = {3};
      bins eject = {4};
    }
    cp_gapped : coverpoint gapped {
      bins gapped = {1};
      bins dense  = {0};
    }
    cp_stretched : coverpoint stretched {
      bins stretched = {1};
      bins tight     = {0};
    }
    x_len_out : cross cp_len, cp_out;
  endgroup

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void write(floonoc_packet_obs t);
    if (pkt_cg == null) begin
      if (t.len <= 1) begin
        early_out.push_back(t.head.out_port);
        early_gapped.push_back(t.gapped);
        early_stretched.push_back(t.stretched);
        n_sampled++;
        return;
      end
      pkt_cg = new();
      foreach (early_out[i]) pkt_cg.sample(1, early_out[i], early_gapped[i], early_stretched[i]);
      early_out.delete();  early_gapped.delete();  early_stretched.delete();
    end
    pkt_cg.sample(t.len, t.head.out_port, t.gapped, t.stretched);
    n_sampled++;
  endfunction

  virtual function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    if (pkt_cg == null) begin
      `uvm_info("COV", $sformatf("sampled %0d packets, all single-flit: pkt_cg not instantiated",
                n_sampled), UVM_LOW)
      return;
    end
    `uvm_info("COV", $sformatf("sampled %0d packets, pkt_cg coverage = %0.1f%%",
              n_sampled, pkt_cg.get_inst_coverage()), UVM_LOW)
  endfunction

endclass : floonoc_pkt_cov
