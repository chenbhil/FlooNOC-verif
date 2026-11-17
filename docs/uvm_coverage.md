# UVM Methodology Coverage

The [verification plan](verification_plan.md) is organized around the *DUT
requirements* (what `floo_router` must do). This document is the orthogonal
**methodology** view: which UVM (IEEE 1800.2) constructs this bench actually
exercises, and where. Every row points at real source you can open.

Standards column names the relevant UVM area (base-class group / facility)
rather than clause numbers — deliberately, to avoid citing a clause we have
not verified against the standard text.

## Component hierarchy & factory

| Construct | Exercised in | Role in this bench | UVM area |
|---|---|---|---|
| `uvm_test` | `tb/tests/floonoc_smoke_test.sv`; negative tests `tb/tests/floonoc_negative_tests.sv`; ladder tests `tb/tests/floonoc_router_ladder_tests.sv`, `floonoc_unit_tests.sv` | top-level test; builds env, runs sequence under objection, reports | Component classes |
| `uvm_env` | `tb/env/floonoc_router_env.sv` | container for 5 port agents, scoreboard, coverage, virtual sequencer | Component classes |
| `uvm_agent` | `tb/vip/floonoc_port_agent.sv` | one port: monitor always; sequencer + driver + stimulus checker when active | Component classes |
| per-port agent with `is_active` | `floonoc_port_agent` x5 (router) | any port can be passive; the router env config selects it | rung 6 passive Eject |
| `uvm_driver #(T)` | `tb/vip/floonoc_port_driver.sv` | pulls items, drives flits onto one port's vif | Component classes |
| `uvm_monitor` | `tb/vip/floonoc_port_monitor.sv` | samples one port's handshakes, publishes observed flits | Component classes |
| `uvm_scoreboard` | `tb/env/floonoc_scoreboard.sv` | routing / integrity / loss / ordering checks | Component classes |
| `uvm_subscriber #(T)` | `tb/coverage/floonoc_cov.sv` | covergroup sampling off the delivered-flit stream | Component classes |
| `uvm_sequencer #(T)` | `floonoc_port_agent` (typedef); `tb/sequences/floonoc_router_vsequencer.sv` (virtual) | arbitrates sequence items to the driver; holds the 5 port sequencers | Sequences |
| `` `uvm_component_utils `` | every component | factory registration of components | Factory / macros |
| `` `uvm_object_utils `` | `floonoc_flit_item.sv`, `floonoc_router_flit_item.sv`, `floonoc_smoke_seq.sv` | factory registration of objects | Factory / macros |
| `run_test()` | `tb/top/tb_top.sv` | factory-driven test entry from the HDL top | Factory / phasing |

## Stimulus (sequences)

| Construct | Exercised in | Role in this bench | UVM area |
|---|---|---|---|
| `uvm_sequence_item` (class hierarchy) | `tb/vip/floonoc_flit_item.sv` (base) + `tb/sequences/floonoc_router_flit_item.sv` | wire-level flit; router subclass adds rand `src_port`, `dst_x/y`, legality constraints and `post_randomize` | Sequences |
| class hierarchy item + `post_randomize` | `floonoc_router_flit_item` | stimulus fields -> wire fields | unit rung 3 |
| `uvm_sequence #(T)` | `tb/vip/floonoc_port_send_seq.sv` | sends a list of items on one port sequencer | Sequences |
| `uvm_declare_p_sequencer` virtual sequence | `tb/sequences/floonoc_smoke_seq.sv` on `floonoc_router_vsequencer` | 10 directed + 15 random + 8 concurrent rounds, each flit on its own port's sequencer | smoke, ladder |
| `fork/join_none` + `wait fork` in a sequence | `send_parallel` in `floonoc_smoke_seq` | several flits started in the same cycle on different ports | rungs 4-5, concurrent phase |
| `start_item` / `finish_item` | `floonoc_port_send_seq.sv` | sequence-side of the sequencer/driver handshake | Sequences |
| `seq_item_port.get_next_item` / `item_done` | `floonoc_port_driver.sv` | driver-side of the same handshake | Sequences |
| `seq_item_port.connect(seq_item_export)` | `floonoc_port_agent.sv` | wires driver to sequencer in `connect_phase` | Sequences / TLM |
| `uvm_comparer` `check_type` pitfall avoided | `same_flit()` in `floonoc_flit_item.sv` | `compare()` across item classes always fails, so identity is `same_flit()` | unit rung 2 |

## Analysis / TLM

| Construct | Exercised in | Role in this bench | UVM area |
|---|---|---|---|
| `uvm_analysis_port #(T)` | `tb/vip/floonoc_port_monitor.sv` (`in_ap`, `out_ap`); `tb/vip/floonoc_port_driver.sv` (`sent_ap`) | monitor broadcasts accepted + delivered flits; driver publishes a clone of each item's intent once accepted (consumed by the stimulus checker) | TLM analysis |
| `` `uvm_analysis_imp_decl(_in/_out) `` | `tb/env/floonoc_scoreboard.sv:16-17` | two distinct analysis exports into one scoreboard | TLM analysis |
| analysis `connect` (monitors → sb, monitor → cov, driver + monitor → stim checker) | `tb/env/floonoc_router_env.sv`, `floonoc_port_agent.sv` (connect_phase) | scoreboard expectations from each monitor's `in_ap`, observations from `out_ap`; intent vs wire in the stimulus checker | TLM analysis |
| `clone()` / hand-written `do_copy` / `do_compare` | `tb/vip/floonoc_flit_item.sv` | field macros avoided (Verilator width warnings); without `do_copy`, `clone()` would copy nothing | Objects |

## Configuration & phasing

| Construct | Exercised in | Role in this bench | UVM area |
|---|---|---|---|
| `uvm_config_db#(virtual if)::set/get` | set `tb/top/tb_top.sv` (generate loop, one `port_vif` per port); get `floonoc_port_driver.sv`, `floonoc_port_monitor.sv` | publishes the virtual interface to the components | Config / resource DB |
| `uvm_config_db#(int)::set/get` (knobs) | `floonoc_port_driver.sv` (`ready_pct`, `corrupt_encode_idx`), `floonoc_port_monitor.sv` (`exp_src_id`, `check_src_id`), `floonoc_scoreboard.sv`, negative tests `floonoc_negative_tests.sv` | backpressure % + fault-injection indices for negative tests | Config / resource DB |
| standard phases (`build`/`connect`/`run`/`check`/`report`) | all components | canonical UVM phase flow | Phasing |
| `raise_objection` / `drop_objection` | `tb/tests/floonoc_smoke_test.sv` | keeps `run_phase` alive while the sequence + drain complete | Phasing / objections |

## Reporting

| Construct | Exercised in | Role in this bench | UVM area |
|---|---|---|---|
| `` `uvm_info / `uvm_error / `uvm_fatal `` | throughout (tests, scoreboard, driver, monitor) | structured messaging; errors gate pass/fail | Reporting |
| `uvm_report_server::get_server()` | `tb/tests/floonoc_smoke_test.sv:76` | reads final `UVM_ERROR` count for the result banner | Reporting |

## Mesh bench functional coverage

`tb/coverage/floonoc_mesh_cov.sv`, a `uvm_subscriber #(floonoc_flit_item)`
connected to every endpoint monitor's **output** analysis port, so every
sample is a flit the DUT actually delivered. It samples base items: router
indices come from the wire IDs, and an ID outside the mesh is not sampled
(`id_in_mesh`); the scoreboard reports that case.

| Coverpoint | Samples | Bins | Derived from |
|---|---|---|---|
| `cp_src_router` | `router_of(t.src_id)` | one bin per router | `NumRouters` |
| `cp_dst_router` | `t.out_port`, the Eject port it surfaced on | one bin per router | `NumRouters` |
| `cp_hops` | `hops_between(t.src_id, t.dst_id)` | `[1:MeshDiameter]` | `MeshDiameter = MeshX+MeshY-2` |
| `cp_backpressure` | `t.backpressured` | `stalled` / `free` | — |
| `x_src_dst` | cross of `cp_src_router` x `cp_dst_router` | `NumRouters^2` | see the ceiling note below |

No bin range is hardcoded: a larger mesh in `config/dut_config_mesh.svh`
rescales all of them with no edit here.

`cp_dst_router` deliberately samples the **observed** exit router rather than
the predicted destination, so coverage records what the DUT did, not what the
model expected. A misroute therefore shows up in coverage as well as in the
scoreboard.

### Read `x_src_dst` against a 75% ceiling, not 100%

`c_legal_route` forbids `src_router == dst_router`, so `NumRouters` of the
`NumRouters^2` cross bins are structurally unreachable — 4 of 16 on a 2x2
mesh, capping the cross at `(N^2-N)/N^2` = **75%**.

That would normally be expressed as
`ignore_bins loopback = x_src_dst with (cp_src_router == cp_dst_router);`,
but **Verilator 5.052 cannot parse a `with` clause on a cross**:

```
%Error: tb/coverage/floonoc_mesh_cov.sv:42:40: syntax error, unexpected
        with-then-(, expecting '('
```

The alternative — hand-enumerating `binsof`/`intersect` per router — would
hardcode the mesh size, which is exactly the genericity the file is built to
keep, and Verilator 5.052 does not honour it anyway: it parses but is ignored
(`COVERIGN`, no effect on the score; Verilator covergroup roadmap items
FC-024 to FC-026). So the `with` form is selected by simulator in
`floonoc_mesh_cov.sv`:

- `ifdef VERILATOR`: the bare cross. The 75% ceiling (and the numbers below)
  apply, and this is what every Verilator figure in these docs uses.
- any other simulator: the cross carries
  `ignore_bins loopback = x_src_dst with (cp_src_router == cp_dst_router);`.
  Checked on xezim 0.11.4 (git 0f4d2fcf, not the latest upstream): the 2x2
  smoke `flit_cg` reads 100.0% with the ignore and 95.0% with the bare cross
  (`-D VERILATOR` forces the bare form), test still 30/30. A 4x4 repro of the
  construct gives the same result on xezim (91.7% to 100%) and, on Verilator,
  a syntax error for `with` and no effect for `intersect`.

Measured on the 30-flit smoke run (15 directed + 15 random), `make cov-mesh`:

| Item | Result |
|---|---|
| `flit_cg` overall | **85.7% (24/28)** |
| `cp_src_router` | 100% (4/4) |
| `cp_dst_router` | 100% (4/4) |
| `cp_hops` | 100% (2/2) |
| `cp_backpressure` | 100% (2/2) |
| `x_src_dst` | **75% (12/16)** — at the ceiling |
| `link_cg` (`floonoc_mesh_link_cov`) | **100% (8/8 links)**, 40 observed hops |
| aggregate functional (`make cov-mesh`) | **88.9% (32/36)** |

The four unhit cross bins are exactly `r[0]_x_r[0]`, `r[1]_x_r[1]`,
`r[2]_x_r[2]` and `r[3]_x_r[3]`: the `src == dst` diagonal. All 12 legal
pairs are hit. There is no stimulus gap behind the 85.7% — it is 24 of 28
with 4 bins unreachable by construction, and 24 of 24 reachable bins hit.

### Link coverage

`floonoc_mesh_link_cov` subscribes to `floonoc_mesh_link_monitor::hop_ap` and
has one bin per directed router-to-router link that exists. The bins run over
`link_index()`, a dense numbering of the `(router, direction)` pairs for
which `has_neighbor()` holds (`NumLinks`, 8 on 2x2). Boundary directions
therefore have no bin at all, and nothing is hardcoded to 2x2. This is the
workaround for Verilator 5.052 not parsing `with` on bins. The directed phase
crosses every link in both directions, so the smoke run reads 100%.

### Hotspot contention coverage (only in `floonoc_mesh_hotspot_test`)

`floonoc_mesh_hotspot_monitor` (created only when a test sets
`hotspot_target`, so the smoke numbers above are unchanged) holds three
covergroups over the target router T:
- `cg_stall`: each of T's N/E/S/W inputs seen stalled (valid && !ready);
- `cg_all_stalled`: every live input stalled in one cycle;
- `cg_requesting`: 1–4 of T's inputs presenting a flit for T when T's Eject
  handshakes.

The bins are over T's four directions. That is fixed by the 5-port router,
not by mesh size: Verilator 5.052 rejects covergroup constructor arguments in
bin ranges ("Non-constant expression in array bins range"). So a T with fewer
than four neighbors (2x2) has structurally unreachable bins, like the
`x_src_dst` diagonal. All three read 100% at every size from 3x3 up; at 2x2
`cg_stall` and `cg_requesting` read 50%, with 2 live inputs.

### Stimulus architecture (mesh)

| Construct | Where | Role |
|---|---|---|
| shared per-port agent (is_active) | `floonoc_port_agent` `ep_<r>` (`port_idx` = router) | reuse under a system TB; passive builds the monitor only |
| `uvm_config_db` per instance | env → `ep_<r>` `port_idx`, `exp_src_id`, `port_name` | identical components, per-port identity |
| config_db glob (`env.ep_*.drv`) | NM3 `ready_pct`, `ready_ctrl` | one knob reaching every endpoint driver |
| instance factory override | `floonoc_port_driver` → `floonoc_mesh_port_driver` at `ep_*.drv` | bench flavour of a shared component |
| virtual sequencer + `` `uvm_declare_p_sequencer `` | `floonoc_mesh_vsequencer`, smoke + hotspot sequences | sequences reach every per-router sequencer |
| `floonoc_port_send_seq` on `ep_<r>.sqr` | smoke, hotspot, ladder | per-source item lists |
| `fork ... join_none` + `wait fork` in a sequence | `floonoc_mesh_hotspot_seq` | same-timestep start of every source |
| shared control `uvm_object` via config_db | `floonoc_mesh_ready_ctrl` | deterministic Eject hold/release, no timing guesses |
| several analysis ports into one imp | every `ep_<r>.mon.in_ap` → `sb.in_imp` | expectations from the wire |
| uvm_agent `is_active` via config_db enum | `floonoc_mesh_env_cfg.ep_active` | `floonoc_mesh_passive_test` |
| third/fourth `uvm_analysis_imp_decl` | `_mesh_hop` (scoreboard), `_mesh_hs_in` (hotspot monitor) | unique suffixes, per the rule |

New mesh components for the per-hop path check (RM8):
`floonoc_mesh_link_if` (read-only interface), `floonoc_mesh_link_monitor`
(passive `uvm_monitor`), `floonoc_mesh_hop_item` (`uvm_sequence_item` with a
hand-written `do_copy`), a third `` `uvm_analysis_imp_decl(_mesh_hop) `` export
on the scoreboard, and `floonoc_mesh_link_cov` (`uvm_subscriber`).

## Not exercised at this milestone

Intentionally out of scope for a smoke bench (candidates for later milestones,
see [verification_plan.md](verification_plan.md) "Next-milestone candidates"):
RAL / register model, virtual sequences & virtual sequencers, callbacks,
heartbeat, `uvm_event`/`uvm_barrier` synchronization, phase jumping / custom
phases, and factory type/instance overrides (registration is exercised;
override-based substitution is not).
