// -----------------------------------------------------------------------------
// Passive monitor over every inter-router link (floonoc_mesh_link_if).
//
// At each posedge after reset, for every router r and direction d in
// North/East/South/West:
//  - valid && ready        -> publish one floonoc_mesh_hop_item on hop_ap;
//                             the scoreboard checks it against the XY model.
//  - valid on a BOUNDARY   -> immediate error. A boundary output's ready is
//    port (no neighbor)       tied 0 in floonoc_mesh_dut, so such a flit can
//                             never handshake: without this check an
//                             off-mesh route would only ever surface as a
//                             forward-progress watchdog timeout, with no
//                             hint of where the flit went.
//
// Packet attribution (multi-flit): per link, open-packet state derived from the
// wire only. The flit after a `last` flit (or the first after reset) is a head
// and its dst_id is the packet's effective destination; a flit while a packet
// is open is a body and inherits the head's dst_id, whatever its own dst_id
// says (a lying body). One output link carries one packet at a time (the
// router's wormhole lock), so one state per link is enough. Two packets from
// DIFFERENT sources interleaving on a link would be mis-attributed here, but
// that is exactly what the per-link floonoc_packet_tracker (flit_ap) reports
// (src_id changes inside a packet); two packets from the SAME source cannot
// interleave because their flits share one input FIFO and the source sends
// them one after the other.
//
// flit_ap[r][d]: every handshake as a base floonoc_flit_item, one analysis
// port per directed link, feeding that link's packet tracker.
//
// Per-hop check and what it cannot see. The RM8 check derives each hop's
// effective destination from this link's wire state (above), not from the
// flit's own dst_id, so it follows the head's route. That is the only route
// information a link carries, so it cannot by itself see a LOCK failure for a
// body flit: a body whose router dropped the lock looks like a head with its
// own dst_id, and the XY model then predicts the path that lying dst_id names,
// which is what the DUT did as well. The layers that catch it are the Eject
// tracker and scoreboard: the misrouted flit is an "unexpected flit" at the
// wrong Eject (R1), the true destination never sees it ("never delivered"),
// the total hop count is short (RM8 completeness), and a packet is left open
// (closure, rung 12 expect_none on the paths a re-route would use).
//
// Idle cycles (idle_before). Each link keeps a counter of clocks on which its
// valid was not 1 (X counts as low, like the port monitor). On a handshake the
// counter is stamped on the published flit as idle_before and cleared. Valid
// high with ready low is backpressure, not idle, and does not touch it, so a
// gap on the wire is visible here even when the Eject output saw none.
//
// Sampling is pre-edge at posedge, same discipline as the shared floonoc_port_monitor.
// -----------------------------------------------------------------------------
class floonoc_mesh_link_monitor extends uvm_monitor;

  `uvm_component_utils(floonoc_mesh_link_monitor)

  virtual floonoc_mesh_link_if vif;

  uvm_analysis_port #(floonoc_mesh_hop_item) hop_ap;
  uvm_analysis_port #(floonoc_flit_item)     flit_ap [NumRouters][4];

  protected bit     l_open [NumRouters][4];
  protected xy_id_t l_eff  [NumRouters][4];
  // clocks with valid low since the previous handshake on each link (A1)
  protected int unsigned l_idle [NumRouters][4];

  int unsigned n_hops;
  int unsigned n_boundary_valid;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    hop_ap = new("hop_ap", this);
    for (int unsigned r = 0; r < NumRouters; r++)
      for (int unsigned d = 0; d < 4; d++)
        flit_ap[r][d] = new($sformatf("flit_ap_r%0d_d%0d", r, d), this);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(virtual floonoc_mesh_link_if)::get(this, "", "link_vif", vif)) begin
      `uvm_fatal("LINKMON", "link virtual interface (link_vif) not found in config_db")
    end
  endfunction

  virtual task run_phase(uvm_phase phase);
    floonoc_mesh_hop_item h;
    floonoc_flit_item     fi;
    flit_t                f;
    floo_pkg::route_direction_e     dir;
    wait (vif.rst_n === 1'b1);
    forever begin
      @(posedge vif.clk);
      for (int unsigned r = 0; r < NumRouters; r++) begin
        for (int unsigned d = 0; d < 4; d++) begin
          dir = floo_pkg::route_direction_e'(d);
          if (vif.valid[r][d] !== 1'b1) begin
            l_idle[r][d]++;
            continue;
          end
          if (!has_neighbor(r, dir)) begin
            n_boundary_valid++;
            f = vif.data[r][d];
            `uvm_error("LINKMON", $sformatf(
              "router %0d(%0d,%0d) asserts valid toward %s: off-mesh route (no neighbor), dst=(%0d,%0d)",
              r, router_x(r), router_y(r), dir_name(d),
              32'(f.hdr.dst_id.x), 32'(f.hdr.dst_id.y)))
            continue;
          end
          if (vif.ready[r][d] === 1'b1) begin
            f         = vif.data[r][d];
            h         = floonoc_mesh_hop_item::type_id::create($sformatf("hop_r%0d_d%0d", r, d));
            h.router  = r;
            h.dir     = dir;
            h.dst_id  = f.hdr.dst_id;
            if (!l_open[r][d]) l_eff[r][d] = f.hdr.dst_id;
            h.eff_dst = l_eff[r][d];
            h.last    = f.hdr.last;
            l_open[r][d] = !f.hdr.last;
            h.src_id  = f.hdr.src_id;
            h.payload = f.payload;
            n_hops++;
            `uvm_info("LINKMON", {"hop: ", h.convert2string()}, UVM_HIGH)
            hop_ap.write(h);
            fi = floonoc_flit_item::type_id::create($sformatf("link_r%0d_d%0d", r, d));
            fi.from_flit(f, d, /*is_output*/ 1'b1, 1'b0, $sformatf("R%0d.%s", r, dir_name(d)));
            fi.obs_time = $realtime;
            fi.idle_before = l_idle[r][d];

            l_idle[r][d]   = 0;
            flit_ap[r][d].write(fi);
          end
        end
      end
    end
  endtask

endclass : floonoc_mesh_link_monitor
