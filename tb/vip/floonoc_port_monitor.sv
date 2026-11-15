// -----------------------------------------------------------------------------
// Monitor for ONE port: publishes every input handshake (in_ap) and output
// handshake (out_ap) as a NEW base item, stamped with the handshake time.
// Backpressure (valid && !ready) seen while a flit waited is recorded.
//
// It is the only component a passive agent builds, so every scoreboard and
// coverage collector is fed from here.
//
// Source check: the bench says what hdr.src_id must be on this port's input
// ("exp_src_id", xy_id_t) — router bench: the port's own tag; mesh: the
// router's coordinates. "check_src_id" (bit, default 1) turns it off, e.g.
// for a real NI with its own ID encoding.
//
// "port_name" (string, optional) labels this port in messages and on the items
// it publishes; default dir_name(port_idx). The mesh sets "R<r>".
// -----------------------------------------------------------------------------
class floonoc_port_monitor extends uvm_monitor;

  `uvm_component_utils(floonoc_port_monitor)

  virtual floonoc_port_if vif;
  int unsigned            port_idx;
  bit                     check_src_id = 1'b1;
  xy_id_t                 exp_src_id;
  string                  port_name;

  uvm_analysis_port #(floonoc_flit_item) in_ap;
  uvm_analysis_port #(floonoc_flit_item) out_ap;

  protected bit in_bp;
  protected bit out_bp;
  // clocks with valid low since the previous handshake on each side; stamped
  // on the published item as idle_before (X/Z valid counts as low)
  protected int unsigned in_idle;
  protected int unsigned out_idle;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    in_ap  = new("in_ap", this);
    out_ap = new("out_ap", this);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(virtual floonoc_port_if)::get(this, "", "port_vif", vif)) begin
      `uvm_fatal("MON", "port_vif (floonoc_port_if) not found in config_db")
    end
    if (!uvm_config_db#(int unsigned)::get(this, "", "port_idx", port_idx)) begin
      `uvm_fatal("MON", "port_idx not found in config_db")
    end
    if (!uvm_config_db#(string)::get(this, "", "port_name", port_name)) port_name = dir_name(port_idx);
    void'(uvm_config_db#(bit)::get(this, "", "check_src_id", check_src_id));
    if (check_src_id && !uvm_config_db#(xy_id_t)::get(this, "", "exp_src_id", exp_src_id)) begin
      `uvm_fatal("MON", "check_src_id is on but exp_src_id was not set")
    end
  endfunction

  // same_flit() only covers src_id/dst_id/payload/last. Everything else on
  // the wire (rob_req, rob_idx, collective_mask, atop, axi_ch,
  // collective_op, any reserved bits) must be exactly what as_flit() drives
  // (0), and `last` is whatever from_flit() just read, so it round-trips.
  // 4-state compare so an X/Z bit is caught too.
  protected function void check_flit_fields(flit_t f, floonoc_flit_item item, string side);
    if (f !== item.as_flit()) begin
      `uvm_error("MON_HDR", $sformatf(
        "%s flit at port %0d(%s) has header/payload bits other than what as_flit() drives: wire=0x%h expected=0x%h",
        side, port_idx, port_name, f, item.as_flit()))
    end
  endfunction

  virtual task run_phase(uvm_phase phase);
    floonoc_flit_item item;
    flit_t            f;
    wait (vif.rst_n === 1'b1);
    forever begin
      @(posedge vif.clk);
      if (vif.valid_in !== 1'b1) in_idle++;
      if (vif.valid_out !== 1'b1) out_idle++;
      if (vif.valid_in === 1'b1 && vif.ready_in !== 1'b1) in_bp = 1'b1;
      if (vif.valid_in === 1'b1 && vif.ready_in === 1'b1) begin
        f = vif.data_in;
        if (check_src_id && f.hdr.src_id !== exp_src_id) begin
          `uvm_error("MON", $sformatf(
            "input flit at port %0d(%s) carries hdr.src_id (%0d,%0d,%0d), expected (%0d,%0d,%0d)",
            port_idx, port_name, f.hdr.src_id.x, f.hdr.src_id.y, f.hdr.src_id.port_id,
            exp_src_id.x, exp_src_id.y, exp_src_id.port_id))
        end
        item = floonoc_flit_item::type_id::create($sformatf("mon_in_p%0d", port_idx));
        item.from_flit(f, port_idx, /*is_output*/ 1'b0, in_bp, port_name);
        item.accept_time = $realtime;
        item.idle_before = in_idle;
        in_idle = 0;
        check_flit_fields(f, item, "input");
        in_bp = 1'b0;
        `uvm_info("MON", {"in : ", item.convert2string()}, UVM_HIGH)
        in_ap.write(item);
      end
      if (vif.valid_out === 1'b1 && vif.ready_out !== 1'b1) out_bp = 1'b1;
      if (vif.valid_out === 1'b1 && vif.ready_out === 1'b1) begin
        item = floonoc_flit_item::type_id::create($sformatf("mon_out_p%0d", port_idx));
        item.from_flit(vif.data_out, port_idx, /*is_output*/ 1'b1, out_bp, port_name);
        item.obs_time = $realtime;
        item.idle_before = out_idle;
        out_idle = 0;
        check_flit_fields(vif.data_out, item, "output");
        out_bp = 1'b0;
        `uvm_info("MON", {"out: ", item.convert2string()}, UVM_HIGH)
        out_ap.write(item);
      end
    end
  endtask

endclass : floonoc_port_monitor
