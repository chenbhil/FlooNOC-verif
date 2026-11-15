// -----------------------------------------------------------------------------
// Driver for ONE port: turns items into a valid/ready handshake on the port's
// input side (valid and data held until ready, mirroring the DUT's
// StableValidIn assertion) and acts as a legal random sink on its output side.
//
// Config (config_db, from the agent): "port_vif", "port_idx"; optional
// "ready_pct" (int, % of cycles ready_out is high; 0 = never) and
// "corrupt_encode_idx" and "drop_last_idx" (fault injection only).
//
// An item with pre_gap > 0 is held back that many clock edges with valid low
// before it is presented (idle cycle inside or between packets). pre_gap == 0
// takes exactly the code path of a single-flit-only bench: no extra edge, no
// extra delta.
//
// sent_ap publishes a CLONE of the sequence's item once the DUT accepted it
// (an "accepted" event, never merely "requested"). Its consumer is this
// agent's stimulus checker.
//
// Timing discipline: pins driven with non-blocking assignments at posedge,
// DUT outputs read at posedge (pre-edge values), matching SVA sampling under
// the Verilator --timing scheduler.
// -----------------------------------------------------------------------------
class floonoc_port_driver extends uvm_driver #(floonoc_flit_item);

  `uvm_component_utils(floonoc_port_driver)

  virtual floonoc_port_if vif;
  int unsigned            port_idx;
  int unsigned            ready_pct = 80;

  // Fault injection ONLY: drive this driver's Nth flit (0-based) with dst x
  // and y swapped on the wire while sent_ap publishes the true intent.
  int corrupt_encode_idx = -1;
  // Fault injection ONLY: drive this driver's Nth flit (0-based) with hdr.last
  // forced to 0 on the wire while sent_ap publishes the true intent.
  int drop_last_idx = -1;
  protected int unsigned n_driven;

  uvm_analysis_port #(floonoc_flit_item) sent_ap;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    sent_ap = new("sent_ap", this);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    int rp;
    super.build_phase(phase);
    if (!uvm_config_db#(virtual floonoc_port_if)::get(this, "", "port_vif", vif)) begin
      `uvm_fatal("DRV", "port_vif (floonoc_port_if) not found in config_db")
    end
    if (!uvm_config_db#(int unsigned)::get(this, "", "port_idx", port_idx)) begin
      `uvm_fatal("DRV", "port_idx not found in config_db")
    end
    if (uvm_config_db#(int)::get(this, "", "ready_pct", rp)) begin
      if (rp < 0) rp = 0;
      ready_pct = unsigned'(rp);
    end
    void'(uvm_config_db#(int)::get(this, "", "corrupt_encode_idx", corrupt_encode_idx));
    void'(uvm_config_db#(int)::get(this, "", "drop_last_idx", drop_last_idx));
  endfunction

  // Output-side ready for this cycle. SP2's mesh driver overrides this to add
  // its shared hold / percentage-override control.
  virtual function bit ready_now();
    return bit'($urandom_range(99) < ready_pct);
  endfunction

  virtual task run_phase(uvm_phase phase);
    floonoc_flit_item item;
    vif.valid_in  <= 1'b0;
    vif.data_in   <= '0;
    vif.ready_out <= 1'b1;
    fork
      drive_output_ready();
    join_none
    wait (vif.rst_n === 1'b1);
    @(posedge vif.clk);
    forever begin
      seq_item_port.get_next_item(item);
      drive_flit(item);
      seq_item_port.item_done();
    end
  endtask

  task drive_flit(floonoc_flit_item item);
    floonoc_flit_item sent_item;
    flit_t            f;
    item.prepare();   // wire fields in sync with the bench's stimulus fields
    if (item.in_port != port_idx) begin
      `uvm_fatal("DRV", $sformatf(
        "driver for port %0d was handed an item for port %0d (sequence started on the wrong sequencer): %s",
        port_idx, item.in_port, item.convert2string()))
    end
    if (item.dst_override_en) item.dst_id = item.dst_override;   // lying body, after prepare()
    f = item.as_flit();
    if (int'(n_driven) == corrupt_encode_idx) begin
      f.hdr.dst_id.x = x_bits_t'(item.dst_id.y);
      f.hdr.dst_id.y = y_bits_t'(item.dst_id.x);
      `uvm_info("DRV_NEG", $sformatf("injected x/y-swapped encode on driven flit #%0d (intent %s)",
                n_driven, item.convert2string()), UVM_LOW)
    end
    if (int'(n_driven) == drop_last_idx) begin
      f.hdr.last = 1'b0;
      `uvm_info("DRV_NEG", $sformatf("dropped hdr.last on driven flit #%0d (intent %s)",
                n_driven, item.convert2string()), UVM_LOW)
    end
    n_driven++;
    if (item.pre_gap > 0) repeat (item.pre_gap) @(posedge vif.clk);
    vif.valid_in <= 1'b1;
    vif.data_in  <= f;
    do begin
      @(posedge vif.clk);
    end while (!(vif.valid_in === 1'b1 && vif.ready_in === 1'b1));
    vif.valid_in <= 1'b0;
    item.accept_time = $realtime;
    `uvm_info("DRV", {"sent: ", item.convert2string()}, UVM_HIGH)
    if (!$cast(sent_item, item.clone())) begin
      `uvm_fatal("DRV", "floonoc_port_driver::drive_flit: $cast of item.clone() failed")
    end
    sent_ap.write(sent_item);
  endtask

  task drive_output_ready();
    forever begin
      @(posedge vif.clk);
      vif.ready_out <= ready_now();
    end
  endtask

endclass : floonoc_port_driver
