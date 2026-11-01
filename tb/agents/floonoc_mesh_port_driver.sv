// -----------------------------------------------------------------------------
// Mesh flavour of the shared port driver: same handshake and sink, plus the
// shared floonoc_mesh_ready_ctrl on the Eject OUTPUT ready. Precedence per
// cycle (unchanged from the old mesh driver): hold -> 0; pct_override >= 0 ->
// random at that %; otherwise the driver's ready_pct. floonoc_mesh_env
// installs it for every endpoint agent by an instance factory override, so
// the shared agent does not know it exists. port_idx is the router index.
// -----------------------------------------------------------------------------
class floonoc_mesh_port_driver extends floonoc_port_driver;

  `uvm_component_utils(floonoc_mesh_port_driver)

  floonoc_mesh_ready_ctrl ready_ctrl;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (port_idx >= NumRouters) begin
      `uvm_fatal("DRV", $sformatf("port_idx %0d outside a %0d-router mesh", port_idx, NumRouters))
    end
    if (!uvm_config_db#(floonoc_mesh_ready_ctrl)::get(this, "", "ready_ctrl", ready_ctrl)) begin
      `uvm_fatal("DRV", "ready_ctrl not found in config_db")
    end
  endfunction

  virtual function bit ready_now();
    if (ready_ctrl.hold[port_idx]) return 1'b0;
    if (ready_ctrl.pct_override[port_idx] >= 0) begin
      return bit'($urandom_range(99) < unsigned'(ready_ctrl.pct_override[port_idx]));
    end
    return super.ready_now();
  endfunction

endclass : floonoc_mesh_port_driver
