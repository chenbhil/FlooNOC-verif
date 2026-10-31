// -----------------------------------------------------------------------------
// Stimulus checker for ONE active port agent: did the driver put on the wire
// what the sequence asked for?
//
//   exp_imp <- drv.sent_ap  (clone of the sequence's item, after the handshake)
//   obs_imp <- mon.in_ap    (decoded from the wire at the handshake edge)
//
// Both describe the same accepted flits in the same order (one outstanding
// flit per port), so an in-order compare is exact. Which write arrives first
// for a flit is not fixed (same edge, different processes), so both sides
// queue and matching happens whenever both heads exist.
//
// Why it exists: scoreboards take their expectations from MONITORS (so a port
// can be passive). A driver encode bug (x/y swapped, say) would then be
// self-certifying — wrong header on the wire, decoded into the same wrong
// expectation, routed there by the DUT, scored as a match. This compare
// against the sequence's intent is what still catches it (N4 / NM6).
// Built only when the agent is UVM_ACTIVE: a passive port has no intent.
// -----------------------------------------------------------------------------
`uvm_analysis_imp_decl(_stim_exp)
`uvm_analysis_imp_decl(_stim_obs)

class floonoc_stim_checker extends uvm_component;

  `uvm_component_utils(floonoc_stim_checker)

  uvm_analysis_imp_stim_exp #(floonoc_flit_item, floonoc_stim_checker) exp_imp;
  uvm_analysis_imp_stim_obs #(floonoc_flit_item, floonoc_stim_checker) obs_imp;

  protected floonoc_flit_item exp_q[$];
  protected floonoc_flit_item obs_q[$];

  int unsigned n_checked;
  int unsigned n_bad;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    exp_imp = new("exp_imp", this);
    obs_imp = new("obs_imp", this);
  endfunction

  // Neither side is modified here, so the shared handles are stored as-is.
  virtual function void write_stim_exp(floonoc_flit_item t);
    exp_q.push_back(t);
    try_match();
  endfunction

  virtual function void write_stim_obs(floonoc_flit_item t);
    obs_q.push_back(t);
    try_match();
  endfunction

  function int unsigned n_unmatched();
    return exp_q.size() + obs_q.size();
  endfunction

  protected function void try_match();
    floonoc_flit_item e;
    floonoc_flit_item o;
    while (exp_q.size() > 0 && obs_q.size() > 0) begin
      e = exp_q.pop_front();
      o = obs_q.pop_front();
      n_checked++;
      if (!e.same_flit(o)) begin
        n_bad++;
        `uvm_error("STIM", $sformatf(
          "stimulus mismatch at port %0d: sequence intended %s, wire carried %s",
          e.in_port, e.convert2string(), o.convert2string()))
      end
    end
  endfunction

  virtual function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    if (n_checked == 0) begin
      `uvm_warning("STIM", "stimulus checker compared nothing (no flit was driven on this port)")
    end
    if (n_unmatched() != 0) begin
      `uvm_error("STIM", $sformatf(
        "stimulus left unmatched: %0d intended flit(s) never seen on the wire, %0d wire flit(s) never sent by the driver",
        exp_q.size(), obs_q.size()))
    end
  endfunction

  virtual function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    `uvm_info("STIM", $sformatf("checked=%0d mismatched=%0d", n_checked, n_bad), UVM_MEDIUM)
  endfunction

endclass : floonoc_stim_checker
