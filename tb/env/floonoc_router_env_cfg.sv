// -----------------------------------------------------------------------------
// Router env configuration. Default: every port active (the standalone
// router bench). A port set UVM_PASSIVE gets a monitor only; something else
// (a stub, a real NI) drives its pins.
// -----------------------------------------------------------------------------
class floonoc_router_env_cfg extends uvm_object;

  `uvm_object_utils(floonoc_router_env_cfg)

  uvm_active_passive_enum port_active [NumPorts];

  // Clock period handed to every packet tracker (both sides). Feeds ONLY the
  // tracker's `stretched` flag (handshake spacing > 1.5 clocks). The `gapped`
  // flag is wire-measured by the monitor and does not use it. 10ns = tb_top's
  // clock (`always #5ns clk = ~clk`, tb/top/tb_top.sv).
  realtime clk_period = 10ns;

  function new(string name = "floonoc_router_env_cfg");
    super.new(name);
    foreach (port_active[p]) port_active[p] = UVM_ACTIVE;
  endfunction

endclass : floonoc_router_env_cfg
