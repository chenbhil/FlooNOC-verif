# Multi-flit packets: design

Date: 2026-11-15. Branch: `feat/multi-flit-packets` (off `main` = SP2 head `68540aa`).

Status: implemented on `feat/multi-flit-packets` (VIP, unit, router and mesh tracks, two review rounds, measured
on Verilator 5.052). Not merged to `main`, not pushed. Measured results: `docs/compatibility.md`, coverage and
test matrices: `docs/verification_plan.md`, open limits: `docs/known_issues.md` KI-12 to KI-15.

## 1. Goal

Every flit the benches send today is a one-flit packet (`hdr.last = 1`, assumption A2). The DUT's wormhole
machinery is therefore never held across a cycle:

- `floo_route_select` (`LockRouting`): latches the route chosen for a packet's first flit and reuses it until a
  flit with `hdr.last` is accepted. Body flits are routed by the lock, not by their own `hdr.dst_id`.
- `floo_wormhole_arbiter`: keeps an output on one input until that input's `last` flit is taken. Other inputs
  requesting the same output see `ready = 0` meanwhile.

This work adds multi-flit packets to the shared VIP, the unit ladder, the router bench and the mesh bench, in
that order, with checks that would fail if either mechanism were broken.

## 2. Decisions taken with the user

| # | Decision | Why |
|---|---|---|
| D1 | One spec covering VIP, router and mesh, built bottom-up. Each level is green before the next starts. | A failure is attributed to the newest layer. |
| D2 | Normal traffic repeats the head's `src_id`/`dst_id` on every body flit. One directed "lying body" test per level sends body flits whose `dst_id` differs from the head's. | Realistic by upstream convention; the lying body is the only stimulus that distinguishes "routed by the lock" from "re-routed per flit". |
| D3 | Opt-in. Packet length defaults to 1; with no plusargs every existing test, count and trace-gate baseline reproduces exactly. `+max_pkt_len=N` turns smoke and hotspot multi-flit. | The trace gate stays a regression proof for the refactor. |
| D4 | Approach A: the flit stays the driver's and monitor's unit. A packet is a sequence on the way in (`floonoc_packet_seq`) and an observer on the way out (`floonoc_packet_tracker`). | Smallest change to proven components; per-flit hooks (encode corruption, gaps) keep working. |

## 3. Wire-level rules (what "a packet" means on a port)

- A packet is a run of flits on one port ending with the first flit that has `hdr.last = 1`. The flit after a
  `last` flit (or the first flit after reset) is a **head**.
- Head/body/last is derived **from the wire only** (the previous flit's `last` on that port). The scoreboards are
  monitor-fed and must not depend on sequence-side bookkeeping.
- An input never interleaves two packets (enforced by the sequencer lock in `floonoc_packet_seq`).
- `valid` may drop between two flits of a packet (idle gap). The lock stays held across the gap.
- `src_id` is constant within a packet, also in the lying-body test (the monitor's `exp_src_id` check stays on).
- **Effective destination** of any flit = `dst_id` of its packet's head. All routing expectations use it.

## 4. Components

### 4.1 `floonoc_flit_item` (changed)

- `bit last = 1'b1;` is a wire field: `as_flit()` writes it, `from_flit()` reads it, `do_copy` copies it,
  `convert2string` prints ` [H]`/` [B]`/` [L]` markers only when the item is part of a multi-flit packet
  (so default-run logs and trace lines are unchanged).
- `same_flit()` also compares `last`.
- Sequence-side bookkeeping, never on the wire, not compared by `same_flit`: `int unsigned pkt_id`, `flit_idx`,
  `pkt_len` (defaults 0, 0, 1), and `int unsigned pre_gap` (idle cycles before this flit, default 0).

### 4.2 `floonoc_port_driver` (changed)

- Before asserting `valid` for an item with `pre_gap > 0`, wait that many clock edges with `valid` low.
  `pre_gap == 0` must take exactly the code path of today (no extra delta, no extra edge).
- New negative knob `drop_last_idx` (config_db int, default -1): the Nth driven flit goes out with `last = 0`.

### 4.3 `floonoc_port_monitor` (changed)

- No behaviour change beyond the item now carrying `last`; `MON_HDR` keeps comparing the wire against
  `item.as_flit()`, which now reproduces the observed `last`, so every other header bit is still required to be 0.

### 4.4 `floonoc_packet_seq` (new, VIP)

- `uvm_sequence #(floonoc_flit_item)`. Inputs: a prototype head item (already `prepare()`-able), `len`,
  `gap_pct` (per-flit probability of a 1..3 cycle `pre_gap` on non-head flits), optional per-flit `dst_id`
  overrides (the lying body), optional explicit payload list.
- Body: `lock(m_sequencer)`, send `len` clones of the prototype with `flit_idx`, `pkt_len`, `pkt_id`,
  `last = (i == len-1)`, random payload per flit unless given; `unlock`.
- `bit no_lock` (default 0) skips the lock; used only by the interleave negative.
- With `len == 1` it must produce the same item stream and the same random draws as today's direct
  `start_item/finish_item` of one item. If that cannot be guaranteed, callers bypass the packet sequence when
  `max_pkt_len == 1` (the implementer picks whichever keeps the trace gate identical, and records which).

### 4.5 `floonoc_packet_tracker` (new, VIP)

- `uvm_subscriber #(floonoc_flit_item)`, one per observed stream (a port's input side, a port's output side, or
  a mesh link).
- Groups flits into packets by `last`. Checks, each an `uvm_error("PKT", ...)`:
  - **contiguity**: within a packet `src_id` does not change;
  - **closure**: at `check_phase` no packet is open (a head was seen without its `last`).
- Publishes `floonoc_packet_obs` (new small `uvm_object`: head item, `len`, `t_head`, `t_last`, `gapped`,
  `stretched`) on
  `pkt_ap` when a packet closes. Counters `n_packets`, `n_multi`, `max_len` for reports and rung asserts.

### 4.6 `floonoc_stim_checker` (unchanged code)

It calls `same_flit`, which now includes `last`, so a dropped `last` is a `stimulus mismatch`.

### 4.7 Router scoreboard (changed)

- Per input port: `open_valid`, `open_eo` (the open packet's expected output). In `write_in`: if no packet is
  open, the flit is a head and `eo = exp_out_port(dst_id)`; else `eo = open_eo`. Close on `last`.
- `write_out`: the routing check compares against the expectation stored with the queued item (its packet's
  `eo`), not `exp_out_port` of the observed flit's own `dst_id`.
- Per-(input, output) FIFO order check is unchanged and is what proves in-packet order and no loss.
- New negative knob `ignore_lock_idx`: for the Nth accepted *body* flit the model uses the flit's own `dst_id`.
- Report line gains `packets=<n> multi=<n>` only when `multi > 0` (default output unchanged).

### 4.8 Mesh scoreboard, link monitor (changed)

- Same open-packet state per source router at injection; the expected destination router and expected XY path
  of every flit come from the head.
- Eject match and the per-hop path check (RM8) use the effective destination.
- A packet tracker per directed link (fed from the link monitor) and per Eject output gives per-hop contiguity.
- Ordering: same-(source, destination) packets are delivered in acceptance order and never interleaved (A4-M
  restated per packet).
- Hotspot latency: `[LAT]` is head-accept to last-deliver per packet. With length 1 this is today's number.

### 4.9 Sequences and plusargs

- `+max_pkt_len=N` (default 1): smoke and hotspot draw each packet's length uniformly from 1..N.
- `+pkt_gap_pct=P` (default 0): per-flit gap probability inside a packet.
- Both are read once in the test and passed down through the env cfg objects, not read inside the VIP.

### 4.10 SVA and coverage

- One new `cover` per bench: an input is `valid && !ready` while its requested output is mid-packet for another
  input. Implemented on signals the bench already has access to; no vendor RTL edits.
- Coverage (packet-level, fed from output-side trackers): length bins `1`, `2`, `[3:4]`, `[5:$]`; length x
  output port (router) / length x hop count (mesh); `gapped` yes/no and `stretched` yes/no. New covergroups only, so existing
  percentages do not move in default runs. Verilator constraint: no coverpoint may reference an enclosing class
  member (see the header of `tb/coverage/floonoc_cov.sv`).

## 5. Tests

| Level | Rung / test | Proves |
|---|---|---|
| unit | item `last` round trip; clone copies new fields | encode/decode |
| unit | loopback 3-flit packet, tracker counts 1 packet len 3 | sequence + tracker |
| unit | loopback with gaps: `valid` low mid-packet, tracker `gapped` (wire-measured) | driver gap |
| unit | negative: `drop_last_idx` -> `stimulus mismatch` and `PKT` closure error (caught, counted) | checkers live |
| unit | negative: two `no_lock` packets on one sequencer interleave -> tracker sees wrong lengths | lock matters |
| router | 2-flit packet, one input | lock opens/closes |
| router | 6-flit packet with gaps, longer than both FIFOs | lock across idle and backpressure |
| router | two inputs, same output, 4-flit packets: output shows no interleave; the SVA cover fires | arbiter lock |
| router | lying body: body `dst_id` points at a different output, all flits leave at the head's output | route lock |
| router | mixed smoke `+max_pkt_len=4 +pkt_gap_pct=20`, seeds 1..3 | random traffic |
| router | negatives: `floonoc_neg_droplast_test`, `floonoc_neg_locklie_test` (`ignore_lock_idx`) | checkers live |
| mesh | 2-flit packet one hop; 4-flit packet two hops; contention at a shared link; lying body two hops | same, per hop |
| mesh | mixed smoke and hotspot ring+fill with `+max_pkt_len=4`, at 2x2 and 5x5 | scale |
| mesh | negatives: `floonoc_mesh_neg_droplast_test`, `floonoc_mesh_neg_locklie_test` | checkers live |

Ladder rungs are appended to the existing ladders (`scripts/run_ladder.sh`); negatives are appended to
`make run-negative` / `run-negative-mesh` with the diagnostic each must print.

## 6. Regression proof (acceptance for every task)

With no new plusargs:

- `scripts/trace_gate.sh check` is IDENTICAL for router and mesh. `trace_gate.sh record` is never run.
- Router smoke 52/52; unit ladder and router ladder pass with their existing rungs; N1-N4 caught.
- Mesh 2x2 smoke 30/30/30 hops 40; 5x5 102/102/102 hops 188; passive 6/6 and 48/48; `ladder-mesh` existing rungs;
  NM1-NM6 caught; 5x5 hotspot ring+fill `[LAT]` identical to `logs/baseline/mesh5_hotspot_ring_fill_sp2.log`.
- 0 UVM errors and fatals in passing runs; lint clean for all tops. UVM warnings: the smoke, passive and trace
  runs print none; the directed rungs and the hotspot print the stimulus checker's "compared nothing" warning for
  each active port that drove no flit (known_issues KI-12).

## 7. Documentation

- `docs/assumptions.md`: A2 becomes "every packet ends with `last`; body flits repeat the head's header in normal
  traffic"; A4 and A4-M restated per packet.
- `docs/verification_plan.md`: new requirement rows (lock routing, output atomicity, packet integrity), test and
  negative matrices, future-work item removed.
- `docs/compatibility.md`: measured multi-flit results on Verilator 5.052.
- `docs/superpowers/specs/2026-10-31-shared-vip-design.md` Section 9: multi-flit item marked done, pointing here.

## 8. Out of scope

xezim runs (follow once Verilator is green), virtual channels, collective operations, a packet-level driver API.

## 9. Deviations accepted during the build

- **Router plusargs are read in the test.** `floonoc_smoke_test` reads `+max_pkt_len` and `+pkt_gap_pct` in its
  `build_phase`, range-checks them as the mesh test does (1..64 and 0..100, fatal outside), and hands them to
  `floonoc_smoke_seq`. The router env has no packet config object, and no VIP component reads the knobs, so the
  spec's "through the env cfg" is kept only for the mesh.
- **`gapped` and `stretched` are two measures, not one.** `gapped` is wire-measured (the monitor counts clocks with
  valid low, stamped as `idle_before`), so backpressure does not count. `stretched` is handshake spacing above 1.5
  clocks, idle or backpressure. Sections 4.5, 4.10 and 5 were written before this split; the split came from the
  VIP review. `gapped` implies `stretched` only when `clk_period` is set.
- **Hotspot packet lengths are truncated at the end of a source's budget.** Each source still sends K flits (the
  `+hs_fill` arithmetic depends on K), so its last packet can be shorter than the length drawn for it.
- **Hotspot `[LAT]` is per packet.** It is head accept to last-flit delivery, not per flit. With single-flit traffic
  the value is the old per-flit number, and the 5x5 ring + fill baseline is unchanged line for line.
- **Rung 11 starts B after A's flit 1, not after A's head.** Starting after the head put B's head at the same edge
  as A's flit 1, so the gap window could not be checked. The gap before A's flit 2 is 8 cycles.
