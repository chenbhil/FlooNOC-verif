// -----------------------------------------------------------------------------
// Router-bench-only (non-UVM) constants and helpers. Everything a single
// floo_router bench knows that a mesh does not: the router's fixed position,
// its FIFO depths, and how this bench tags a flit's source.
//
// Source tag: this bench puts the INPUT PORT NUMBER in hdr.src_id (the router
// never reads src_id under XY routing). port_tag()/tag_port() are the only
// place that encoding is written down.
// -----------------------------------------------------------------------------
package floo_tb_router_pkg;

  import floo_pkg::*;
  import floo_tb_common_pkg::*;

  localparam int unsigned RouterX      = `FLOO_VERIF_ROUTER_X;
  localparam int unsigned RouterY      = `FLOO_VERIF_ROUTER_Y;
  localparam int unsigned InFifoDepth  = `FLOO_VERIF_IN_FIFO_DEPTH;
  localparam int unsigned OutFifoDepth = `FLOO_VERIF_OUT_FIFO_DEPTH;

  // XY model at this bench's router position.
  function automatic route_direction_e exp_out_port(xy_id_t dst);
    return xy_out_port(RouterX, RouterY, dst);
  endfunction

  function automatic xy_id_t port_tag(int unsigned p);
    return xy_id_t'($bits(xy_id_t)'(p));
  endfunction

  function automatic int unsigned tag_port(xy_id_t id);
    return 32'($bits(xy_id_t)'(id));
  endfunction

  // UVM instance name of port p's agent inside the router env: "port_north",
  // ... "port_eject". tb_top builds the same name for its config_db paths.
  function automatic string port_agent_name(int unsigned p);
    string s;
    s = dir_name(p);
    return {"port_", s.tolower()};
  endfunction

endpackage : floo_tb_router_pkg
