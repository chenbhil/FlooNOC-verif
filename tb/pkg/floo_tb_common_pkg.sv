// -----------------------------------------------------------------------------
// Bench-neutral (non-UVM) types shared by every FlooNoC bench: the concrete
// flit/header/ID types built from FlooNoC's own typedef macros, and the XY
// routing reference model.
//
// Values come from the FLOO_VERIF_* config macros, which the BENCH defines
// before this file is compiled: each bench lists its own config header first
// (config/dut_config.svh for the router, config/dut_config_mesh.svh for the
// mesh). The benches never share a compile (KI-6), so one
// package with different values per build is safe. An undefined macro is a
// loud compile error, never a silent default.
// -----------------------------------------------------------------------------
`include "floo_noc/typedef.svh"

package floo_tb_common_pkg;

  import floo_pkg::*;

  localparam int unsigned NumPorts  = `FLOO_VERIF_NUM_PORTS;
  localparam int unsigned FlitDataW = `FLOO_VERIF_FLIT_DATA_W;

  typedef logic [`FLOO_VERIF_X_BITS-1:0]       x_bits_t;
  typedef logic [`FLOO_VERIF_Y_BITS-1:0]       y_bits_t;
  typedef logic [`FLOO_VERIF_PORT_ID_BITS-1:0] port_id_t;
  typedef logic [FlitDataW-1:0]                payload_t;

  // Concrete DUT types from FlooNoC's own macros (hw/include/floo_noc/typedef.svh).
  // xy_id_t is struct packed {x, y, port_id}: port_id is the low bits.
  `FLOO_TYPEDEF_XY_NODE_ID_T(xy_id_t, x_bits_t, y_bits_t, port_id_t)
  `FLOO_TYPEDEF_HDR_T(hdr_t, xy_id_t, xy_id_t, logic, logic)
  `FLOO_TYPEDEF_GENERIC_FLIT_T(req, hdr_t, payload_t)

  typedef floo_req_generic_flit_t flit_t;

  // Reference model of the DUT's XY routing rule for a router at (cur_x,
  // cur_y). Source: hw/floo_route_select.sv (gen_xy_routing) and the
  // direction enum in hw/floo_pkg.sv (North=0, East=1, South=2, West=3,
  // Eject=4). X is resolved first, then Y, then eject. The one model both
  // benches use: the router scoreboard at its own position, the mesh's RM8
  // check at every hop (SP2).
  function automatic route_direction_e xy_out_port(int unsigned cur_x, int unsigned cur_y,
                                                   xy_id_t dst);
    if (32'(dst.x) == cur_x && 32'(dst.y) == cur_y) begin
      return Eject;
    end else if (32'(dst.x) != cur_x) begin
      return (32'(dst.x) < cur_x) ? West : East;
    end else begin
      return (32'(dst.y) < cur_y) ? South : North;
    end
  endfunction

  function automatic string dir_name(int unsigned p);
    case (p)
      32'(North): return "North";
      32'(East):  return "East";
      32'(South): return "South";
      32'(West):  return "West";
      32'(Eject): return "Eject";
      default:    return $sformatf("port%0d", p);
    endcase
  endfunction

endpackage : floo_tb_common_pkg
