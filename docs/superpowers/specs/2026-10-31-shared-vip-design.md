# Shared VIP for the router and mesh benches — design

Status: **Sections 1–6 approved** (brainstorm 2026-10-31). Section 7 is a **preliminary** design that was
costed and deferred; it still needs its own brainstorm before any work. Section 8 lists open questions.


---

## 1. Goal and scope

Today the two benches share no testbench code. `floonoc_mesh_uvm_pkg` says it "deliberately shares NOTHING with
floonoc_uvm_pkg", because `floo_tb_types_pkg` and `floo_tb_mesh_types_pkg` export the same names with different
values (KI-6). The mesh agent, item, scoreboard and SVA are rewritten copies.

This design introduces real reuse between the benches:

1. **One port-level agent** (`floonoc_port_agent`) used by both: 5 instances in the router bench (one per
   N/E/S/W/Eject port), N instances in the mesh (one per router's Eject port).
2. **One flit item family**: a wire-level base class plus a router-stimulus and a mesh-stimulus subclass.
3. **One XY reference model** (`xy_out_port(cur_x, cur_y, dst)`): the router scoreboard uses it at the router's
   position; the mesh's RM8 hop check uses it at every hop.
4. **Passive-capable agents**: every scoreboard is fed from monitors, so any port can be passive (a real NI drives it
   in a system testbench). The A8 protection against a self-certifying driver encode bug moves into a per-agent
   stimulus checker.
5. **Multiple flits in flight in the router bench**: 5 independent port drivers, as the mesh already has per router.

Interview line: "one agent and one reference model across the router and the mesh bench; the mesh env runs passive so
it can be reused unchanged inside an NI/AXI-level system bench" (Section 9). Reusing the router env inside the mesh
was also designed, costed and deferred (Section 7).

**Why passive matters (the roadmap):** once NIs are attached, the router Eject ports become internal NI↔router wires
and the stimulus boundary moves to the NIs' AXI side (AXI VIPs). The flit-level drivers are then irrelevant; what is
reused is passive: the flit monitors on the NI↔router wires, the mesh scoreboard and RM8, checking the network in
isolation inside the system. That localises a failure to the network or to an NI. SP2's passive mode is the
prerequisite for that bench.

**Out of scope:** the NI/AXI-level bench itself (Section 9), reusing the router env inside the mesh (Section 7),
multi-flit packets (Section 9).

## 2. Decisions (brainstorm log)

| # | Question | Decision | Why |
|---|---|---|---|
| Q1 | Which reuse story | Horizontal and vertical considered; **vertical deferred** after costing (Q8) | Vertical adds no new bug catches beyond end-to-end + RM8 |
| Q2 | How shared code gets its types | **One common package, configured per build** | Benches never share a compile (KI-6), so one package with per-build values is safe; plain SV, low xezim risk |
| Q3 | Mesh hop checker | **RM8 stays**, now calling the shared XY model | (Q3 originally "replace with router scoreboards", moot after Q8) |
| Q5 | Item relationship | **Base + subclasses** (class layering, not sequence layering) | 1:1 mapping needs no translator; pitfalls in Section 6 |
| Q7 | Unit of reuse | **Per-port agents**, not one 5-port monitor per router | Drivers must be per port anyway (flits in flight); Eject must stand alone; port count is not fixed at 5 |
| a | Router bench concurrency | **Required.** Serial restructure first, concurrent phase second | Keeps one commit exactly comparable to the baseline |
| e | Test ladder layout | **Hybrid**: a DUT-less unit top for class-level shapes + in-bench directed rungs; one ladder per sub-project | Separate compile units isolate xezim parse/elab bugs |
| g | Proving "nothing changed" | **Exact log diff** for behavior-neutral commits, **semantic checks** for behavior changes | Exact diff only works while stimulus is identical |
| Q8 | Scope | **Reduced**: shared agent + item + XY model. Vertical reuse deferred | Section 7 table |
| — | Per-router hop ordering check (extend RM8) | **Dropped** | Only catches a FIFO reordering bug between different flows; low value |
| — | Multi-flit packets / wormhole lock | **Future item** (Section 9) | Never exercised by either bench today |
| — | Keep SP2's passive mode (env cfg, passive smoke) | **Yes**: an NI/AXI-level bench is on the roadmap | The mesh env is reused there passive; flit drivers are not. What blocks system use today is the driver-fed scoreboard and the missing passive mode, not the single all-router monitor |

## 3. Architecture

### Packages (one set per build; the two benches never share a compile)

| Package | Contents | Built in |
|---|---|---|
| `floo_tb_common_pkg` | `flit_t`, `hdr_t`, `xy_id_t`, `x_bits_t`, `y_bits_t`, `payload_t`, `FlitDataW`, `xy_out_port(cur_x, cur_y, dst)`, `dir_name()` | both |
| `floo_tb_mesh_pkg` | `MeshX`, `MeshY`, `NumRouters`, `MeshDiameter`, `router_x/y/idx`, `has_neighbor`, `exp_path`, `opposite_dir` | mesh only |
| `floonoc_vip_pkg` | `floonoc_flit_item`, `floonoc_port_agent` (+ driver, monitor, sequencer typedef), `floonoc_stim_checker` | both |
| `floonoc_router_tb_pkg` | `floonoc_router_flit_item`, router env + cfg, router scoreboard, coverage, sequences, tests | router only |
| `floonoc_mesh_tb_pkg` | `floonoc_mesh_flit_item`, mesh env + cfg, mesh scoreboard (incl. RM8), link monitor, hotspot, coverage, sequences, tests | mesh only |

`floo_tb_common_pkg` takes its values from one set of macro names (`FLOO_VERIF_FLIT_DATA_W`, `FLOO_VERIF_X_BITS`,
`FLOO_VERIF_Y_BITS`, `FLOO_VERIF_PORT_ID_BITS`, `FLOO_VERIF_NUM_PORTS`). Each bench's build sets them from its own config: the router bench
from `config/dut_config.svh` (2-bit coordinates), the mesh bench from `config/dut_config_mesh.svh` (coordinates
derived from MeshX/MeshY: 1 bit at 2x2, 3 bits at 5x5). The `FLOO_VERIF_MESH_*` names stay as the mesh's *inputs*
(they also size the mesh) and the mesh config header derives the common names from them. Note for SP2: the header
comment in `config/dut_config_mesh.svh` (lines 10-17) currently forbids defining the common names there; SP2 reverses
that rule and rewrites the comment.

The XY model: `exp_out_port(dst)` (router pkg, uses `RouterX/RouterY` constants) and `exp_out_port_at(cur_x, cur_y,
dst)` (mesh pkg) are the same logic today. They become one `xy_out_port(cur_x, cur_y, dst)` in the common package.

### Classes

```
floonoc_flit_item                 wire fields only: raw src_id/dst_id (xy_id_t), payload, in_port/out_port, accept_time,
 |                                obs_time, backpressured, is_output_obs; as_flit / from_flit; prepare() hook;
 |                                do_copy / do_compare (identity = same_flit(): src_id, dst_id, payload)
 +- floonoc_router_flit_item      router stimulus: rand src_port, per-direction legality table at (RouterX, RouterY)
 +- floonoc_mesh_flit_item        mesh stimulus: rand src_router / dst_router; base coords rand_mode(0);
                                  post_randomize fills coords; router indices are FUNCTIONS of coords on any item
floonoc_port_if                   one valid/ready flit port, no index (was floonoc_ep_if in the mesh plan)
floonoc_port_agent                monitor always; sequencer + driver + stim checker when UVM_ACTIVE
floonoc_port_driver / _monitor    one port; config_db "port_vif"; port id from config_db "port_idx"
floonoc_stim_checker              drv.sent_ap vs mon.in_ap, in order, both sides queued
```

### Benches

**Router bench** (`tb_top`): `floonoc_router_env` = 5 `floonoc_port_agent`s (all active) + router scoreboard +
coverage + virtual sequencer. Router position is the package constants `(RouterX, RouterY)` = (1,1) (SP1 dropped the
planned env-config `my_x`/`my_y`; see "SP1 deviations"). The scoreboard is fed from the 5 monitors' `in_ap`/`out_ap`
and keys on `item.in_port` / `item.out_port`.

**Mesh bench** (`tb_top_mesh`): mesh env = N `floonoc_port_agent`s on the Eject ports + end-to-end mesh scoreboard +
RM8 hop check (link monitor, calls `xy_out_port`) + hotspot monitor + virtual sequencer + `floonoc_mesh_env_cfg`
(per-port active/passive, `check_src_id`, `has_link_mon`, `has_vsqr`). This is the existing mesh endpoint-agent plan
implemented by `docs/superpowers/plans/2026-10-31-sp2-mesh-on-shared-agent.md`.

**Interface lookup**: every agent finds its port with config_db key `port_vif` set at `*.<agent path>.*`. Whoever
owns the pins sets it (`tb_top`, `tb_top_mesh`, or later a system top / bound tap). No component builds a path into
the DUT.

## 4. Sub-projects (each: own plan, own branch, green on Verilator before the next starts)

**SP1 — Foundation + router bench migrated.**
1. Common package, item family, `xy_out_port`; old router/mesh types packages become thin or go away.
2. `floonoc_port_agent` + stim checker in `floonoc_vip_pkg`.
3. Router env rebuilt on 5 port agents, **serial stimulus** (same sequence content as today). Gate: exact diff.
4. Router scoreboard fed from monitors; N4 now caught by the stim checker (prove: vacuous first, caught after).
5. Concurrent phase added to the router sequence (several ports in the same cycle, same and different outputs).
   Gate: semantic; record new baseline numbers.
6. Unit ladder + router ladder (Section 5).

**SP2 — Mesh on the shared agent.** Plan: `docs/superpowers/plans/2026-10-31-sp2-mesh-on-shared-agent.md` (implemented).
Content: the earlier mesh endpoint-agent plan, rebased: `floonoc_ep_if` →
`floonoc_port_if`, `floonoc_mesh_ep_agent` → `floonoc_port_agent`, mesh item becomes the subclass, RM8 calls
`xy_out_port`. Keeps: monitor-fed scoreboard, NM6, env cfg, passive smoke with the `+ep0_stub` injector. Mesh ladder.

**xezim policy (decided):** Verilator is the reference. SP1 and SP2 are developed and gated on Verilator only; their
plans contain no xezim steps. Once a ladder passes on Verilator, any xezim failure on it is a xezim bug and gets fixed
in xezim, never worked around in the bench. The xezim work is a **separate bug-hunt session** after the Verilator
work: run each ladder bottom-up on xezim, SP1 chunks first (unit ladder, then router ladder), then SP2. The first
failing rung names the shape; reduce it to a repro under `/Users/chenbh/verification/xezim/repros/` and fix it there.

## 5. Test ladders

Each rung is a small self-checking UVM test with its own PASS/FAIL banner and adds exactly one new shape over the
rung below it. A runner script runs a ladder in order and stops at the first failure. Each ladder has its own top, so
each is its own compile unit: a xezim parse/elab bug in one cannot fail another ladder's rungs.

**Unit ladder** (`tb_top_unit`, no DUT, seconds to build):
1. `floonoc_flit_item` `as_flit`/`from_flit` round trip. (The planned malformed-coordinate case was dropped with
   `hdr_malformed`; see "SP1 deviations".)
2. `clone()` + `compare()` of a fully populated base item; then of each subclass (catches a missing `super` call).
3. `floonoc_mesh_flit_item` randomize: `rand_mode(0)` on base coords, `post_randomize` fills them, constraints hold
   over N draws. (The mesh item's checks run as mesh ladder rung 1: the unit top is built with the router config. SP1's unit rung 3 tests the router item.)
4. `floonoc_stim_checker` fed hand-made writes: in-order match, mismatch reported, either side first, leftovers
   reported in `check_phase`.
5. `xy_out_port` against a table (all directions + Eject, corner and interior positions).
6. Per-port `port_vif` config_db lookup from a generate loop of interface instances (the time-0 initial idiom).

**Router ladder** (`tb_top`):
1. One flit, Eject → one neighbour direction.
2. One flit out of every output port.
3. One flit into every input port.
4. Two ports inject in the same cycle to different outputs.
5. Two ports inject in the same cycle to the same output (contention).
6. One port passive (driven by a small wire-level stub, like the mesh `+ep0_stub`).
7. Full smoke (serial + concurrent), then N1–N4.

**Mesh ladder** (`tb_top_mesh`): 1 flit one hop; 1 flit two hops; every link once (phase A); two routers injecting
in the same cycle; passive Eject port; full smoke; hotspot ring+fill; NM1–NM6.

## 6. Pitfalls and mitigations

| Pitfall | Mitigation |
|---|---|
| Monitors create the base item; mesh code needs router indices | Router indices are functions of the coordinates (`router_idx(dst_x, dst_y)`), not stored fields; no `$cast` needed on observed items. No factory overrides |
| Mesh constraints in router-index units vs base coords | Subclass randomizes `src_router/dst_router`, `rand_mode(0)` on base coords, `post_randomize` fills them; no `%`/`/` in the solver |
| Forgotten `super` in `do_copy`/`do_compare` (G1 history: clone copied nothing) | Each class handles only its own fields and calls `super` first; unit rung 2 |
| Sequence typed on the subclass, sequencer on the base | Sequences are typed on the base (`uvm_sequence #(floonoc_flit_item)`) and *create* subclass items |
| `compare()` across item classes always fails (UVM `check_type`, `uvm_comparer.svh` ~475): a router-subclass intent vs a base-class monitor item | Identity is `same_flit()`; the stimulus checker and scoreboard call it, `do_compare` delegates to it |
| Two notions of identity (router vs mesh) | Only the base defines `do_compare`; ports and router indices are not part of identity |
| Block-only concepts leak into the base | Base = wire fields only; router legality table lives in `floonoc_router_flit_item` |
| Hard-coded router position (`RouterX/RouterY` constants) | Planned: router env config `(my_x, my_y)`. SP1 kept the package constants (one router bench, one position); revisit when a bench needs a router at another position |
| A member named `router_idx` shadows the package function | Monitor/driver members use other names (`port_idx`, `ep_router`) |
| config_db glob `ep_1*` matches `ep_10..19` at 5x5 | Set paths end in `<name>.*`, never `<name>*` |
| config_db set from generate-block initials racing build_phase | Standard idiom (set at time 0, no delay); unit rung 6 proves it; a fatal "port_vif not found" is the symptom |
| Driver and monitor publish on the same edge; order between them not fixed | Stim checker queues both sides |
| N-test injection indices under concurrency depend on scheduling | Indices must land in the serial directed phase (rule already used by NM1/NM2) |
| Restructuring changes the random stream | Exact-diff gates only for behavior-neutral commits; semantic gates otherwise |
| Baseline logs lost with the scratchpad | Save baselines under `logs/baseline/` (gitignored, survives sessions) |
| New xezim shapes: interface arrays, per-port vifs, `rand_mode`, `post_randomize`, inherited `do_copy` | Unit ladder first on xezim; one shape per rung |

Known limits of monitor-fed scoreboards on passive ports (go into `docs/known_issues.md`): a shared decoder bug can
self-certify on a passive port; a real NI's encode bug passes the block scoreboard (system TB's end-to-end check owns
it); a handshake missed on both input and output is silent on a passive port. Active ports are covered by the stim
checker for all three.

## 7. PRELIMINARY — vertical reuse (router env inside the mesh). Needs its own brainstorm.

Designed and costed, deferred on value: it adds failure localisation ("corrupted inside router 7"), per-router
coverage, and one new check (order per (input, output) at a router across different flows, which only a FIFO
reordering bug would violate). It costs N router envs, a 5-port tap per router, present/absent port logic, and many
new xezim shapes.

Design so far:
- Mesh env = N `floonoc_router_env`s. In each, Eject agent active (it *is* the endpoint agent), N/E/S/W passive.
- `floonoc_router_env_cfg`: `port_present[NumPorts]`, `port_active[NumPorts]`, `has_scb` (only when all 5 present),
  `my_x`, `my_y`. With no tap, only Eject is present and the env is just the endpoint holder.
- Tap: **option C** — step 1 builds `port_if[r][p]` in `tb_top_mesh` from the wrapper's internal arrays (like today's
  link tap); step 2 (own branch) binds a tap module into every `floo_router` that registers its interfaces by `%m`
  and can report the router position from `xy_id_i` (read after reset; may be X at time 0).
- Router scoreboards would replace RM8; NM4 would move into a router scoreboard; RM8 kept until fully replaced.

Open questions if picked up: (b) RM8 retirement criteria; (c) per-router coverage merged vs dropped; (d) which
negative proves a reused router scoreboard catches a wrong turn inside the mesh; bind on xezim feasibility.

## 8. Open questions

- ~~(f) xezim pass policy~~ — decided, see Section 4: Verilator first; xezim-only failures are fixed in xezim in a
  separate bug-hunt session.
- ~~SP1 naming~~ — decided: keep the existing test names (`floonoc_smoke_test`, `floonoc_neg_*_test`, ...); scripts
  and docs reference them.

Spec approved 2026-10-31.

## 9. Future items (not in SP1/SP2)

- **NI/AXI-level bench (the vertical-reuse story).** FlooNoC with its NIs (chimneys) attached, stimulus through AXI
  VIPs at the NI side. The mesh env from SP2 is instantiated as a passive sub-env: Eject port agents passive on the
  NI↔router wires (`port_vif` set by the system top), `check_src_id` per the NI's id encoding, mesh scoreboard + RM8
  checking the network in isolation, plus an end-to-end AXI scoreboard owned by the system bench. Needs its own
  brainstorm (AXI VIP choice, chimney config, how flit-level and AXI-level checks relate).
- **Multi-flit packets and wormhole atomicity: DONE** on `feat/multi-flit-packets` (not merged). The wormhole lock
  (output held to one input until `last`, other inputs see `ready = 0`) is exercised by the unit, router and mesh
  ladders, with the checks and results in `docs/superpowers/specs/2026-11-15-multi-flit-packets-design.md`.
- Section 7 (vertical reuse), then its bind tap.
- The bench SVA (`floonoc_router_sva`, `floonoc_mesh_router_sva`) checks handshake protocol only, no routing, so it
  does not duplicate the XY model. Sharing one SVA module between the benches is a possible later step.

## SP1 deviations

SP1 (shared VIP + router bench migration) deviated from this design in places; the authoritative list is the
"Deviations from the spec" section of `docs/superpowers/plans/2026-10-31-sp1-shared-vip-router-bench.md`. In short:
raw `src_id`/`dst_id` on the base item, identity by `same_flit()`, data-driven monitor source check (`exp_src_id`,
`check_src_id`), no `hdr_malformed` in the base item, router position stays the package constants, and a
`ready_now()` driver hook for SP2. Beyond the plan: a `prepare()` hook on the base item (router item: `fill_wire`),
a monitor header check (`MON_HDR`: every observed flit equals what `as_flit()` drives), and unit rungs 7-8
(loopback). Known limits: `docs/known_issues.md` KI-9 to KI-11.

## SP2 deviations

SP2 (mesh on the shared VIP) deviated from this design in the places below. Authoritative list: the
"Deviations from the spec" section of `docs/superpowers/plans/2026-10-31-sp2-mesh-on-shared-agent.md`.

1. No `rand_mode(0)` on base coordinates: the mesh item randomizes `src_router`/`dst_router`, and `prepare()` derives the wire fields.
2. Port labels: the VIP monitor takes an optional `port_name` (default `dir_name(port_idx)`), so router-bench behavior is unchanged (`convert2string` now prints only the observed side, so message text differs).
3. `hdr_malformed` is not re-added to any item: the mesh scoreboard checks `id_in_mesh()` on both IDs before indexing.
4. Mesh item unit checks run as mesh ladder rung 1, not in the unit ladder (the unit top uses the router config).
5. Ready control by subclass: `floonoc_mesh_port_driver` overrides `ready_now()`, installed by an instance factory override at `ep_*.drv`.
6. Package names: `floo_tb_mesh_pkg` replaces `floo_tb_mesh_types_pkg`; `floonoc_mesh_tb_pkg` replaces `floonoc_mesh_uvm_pkg`; `floonoc_port_send_seq` replaces `floonoc_mesh_send_seq`.
7. Exact flit count in the mesh smoke test (`NumLinks + 7 + num_random`), which also sets `exp_matched`.
8. `run-neg-mesh` takes an optional second regex, so NM6 can assert that the scoreboard stayed blind.
9. Hotspot runs print stimulus-checker idle warnings for active routers that send nothing; acceptance counts UVM_ERROR/UVM_FATAL only.
