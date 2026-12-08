# Known Issues

## KI-1 — Verilator 5.050 fstcpp FST writer: intermittent crash at exit (upstream tool bug) — FIXED on 5.052

**Status on 5.052 (2026-12-08): fixed.** 40/40 raw FST-traced router smoke runs
(`run +trace`, seeds 1-40, no retry) exited clean with a non-empty FST and
TEST PASSED. With the 3/3 below that is 43/43; at the old ~23% rate
p(43 clean) ≈ 0.77^43 ≈ 1e-5. The `make waves` retry and `make waves-vcd` stay
as cheap insurance.

**Earlier status on 5.052 (2026-09-09):** did not reproduce in 3/3 `make waves`
attempts after the version bump from 5.050. Too small a sample to call it
fixed — the original measured rate was ~23% per attempt, so 3/3 clean is not
yet statistically distinguishing "fixed" from "still ~23% and we got
lucky" (p(3 clean | still broken) ≈ 0.77³ ≈ 46%). Treat as open until a
larger sample (10+ raw attempts, not `make waves`-retried) is run on 5.052;
the retry logic below stays in place either way since it's cheap insurance.

**Symptom:** with `+trace`, ~10–25% of runs die at exit with SIGTRAP
(exit 133, empty FST) or SIGABRT (exit 134, truncated FST,
`FST_CHECK failed: enc == EncodingType::BINARY`). The simulation itself
always completes correctly first (identical UVM output to passing runs).

**Root cause:** heap corruption in Verilator 5.050's new built-in fstcpp
FST writer; the encoding check that sometimes fires is an
admitted-incomplete path (`include/fstcpp/fstcpp_variable_info.h:559`,
`FST_CHECK(enc == EncodingType::BINARY);  // TODO`). An lldb backtrace of
the SIGTRAP variant shows libmalloc's integrity check trapping in an
unrelated UVM allocation, i.e. the heap was already corrupted.
Reproduces with a pure-RTL dump scope; `--x-initial 0 --x-assign 0`
reduces but does not eliminate it. Not caused by FlooNoC RTL, UVM, or
local scaffold code.

**Workaround (automated and measured):** `make waves` retries up to 5
times and validates the FST is non-empty; successful runs produce a
complete, byte-identical FST. Measured 2026-07-13: 10/10 `make waves`
invocations green; 3 of 13 underlying attempts crashed (~23% raw rate,
inside the 10–25% estimate), all absorbed by attempt ≤ 2. Residual
failure probability at 5 attempts is ~0.25⁵ ≈ 0.1%.
`--x-initial 0 --x-assign 0` kept in `config/verilator.f`.

**Stable fallback:** `make waves-vcd` produces `waves/tb_top.vcd` via a
separate VCD build (`build/obj_dir_vcd/`) with no retry needed — the
crash is specific to the fstcpp writer. CI that must be deterministic
should prefer the VCD path.

**Upstream report:** draft ready to file at
`docs/verilator_fst_issue.md`. Likely fixed by a later Verilator release
(tool bug, not architectural).

**Side note:** on macOS/Homebrew, `--trace-fst` also requires manual lz4
flags (`-CFLAGS -I$(brew --prefix lz4)/include`, `-LDFLAGS "-L... -llz4"`),
handled in `scripts/run_verilator.sh`.

## KI-2 — UVM HDL backdoor disabled (was: UVM_NO_DPI startup warnings) — RESOLVED 2026-10-27

The bench used to build UVM with `+define+UVM_NO_DPI`. UVM's pure-SV
fallback for `uvm_re_match` only does glob matching, so the component
name check (a POSIX regex) failed for every component: one
`UVM/COMP/NAMECHECK` info plus one `UVM/COMP/NAME` warning per component
(29 single-router, 103 mesh). The names were legal.

Now the kit's regex and command-line C helpers are compiled in
(`tb/dpi/uvm_dpi_nohdl.cc`, added by `scripts/run_verilator.sh`, with
`--vpi` for `vpi_get_vlog_info`), and the smoke, passive and trace runs end with 0 UVM warnings. The other runs print warnings, listed in KI-12.
Two deliberate gaps remain:

- **HDL backdoor off** (`+define+UVM_HDL_NO_DPI`): the kit's `uvm_hdl.c`
  has backends only for VCS, Questa and Xcelium and `#error`s otherwise.
  The bench does no backdoor access.
- **macOS shim:** the kit's `uvm_dpi.h` includes Linux's `<malloc.h>`;
  `tb/dpi/include/malloc.h` forwards it to `<stdlib.h>`. The kit's
  `sprintf` deprecation notices are silenced with
  `-Wno-deprecated-declarations` on that compile only.

## KI-3 — Verilator covergroup limitations (worked around)

- Coverpoints referencing enclosing **class members** are unsupported
  (`COVERIGN` warning, covergroup silently ignored). Workaround: pass
  sampled values as `with function sample(...)` arguments
  (`tb/coverage/floonoc_cov.sv`).
- Array bins (`bins b[] = {[0:4]}`) are recorded as one aggregated
  counter per coverpoint in `coverage.dat` rather than per-bin entries;
  explicit named bins (as used here) report correctly.
- A comment whose first word is `verilator` inside SV source is parsed
  as a metacomment and rejected (`BADVLTPRAGMA`) — avoid starting
  comments with the tool name.

## KI-4 — Simulator exit code does not reflect UVM errors

UVM ends via `$finish` (exit 0) regardless of `UVM_ERROR` count.
`scripts/run_verilator.sh run` therefore greps the log for
`UVM_ERROR :    0`, `UVM_FATAL :    0` and the `TEST PASSED` banner and
returns nonzero otherwise. Any CI integration must call the script (or
replicate the grep), not the raw binary.

## KI-5 — Stack-size warning at startup (cosmetic)

`%Warning: System has stack size 8176 kb which may be too small...` —
Verilator requests a larger stack for deep UVM call chains; macOS caps
`ulimit -s`. No observed failure at this design size. If deep recursion
ever crashes, re-launch via a thread with a larger stack or raise the
hard limit.

## KI-6 — The two benches must never share a Verilator invocation (by design)

**Status:** structural, permanent. Not a defect — a rule the build enforces.

Both benches compile the same `floo_tb_common_pkg`, `floonoc_port_if` and
`floonoc_vip_pkg`, each under its own config header: `config/dut_config.svh`
(single-router) or `config/dut_config_mesh.svh` (mesh, which maps its
`FLOO_VERIF_MESH_*` inputs onto the bench-neutral `FLOO_VERIF_*` names that
`floo_tb_common_pkg` reads). `floo_tb_mesh_pkg` holds only the mesh-only
constants and helpers (size, topology, path model, ID helpers). The two
headers give the same neutral names different values, so the two benches must
never share a Verilator invocation. If they did, the clash would show up at
compile time: a macro redefinition, or the common package compiled under two
configurations.

`scripts/run_verilator.sh` keeps them apart: `TB_SOURCES` and
`TB_MESH_SOURCES` are separate lists, with separate top modules (`tb_top` /
`tb_top_mesh`), object directories (`build/obj_dir` / `build/obj_dir_mesh`)
and coverage files (`logs/coverage.dat` / `logs/coverage_mesh.dat`).

## KI-7 — Verilator cannot track per-bit drivenness through the mesh's generate wiring

**Status:** upstream tool limitation, confirmed with four minimal repros.

`make lint-mesh` runs with `-Wwarn-UNDRIVEN` (the single-router `lint` does
not), which is a net positive but does **not** close the gap it was added
for. Verilator stops per-bit drivenness tracking once a multi-dimensional
packed array slice is read through a genvar-indexed submodule port connection
inside a generate loop — exactly the `.valid_i(dut_valid_in[r])` pattern in
`floonoc_mesh_dut.sv`'s `gen_routers`. A `split_var` `.vlt` directive had no
effect.

**Consequence — the boundary-tie-off blind spot.** A missing `gen_boundary`
tie-off in `floonoc_mesh_dut.sv` is undetectable on Verilator under this
build config: `UNDRIVEN` does not see it, and `config/verilator.f`'s
`--x-initial 0` makes the undriven bit read `0`, which is coincidentally the
correct tie-off value. It was proven by fault injection that deleting a
single `assign` passed both `make lint-mesh` and `make run-mesh`.

**Do not re-attempt an X-injection check for this.** A `check-mesh-x` target
was built and abandoned; the reasons are structural, not effort:

- `--x-initial unique` at compile time is a trap. It only makes Verilator
  *capable* of a non-zero reset; `VerilatedContext::randReset()` still
  defaults to `0` at runtime, so the compile flag alone silently reproduces
  the exact masking it appears to remove. A green run under that flag proves
  nothing while looking like it proves everything. Forcing the behavior needs
  the runtime plusarg `+verilator+rand+reset+1`.
- `+verilator+rand+reset+N` is global and cannot be scoped. It also forces
  the vendor DUT's legitimately-undriven internals (`past_handshakes_d`, the
  arbiter-tree padding in `rr_arb_tree.sv` / `lzc.sv`, the disabled
  collective path in `floo_output_arbiter.sv`), which perturbs the arbiter
  enough that *every* router spuriously asserts `valid_out` on correct,
  unmodified RTL. A gate that fails on correct input is worse than no gate.

**What does cover it:** the smoke sequence's directed phase drives every
physical link in both directions and both diagonals, so every *consequential*
omission (a dropped `gen_eject_map` or `gen_connected` assign) fails the run.
The residual exposure is confined to a future edit of `floonoc_mesh_dut.sv`.

**If you run this bench on xezim:** xezim does not mask X the way
`--x-initial 0` does, so a missing boundary tie-off would show up there as X
propagation and could easily be misattributed to the simulator. Check the
tie-offs in `floonoc_mesh_dut.sv` before filing a simulator bug.

## KI-8 — Mesh scoreboard iteration shapes to re-verify on xezim

**Status:** forward-looking note; nothing wrong on Verilator.

The mesh scoreboard's `expected [NumRouters][NumRouters][$]` is a class
property that is an **array of collections**, and `pending_count()` /
`dump_pending()` iterate it with `foreach (expected[i, o])`. That is exactly
the shape of two xezim bugs this workspace has already paid for (see
`CLAUDE.md` bugs 26 and 17): the element queues had no storage at all, and
the multi-index `foreach` both mis-iterated and made a scoreboard check
silently vacuous. Both are fixed upstream, and four sub-cases of bug 26 were
deliberately left open.

The mesh bench has **not** been run on xezim. When it first is, do not read
`pending=0` as evidence of "nothing in flight" until the iteration itself is
confirmed to work — the failure mode is a check that passes without checking.
The driver's `vif.data_in[r] <= item.as_flit()` is likewise bug 20's exact
shape (a packed-array-element NBA through a virtual interface).

## KI-9 — Passive ports: scoreboards trust the wire

**Status:** structural limit of a monitor-fed scoreboard; no defect. The
single-router env (`floonoc_router_env_cfg.port_active`) and the mesh env
(`floonoc_mesh_env_cfg.ep_active`) can run any port passive (no
sequencer, driver or stimulus checker; the monitor stays). On a passive port:

1. **A shared decoder bug self-certifies.** The monitor's `from_flit()` and the
   scoreboard's model share the flit layout, so a layout bug that corrupts the
   header the same way on both sides is not seen.
2. **A real NI's encode bug passes the block scoreboard.** The scoreboard
   learns the expectation from the wire, so a wrong header from the stand-in
   or NI decodes into the same wrong expectation and the DUT routes it
   "correctly" (N4's shape). The system testbench's end-to-end check owns it.
3. **A handshake missed on both input and output is silent.** Nothing holds an
   independent count of what was sent.

On an **active** port all three are caught by `floonoc_stim_checker` (driver
intent vs observed flit, in order). Unit rungs 7-8 and N4 prove that; ladder
rung 6 runs a passive Eject port with a wire-level stub in `tb_top`.
Mesh: NM6 proves the active case; `floonoc_mesh_passive_test` runs `ep_0`
passive with a wire-level stub.

On the mesh, every endpoint monitor, passive ones included, checks
`hdr.src_id == router_id(r)` on each input handshake, unless
`check_src_id[r]` is cleared. With the check off, nothing compares
`router_of(src_id)` with the port the flit entered on, and the scoreboard keys
on `router_of(src_id)`.

## KI-10 — The router item's intent->wire encode is not checked at run time

`floonoc_router_flit_item::fill_wire()` turns the stimulus fields (`src_port`,
`dst_x`, `dst_y`) into the wire fields. The driver calls `prepare()` (which
runs `fill_wire`) before publishing `sent_ap`, so the stimulus checker's
intent is taken **after** the encode: a wrong `fill_wire` is in both the
intent and the wire and is not reported. It is guarded only by unit rungs 2-3
(`prepare()` and `post_randomize` against hand-computed values) and by the
scoreboard's route check on the observed flits for routes the directed phase
covers. N4's `corrupt_encode_idx` injects the fault between intent and wire,
which is the part the run-time checker does cover.

## KI-11 — Verilator 5.052 `--timing`: two NBAs to one variable across a loop back-edge commit in source order

**Status:** tool bug, **not yet reported upstream** (minimal repros were made
but are not in the repo). In a **module-scope** process whose loop body
contains a timing control, two nonblocking assignments to the same variable
from different source sites, executed in one time step across the loop
back-edge, commit in source order rather than execution order. `valid <= 0;`
followed (after the back-edge) by `valid <= 1;` can therefore leave `valid`
low. Class and virtual-interface NBAs (the VIP driver) are unaffected.

Workaround in the bench: `tb_top`'s `+eject_stub` keeps `valid_in` high across
the two back-to-back flits and only changes the data, then drops it once after
the loop. Do not "simplify" that back to a per-flit deassert/reassert.

## KI-12: "compared nothing" UVM warnings in directed rungs and the hotspot (by design, pre-existing)

**Status:** expected output, not a checker failure. Since SP2 the stimulus checker
(`floonoc_stim_checker`) prints `compared nothing (no flit was driven on this port)`
as a UVM warning for every active port that drove no flit in the run. Directed
mesh rungs leave most routers idle, so they print it: 4 per 2x2 rung, 25 per 5x5
rung. The 5x5 hotspot prints 17. The same 17 appear at the SP2 head (`68540aa`).

Smoke, passive and trace runs print none. The statement "0 UVM warnings" in
passing runs is therefore true only for those runs. Any new bench step that
adds an idle active port adds this warning; it does not count as a failure.

## KI-13: Router assertion-cover headline is 3/4 in the default smoke (C_LOCK_STALL)

**Status:** by design. The single-router SVA cover `C_LOCK_STALL` (another input
requests an output while its owner is mid-packet) needs multi-flit contention.
Default smoke traffic is single-flit, so the cover is never hit and `make cov`
reads assertion coverage 3/4 (75%) in a default run.

The cover is checked, not passive: the named tests `floonoc_rung8_gap_lock_test`, `floonoc_rung9_contend_test` and `floonoc_rung11_backpressure_test` (ladder positions 9, 10 and 12, because the smoke test occupies position 7) fail if its hit counter is 0. Breaking the counter makes all three
fail. Under `+max_pkt_len=4 +pkt_gap_pct=20` (seed 1, with `+verilator+rand+reset+2`) it is hit 9 times, and the mixed run reads 4/4. The 3/4 headline is
therefore a property of the default run, not a hole to close by deleting the cover.

## KI-14: Mesh C_BLOCKED_BY_OPEN_PACKET is an input-FIFO-full proxy and depends on FIFO depth

**Status:** known limit of the cover, documented in `floonoc_mesh_router_sva.sv`.
The cover fires when an input is held (valid, not accepted) while another source
owns the output it requests. In practice that means its input FIFO is full. It is
therefore a witness for the lock, not a direct lock observation: with the default
input FIFO depth of 2 the requester fills within two cycles of the lock being held,
and a deeper FIFO can absorb the wait so the cover stays at 0 while the lock still
works.

Rung 11 (the contention rung) requires hits > 0 at depth 2. The mesh assertion headline is 3/5 in a default run (60%): the fifth cover, `C_BLOCKED_BY_OPEN_PACKET`, is 0 in single-flit traffic, and `C_IN_BACKPRESSURE` is 0 by design (see the mesh section of compatibility.md). `scripts/run_ladder.sh`
prints a skip line instead of stopping when `MESH_IN_FIFO_DEPTH` is set to any
other value. The per-hop path check and the Eject "unexpected flit" check do not
depend on depth.

## KI-15: cp_len five_up bin is unreachable at +max_pkt_len=4 (coverage ceiling)

**Status:** stimulus limit. The packet-length bin `five_up` ([5:$]) of `cp_len`
and the matching row of the crosses (`x_len_hops` in the mesh, `x_len_out` in the router) can only be hit with
`+max_pkt_len >= 5`. Under the documented `+max_pkt_len=4` the coverpoint tops out
at 3 of 4 bins (75%), and the cross at 3 of 4 rows. Read the mixed-traffic
percentages against that ceiling. The bin is kept on purpose: deleting it would
hide the fact that length 5 and up is never generated at that setting.
