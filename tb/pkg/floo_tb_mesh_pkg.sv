// -----------------------------------------------------------------------------
// Mesh-only (non-UVM) constants and helpers: mesh size, router index <->
// coordinates, topology (neighbors, links), the multi-hop path model and the
// ID helpers mesh code uses instead of stored router indices.
//
// Everything bench-neutral (flit/header/ID types, NumPorts, xy_out_port,
// dir_name) lives in floo_tb_common_pkg, which config/dut_config_mesh.svh
// configures for the mesh (it is first in the mesh source list). Import both.
// -----------------------------------------------------------------------------
`include "dut_config_mesh.svh"

package floo_tb_mesh_pkg;

  import floo_pkg::*;
  import floo_tb_common_pkg::*;

  localparam int unsigned MeshX        = `FLOO_VERIF_MESH_X;
  localparam int unsigned MeshY        = `FLOO_VERIF_MESH_Y;
  localparam int unsigned NumRouters   = MeshX * MeshY;
  localparam int unsigned InFifoDepth  = `FLOO_VERIF_MESH_IN_FIFO_DEPTH;
  localparam int unsigned OutFifoDepth = `FLOO_VERIF_MESH_OUT_FIFO_DEPTH;

  // Longest possible route under dimension-order XY routing: (MeshX-1) X hops
  // plus (MeshY-1) Y hops. Drain budget and hop-count coverage bins.
  localparam int unsigned MeshDiameter = MeshX + MeshY - 2;

  // Elaboration-time guard: the coordinate widths must represent the mesh.
  // config/dut_config_mesh.svh DERIVES FLOO_VERIF_MESH_X_BITS/_Y_BITS by
  // default but still lets them be overridden independently of MESH_X/MESH_Y,
  // and a too-narrow width silently truncates every coordinate (measured:
  // MeshX=3 with X_BITS=1 sends routers 2 and 5 to the wrong destination).
  // $error inside a constant function called from a localparam initializer
  // fails Verilator at elaboration, under --lint-only and a full build alike.
  // A package cannot hold an initial block, and a run-time check would only
  // fire after lint had passed.
  function automatic bit mesh_coord_width_guard();
    if (!((2 ** `FLOO_VERIF_X_BITS) >= MeshX)) begin
      $error("floo_tb_mesh_pkg: FLOO_VERIF_MESH_X_BITS=%0d cannot represent MeshX=%0d (2**X_BITS=%0d < MeshX)",
             `FLOO_VERIF_X_BITS, MeshX, 2 ** `FLOO_VERIF_X_BITS);
    end
    if (!((2 ** `FLOO_VERIF_Y_BITS) >= MeshY)) begin
      $error("floo_tb_mesh_pkg: FLOO_VERIF_MESH_Y_BITS=%0d cannot represent MeshY=%0d (2**Y_BITS=%0d < MeshY)",
             `FLOO_VERIF_Y_BITS, MeshY, 2 ** `FLOO_VERIF_Y_BITS);
    end
    return 1'b0;
  endfunction

  localparam bit MeshCoordWidthGuard = mesh_coord_width_guard();

  // Router index <-> (x,y). Row-major: router r sits at (r % MeshX, r / MeshX).
  // Matches the instantiation order in floonoc_mesh_dut.
  function automatic int unsigned router_x(int unsigned r);
    return r % MeshX;
  endfunction

  function automatic int unsigned router_y(int unsigned r);
    return r / MeshX;
  endfunction

  function automatic int unsigned router_idx(int unsigned x, int unsigned y);
    return y * MeshX + x;
  endfunction

  // ---- ID helpers: router indices are FUNCTIONS of the wire IDs -----------
  // Port agents' monitors build base floonoc_flit_items; mesh code derives
  // router indices from src_id/dst_id with these, never from item fields.

  // The node ID of router r's Eject endpoint (port_id 0).
  function automatic xy_id_t router_id(int unsigned r);
    xy_id_t id;
    id.x       = x_bits_t'(router_x(r));
    id.y       = y_bits_t'(router_y(r));
    id.port_id = '0;
    return id;
  endfunction

  // Router index named by an ID. Only meaningful when id_in_mesh(id).
  function automatic int unsigned router_of(xy_id_t id);
    return router_idx(32'(id.x), 32'(id.y));
  endfunction

  // Whether an ID names an endpoint of this mesh. The check is on the
  // COORDINATES, not on the composed index: at a non-power-of-two mesh some
  // out-of-range (x,y) patterns compose back into [0, NumRouters) (3x3 with
  // 2-bit coordinates: (3,0) -> 3, (3,1) -> 6). port_id must be 0: there is
  // one endpoint per router (Eject + port_id would select a port that does
  // not exist).
  function automatic bit id_in_mesh(xy_id_t id);
    return 32'(id.x) < MeshX && 32'(id.y) < MeshY && id.port_id == '0;
  endfunction

  // ---- Topology -------------------------------------------------------------
  // North/South and East/West are opposite ends of the same physical link
  // (floo_pkg.sv: North=0, East=1, South=2, West=3).
  function automatic route_direction_e opposite_dir(route_direction_e d);
    case (d)
      North: return South;
      South: return North;
      East:  return West;
      West:  return East;
      default: return Eject; // unreachable for N/E/S/W callers
    endcase
  endfunction

  function automatic bit has_neighbor(int unsigned r, route_direction_e dir);
    int unsigned x, y;
    x = router_x(r);
    y = router_y(r);
    case (dir)
      North: return y + 1 < MeshY;
      South: return y > 0;
      East:  return x + 1 < MeshX;
      West:  return x > 0;
      default: return 1'b0; // Eject has no mesh neighbor
    endcase
  endfunction

  // Caller must check has_neighbor(r, dir) first.
  function automatic int unsigned neighbor_idx(int unsigned r, route_direction_e dir);
    int unsigned x, y;
    x = router_x(r);
    y = router_y(r);
    case (dir)
      North: return router_idx(x, y + 1);
      South: return router_idx(x, y - 1);
      East:  return router_idx(x + 1, y);
      West:  return router_idx(x - 1, y);
      default: return r; // unreachable for N/E/S/W callers
    endcase
  endfunction

  // Directed router-to-router links: every (router, N/E/S/W) pair that has a
  // neighbor (8 at 2x2: 2*(MeshX-1)*MeshY + 2*MeshX*(MeshY-1)).
  function automatic int unsigned num_links();
    int unsigned n = 0;
    for (int unsigned r = 0; r < NumRouters; r++) begin
      for (int unsigned d = 0; d < 4; d++) begin
        if (has_neighbor(r, route_direction_e'(d))) n++;
      end
    end
    return n;
  endfunction

  localparam int unsigned NumLinks = num_links();

  // Dense index in [0, NumLinks) of the link leaving router r toward `dir`, in
  // (router, direction) row-major order. Caller must check has_neighbor first.
  function automatic int unsigned link_index(int unsigned r, route_direction_e dir);
    int unsigned n = 0;
    for (int unsigned rr = 0; rr < NumRouters; rr++) begin
      for (int unsigned d = 0; d < 4; d++) begin
        if (rr == r && d == 32'(dir)) return n;
        if (has_neighbor(rr, route_direction_e'(d))) n++;
      end
    end
    return n;
  endfunction

  // ---- Path model -----------------------------------------------------------
  // Ordered router indices a flit entering at (src_x, src_y) for `dst`
  // traverses, ending at the ejecting router. One hop at a time through the
  // shared XY model floo_tb_common_pkg::xy_out_port. Terminates for any finite
  // destination (each step moves one coordinate toward dst).
  function automatic void exp_path(
      input  int unsigned src_x, input int unsigned src_y, input xy_id_t dst,
      output int unsigned path[$]);
    int unsigned cx, cy;
    route_direction_e dir;
    cx = src_x;
    cy = src_y;
    path.delete();
    path.push_back(router_idx(cx, cy));
    forever begin
      dir = xy_out_port(cx, cy, dst);
      if (dir == Eject) return;
      case (dir)
        North: cy++;
        South: cy--;
        East:  cx++;
        West:  cx--;
        default: ; // unreachable
      endcase
      path.push_back(router_idx(cx, cy));
    end
  endfunction

  // Router-to-router links a flit from `src` to `dst` crosses (path size - 1).
  // Only meaningful when id_in_mesh(src) && id_in_mesh(dst); port_id is ignored.
  function automatic int unsigned hops_between(xy_id_t src, xy_id_t dst);
    int unsigned path[$];
    exp_path(32'(src.x), 32'(src.y), dst, path);
    return path.size() - 1;
  endfunction

endpackage : floo_tb_mesh_pkg
