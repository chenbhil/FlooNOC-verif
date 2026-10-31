// -----------------------------------------------------------------------------
// Router env configuration. Default: every port active (the standalone
// router bench). A port set UVM_PASSIVE gets a monitor only; something else
// (a stub, a real NI) drives its pins.
// -----------------------------------------------------------------------------
class floonoc_router_env_cfg extends uvm_object;

  `uvm_object_utils(floonoc_router_env_cfg)

  uvm_active_passive_enum port_active [NumPorts];

  function new(string name = "floonoc_router_env_cfg");
    super.new(name);
    foreach (port_active[p]) port_active[p] = UVM_ACTIVE;
  endfunction

endclass : floonoc_router_env_cfg
