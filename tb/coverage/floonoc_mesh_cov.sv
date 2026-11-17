// -----------------------------------------------------------------------------
// Functional coverage on real delivered traffic (subscribes to the endpoint
// monitors' output analysis ports). Scope-appropriate items only: source router,
// destination router, hop count, backpressure, and the src x dst cross.
//
// Bin ranges are derived from NumRouters / MeshDiameter, so a larger mesh
// needs no edit here.
//
// Note: the covergroup uses `with function sample(...)` arguments, since
// coverpoints referencing enclosing class members are unsupported in this
// simulator version (COVERIGN) — see docs/compatibility.md.
// -----------------------------------------------------------------------------
class floonoc_mesh_cov extends uvm_subscriber #(floonoc_flit_item);

  `uvm_component_utils(floonoc_mesh_cov)

  int unsigned n_sampled;

  covergroup flit_cg with function sample(int unsigned src, int unsigned dst,
                                          int unsigned hops, bit bp);
    option.per_instance = 1;

    cp_src_router : coverpoint src {
      bins r[] = {[0:NumRouters-1]};
    }
    cp_dst_router : coverpoint dst {
      bins r[] = {[0:NumRouters-1]};
    }
    // Minimum 1 hop (src == dst is illegal), maximum the mesh diameter.
    cp_hops : coverpoint hops {
      bins h[] = {[1:MeshDiameter]};
    }
    cp_backpressure : coverpoint bp {
      bins stalled = {1};
      bins free    = {0};
    }

    // The src == dst diagonal is unreachable by construction (c_legal_route):
    // N of the N^2 cross bins can never be hit, so without an ignore the cross
    // tops out at (N^2-N)/N^2 (75% on a 2x2 mesh).
    //   ignore_bins loopback = x_src_dst with (cp_src_router == cp_dst_router);
    // removes them and does not depend on the mesh size. Verilator 5.052 cannot
    // use it: the `with` clause is a syntax error ("unexpected with-then-(") and
    // the binsof/intersect alternative parses but is ignored (COVERIGN, no
    // effect; roadmap items FC-024..FC-026). So Verilator (which predefines
    // VERILATOR) keeps the bare cross and its documented 75% ceiling, and any
    // other simulator gets the ignore. See docs/uvm_coverage.md.
`ifdef VERILATOR
    x_src_dst : cross cp_src_router, cp_dst_router;
`else
    x_src_dst : cross cp_src_router, cp_dst_router {
      ignore_bins loopback = x_src_dst with (cp_src_router == cp_dst_router);
    }
`endif
  endgroup

  function new(string name, uvm_component parent);
    super.new(name, parent);
    flit_cg = new();
  endfunction

  // Observed items are base items: router indices come from the wire IDs.
  // An ID outside the mesh is the scoreboard's error to report; it is not
  // sampled (it would land outside every bin).
  virtual function void write(floonoc_flit_item t);
    if (!id_in_mesh(t.src_id) || !id_in_mesh(t.dst_id)) return;
    flit_cg.sample(router_of(t.src_id), t.out_port, hops_between(t.src_id, t.dst_id), t.backpressured);
    n_sampled++;
  endfunction

  virtual function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    `uvm_info("COV", $sformatf("sampled %0d flits, flit_cg coverage = %0.1f%%",
              n_sampled, flit_cg.get_inst_coverage()), UVM_LOW)
  endfunction

endclass : floonoc_mesh_cov
