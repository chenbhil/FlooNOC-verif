// -----------------------------------------------------------------------------
// Virtual sequencer: one handle per port sequencer (null for a passive port)
// and a port interface used only for clock-aligned waits ("clk_vif").
// -----------------------------------------------------------------------------
class floonoc_router_vsequencer extends uvm_sequencer;

  `uvm_component_utils(floonoc_router_vsequencer)

  floonoc_port_sequencer  sqr [NumPorts];
  virtual floonoc_port_if vif;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(virtual floonoc_port_if)::get(this, "", "clk_vif", vif)) begin
      `uvm_fatal("VSQR", "clk_vif not found in config_db")
    end
  endfunction

endclass : floonoc_router_vsequencer
