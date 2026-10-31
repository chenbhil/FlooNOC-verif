// -----------------------------------------------------------------------------
// Agent for ONE port. Standard UVM shape:
//   monitor                                   always
//   sequencer + driver + stimulus checker     only when is_active == UVM_ACTIVE
// The parent env sets "port_idx" and "is_active" on the agent; the agent
// passes port_idx down to its children. Whoever owns the pins sets
// "port_vif" at the agent's path ("<agent>.*").
// -----------------------------------------------------------------------------
typedef uvm_sequencer #(floonoc_flit_item) floonoc_port_sequencer;

class floonoc_port_agent extends uvm_agent;

  `uvm_component_utils(floonoc_port_agent)

  floonoc_port_sequencer sqr;        // null when passive
  floonoc_port_driver    drv;        // null when passive
  floonoc_stim_checker   stim_chk;   // null when passive
  floonoc_port_monitor   mon;
  int unsigned           port_idx;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);   // reads "is_active" (enum, int or string)
    if (!uvm_config_db#(int unsigned)::get(this, "", "port_idx", port_idx)) begin
      `uvm_fatal("AGT", "port_idx not found in config_db")
    end
    uvm_config_db#(int unsigned)::set(this, "*", "port_idx", port_idx);
    mon = floonoc_port_monitor::type_id::create("mon", this);
    if (get_is_active() == UVM_ACTIVE) begin
      sqr      = floonoc_port_sequencer::type_id::create("sqr", this);
      drv      = floonoc_port_driver::type_id::create("drv", this);
      stim_chk = floonoc_stim_checker::type_id::create("stim_chk", this);
    end
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    if (get_is_active() == UVM_ACTIVE) begin
      drv.seq_item_port.connect(sqr.seq_item_export);
      drv.sent_ap.connect(stim_chk.exp_imp);
      mon.in_ap.connect(stim_chk.obs_imp);
    end
  endfunction

endclass : floonoc_port_agent
