// -----------------------------------------------------------------------------
// Virtual sequencer: handles to every endpoint agent's sequencer (null for a
// passive port), the shared Eject-ready control, and the read-only all-routers
// tap floonoc_mesh_if (clock/reset for clock-aligned waits; config_db
// "mesh_vif"). Filled in by floonoc_mesh_env::connect_phase.
// -----------------------------------------------------------------------------
class floonoc_mesh_vsequencer extends uvm_sequencer;

  `uvm_component_utils(floonoc_mesh_vsequencer)

  floonoc_port_sequencer  sqr [NumRouters];
  floonoc_mesh_ready_ctrl ready_ctrl;
  virtual floonoc_mesh_if vif;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(virtual floonoc_mesh_if)::get(this, "", "mesh_vif", vif)) begin
      `uvm_fatal("VSQR", "mesh_vif (read-only floonoc_mesh_if tap) not found in config_db")
    end
  endfunction

endclass : floonoc_mesh_vsequencer
