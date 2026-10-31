// -----------------------------------------------------------------------------
// Sends a prepared list of items on ONE port sequencer, blocking until each
// is accepted. Typed on the BASE item (pitfall: a sequence typed on a
// subclass, started on a base-typed sequencer, breaks on responses); the
// items themselves may be any subclass.
// -----------------------------------------------------------------------------
class floonoc_port_send_seq extends uvm_sequence #(floonoc_flit_item);

  `uvm_object_utils(floonoc_port_send_seq)

  floonoc_flit_item items[$];

  function new(string name = "floonoc_port_send_seq");
    super.new(name);
  endfunction

  virtual task body();
    foreach (items[i]) begin
      start_item(items[i]);
      finish_item(items[i]);
    end
  endtask

endclass : floonoc_port_send_seq
