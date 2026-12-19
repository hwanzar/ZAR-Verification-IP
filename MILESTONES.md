# AXI VIP Milestones

## Quality Goals

The first supported and continuously verifiable toolchain is the one already available in this environment: Verilator 5.054 with Accellera UVM 1800.2-2020.3.1. VCS and Questa are portability targets. Their compatibility must be confirmed by running the same smoke and regression suites when those simulators are available; it is not claimed based on source inspection alone.

"100% quality" is not a measurable acceptance criterion. Each milestone below has explicit checks. Passing them establishes the listed scope only; it does not prove the absence of all defects.

## Working Rules

- Implement only protocol behavior defined by the public AMBA specification and this project's reviewed requirements. Define an independent API; do not use another vendor VIP's internal implementation or proprietary materials as a specification.
- Keep changes small enough to compile at each milestone.
- Every compatibility workaround must cite the affected tool/version and have a test or compile check.
- Do not mark a milestone complete without captured evidence.
- Feature-level scope, acceptance mapping, and the milestone adaptation protocol are maintained in `docs/FEATURE_SPECS.md`. Update it at each milestone exit before starting the next milestone.

---

## M0 — Reproducible Project Setup

**Status:** complete

- `./setup.sh` finds Verilator and validates `UVM_HOME`.
- Build outputs are isolated under `build/` and ignored by git.
- Build/run entry points and setup notes exist.
- The default ordered source list includes the protocol interface, common and AXI packages, baseline smoke test, and unit test package.

**Exit evidence:** Setup check succeeds; missing sources fail with a clear message (verified before the smoke baseline was added). A clean build and run are also covered by M1.

---

## M1 — Minimal UVM Compile and Run Baseline

**Status:** complete for the minimal UVM baseline

- Add a tiny top, test, and package using only supported constructs.
- Compile with the pinned local Verilator/UVM pair and run one named test.
- Record tool versions, exact command, exit status, and expected UVM report.
- Keep UVM DPI disabled only where the selected flow supports that mode; document any feature limitations found.

**Exit criteria:** Clean build and deterministic passing run from a clean checkout using documented commands.

**Evidence (2026-11-08):** `make clean && make run` completed with Verilator 5.054 and Accellera UVM 1800.2-2020.3.1, using `UVM_NO_DPI`. The report named `axivip_uvm_smoke_test`, printed `AXIVIP_UVM_SMOKE_PASS`, and reported 0 UVM errors and 0 UVM fatals. The UVM library emitted two expected warnings related to disabled DPI (`NO_DPI_USED`, `NO_VISIT_CHECK`); they remain visible in the log. No Verilator warnings were observed. The captured local run log is `build/run.log` (ignored build artifact).

---

## M2 — Common Infrastructure

**Status:** complete for the common components used by this AXI foundation

- Implement common utilities, macros, and minimal base classes actually needed by the AXI VIP; avoid speculative framework layers.
- Compile package and run focused tests for utility behavior and UVM factory, configuration, analysis connectivity, and sequencer creation used by the implementation.
- Keep code standard SystemVerilog/UVM; isolate simulator-specific workarounds behind small documented compatibility sections.

**Exit criteria:** All focused tests pass on the open-source baseline; no warnings are suppressed without a named rationale; package dependencies and include order are documented.

**Evidence (2026-11-08):** Clean Verilator lint and build pass. The UVM test checks common helper boundaries, base transaction copy/compare, factory-created configuration and master/slave sequencers, and a base monitor analysis port connected to a TLM FIFO. No compile warnings are suppressed. UVM's two `UVM_NO_DPI` warnings remain visible.

---

## M3 — AXI Protocol Model and Transactions (Expanded)

**Status:** complete for the profile documented in `docs/AXI4_PROFILE.md`

- Define supported AXI profile: Explicitly declare AXI4 (or AXI5 subset). Define signal widths (Address, Data, ID, User). Crucial addition: Define Maximum Outstanding Depth (e.g., up to 16 or 256) and ID width.
- Define transaction fields, burst/address rules, ordering assumptions, and unsupported features (e.g., Credited Transport, CMO, Atomic).
- Implement configuration and transaction constraints incrementally (including `AxID`, `AxLEN`, `AxSIZE`, `AxBURST`, `AxCACHE`, `AxPROT`).
- Add the typed virtual-interface handle and master/slave sequencers.
- Add directed checks for legal/illegal burst length, alignment, 4 KiB boundary, WRAP rules, and exclusive access only if exclusive access is in scope.

**Exit criteria:** Deterministic directed tests pass; randomization is repeatable by seed on Verilator; boundary cases have explicit expected results.

---

## M4 — Interface, Driver, Monitor, and Protocol Checks (Expanded)

**Status:** complete for the single-outstanding FIXED/INCR/WRAP loopback profile. The multiple-outstanding extension was done in Pre-M6 (below); the depth-1 engines and this milestone's evidence are unchanged.

- Implement one minimal master/slave path with reset, handshake, backpressure, and response behavior.
- Add Multiple Outstanding & ID Support: Modify driver/monitor to handle multiple concurrent read/write requests distinguished by `AxID`. Implement read data interleaving and write data interleaving logic.
- Add monitor reconstruction checks against driven transactions.
- Implement an Independent Protocol Checker (UVM Class/SVA): Separate checker logic from the driver/monitor. The checker must validate handshake dependencies (VALID must not wait for READY), payload stability (payload cannot change while VALID is high and READY is low), and reset behavior.
- Keep master requests and responses separate: the driver returns a copied response item with `aborted=1` when reset interrupts an active request.
- Use slave sequence items as response plans. Add analysis ports for completed master and slave transaction views.

**Exit criteria:** Directed read/write tests pass under normal and delayed READY; injected violations are detected by named protocol checks; no deadlock in bounded tests.

---

## M5 — UVM Agents, Environment, Callback and Analysis Integration

- Build active/passive agent configurations and environment from the tested driver/monitor components.
- Ensure the Config object supports dynamic reconfiguration (e.g., changing outstanding depth limits, introducing artificial delays).
- Verify factory creation, config propagation, callback invocation (e.g., pre/post-drive hooks), and analysis connections with focused tests.

**Exit criteria:** Active and passive smoke cases pass; all expected components are created exactly once; no unresolved UVM connection warnings.

**Status:** complete for the single-outstanding profile (depth=1); the pipelined engines are verified in Pre-M6. The sequencers and protocol checker take no cfg object by design. The slave driver receives the port cfg (`extra_slave_ready_delay`, reconfigurable via `reconfigure()`) and has `pre_drive`/`post_drive` callbacks (`amba_axi_slave_driver_callback`); `[M5_SLVCFG]` shows +3 cycles on a write from cfg extra=2, and an identical +3 from a `pre_drive` callback adding 2 (evidence: `/tmp/opencode/axivip-logs/m5b/`).

**Evidence (2026-11-16, Verilator 5.054, UVM 1800.2-2020.3.1, `UVM_NO_DPI`), logs under `/tmp/opencode/axivip-logs/m5/`:**
- `make build VERILATOR_FLAGS=--lint-only BUILD_DIR=$PWD/build/obj_lint` exit 0 (`lint.log`).
- `make clean && make run` exit 0; 0 UVM errors/fatals; exactly 12 `%Warning-UNSATCONSTR` at the documented lines (`run.log`).
- `make run TEST=axivip_uvm_smoke_test` exit 0; `AXIVIP_UVM_SMOKE_PASS` (`smoke.log`).
- `make run-m4` exit 0; `[M4_LOOPBACK]`, `[M4_INJECT]`, 0 errors (`m4.log`).
- `make run-m5` exit 0 (`m5.log`): `[M5_ACTIVE]`, `[M5_CB]` (pre=15 post=2), `[M5_PASSIVE]`, `[M5_RECONFIG]`, `[M5_DRVCB]` (pre=4 post=4, order_violations=0), `[M5_LIMITS]`; 0 UVM errors/fatals, 0 UNSATCONSTR, no BDCLD/BDCHLD/Connection Error. `amba_axi_m5_reconfig_test` alone: `reconfig.log`.
- Reconfiguration: `reconfigure(3)` lengthened the next write by 2 cycles (the first added cycle overlaps the slave's B latency); `reconfigure(7, 2, 1)` returned 0 and left values and timing unchanged. A `pre_drive` callback adding 2 cycles lengthened a write by 1 cycle, less than the extra=3 case.
- Carry-forward limits (`[M5_LIMITS]`): depth=1; no read-data interleaving, exclusive, USER; D-05 checker gap.

---

## Pre-M6 — Hardening before the scoreboard

**Status:** complete

Closes the limitations that would make the M6 scoreboard and coverage unreliable (D-01, D-03, most of D-05; see `docs/FEATURE_SPECS.md` Section 6.6a).

- Multiple outstanding reads/writes (depth 1..16), same-ID ordering, cross-ID reordering, read-data interleaving, concurrent read and write. Pipelined master engine and reactive slave engine; the depth-1 engines of M4/M5 are kept so their timing evidence stays valid.
- Monitor and checker rewritten around per-request tracking: W before AW, B/R matched by ID, outstanding limits from the configuration, `AXI_CHK_MIXED_OUTSTANDING` removed.
- Byte lanes: one lane function used by stimulus, transaction validity and checker; `AXI_CHK_WSTRB_LANE`.
- USER on all five channels with per-channel widths, in both driver engines.
- Stall detection `AXI_CHK_HS_STALL`; `AXI_CHK_RESET` limited to VALID outputs (A3.1.2).
- Exclusive-access address alignment per A7.2.4.
- Test hygiene: unconsumed monitor items fail the test, marker gate hardened, UNSATCONSTR gate matches constraint text, `make regress`.

**Exit criteria:** `make clean && make regress` passes; every new check has a negative test; the new tests fail when the code they cover is broken.

**Evidence (2026-11-17, Verilator 5.054, UVM 1800.2-2020.3.1, `UVM_NO_DPI`), logs under `/tmp/opencode/axivip-logs/pre6/`:**
- `make regress WAVE=off` in a clean `git worktree` of the committed tree: exit 0, 13 of 13 tests pass (`regress.log`), including the 12 deliberate `UNSATCONSTR` of `amba_axi_m2_m3_test`. This also shows a clean checkout builds. Two regressions in one working tree share `build/` and corrupt each other; run them one at a time.
- Markers: `[PRE6_OUTSTANDING]`, `[PRE6_ORDER]`, `[PRE6_REORDER]`, `[PRE6_INTERLEAVE]`, `[PRE6_LIMIT]`, `[PRE6_RESET]`, `[PRE6_WFIRST]`, `[PRE6_RW_OVERLAP]`, `[PRE6_RV]`, `[PRE6_USER]` (both engines), `[PRE6_LANES]`, `[PRE6_EXCL]`, `[PRE6_WSTRB]`, `[PRE6_HS_STALL]`, `[PRE6_OUTLIM]`, `[PRE6_RESETRULE]`, `[PRE6_FIFO]`, `[PRE6_ENV]`.
- Four deliberate breaks (monitor ignoring W before AW, checker without the lane check, slave ignoring the reorder policy, monitor matching B by age instead of ID) each made the covering test fail.
- Defects found and fixed: all-lane strobes in the M4/M5 stimulus (A3.4.4), `AXI_CHK_RESET` constraining READY, a read-watchdog race in the pipelined master, per-beat instead of per-transaction exclusive alignment.
- Rules checked against the text of ARM IHI 0022H: reset (A3.1.2) and exclusive restrictions (A7.2.4).

**Carry-forward limits:** exclusive transport (D-02); the passive part of D-05 (a transmitter that never raises VALID is not observable from the bus); no memory-backed slave responder yet (M6); the default slave response is a generated pattern, not memory data.

---

## M6 — Scoreboard, Functional Coverage, and Error Handling

**Status:** complete (`PASS WITH DEVIATIONS`: `EXOKAY` response bins remain unreachable while `D-02` exclusive transport is deferred; `FS-M6-01`..`FS-M6-12` verified)

- **Scoreboard with Memory Reference Model:** Define reference model assumptions. Implement an associative array (`mem[addr] = data`) to emulate AXI memory. Compare data, IDs, and ordering against this reference model, not just a TLM FIFO. Handle read/write collisions and ordering rules based on IDs.
- **Detailed Functional Coverage Matrix:**
  - **Transaction Coverage:** Cross coverage of Burst_Type x Burst_Size x Alignment.
  - **Backpressure Coverage:** READY delay cycles (0, 1, 2, >2).
  - **ID/Ordering Coverage:** Transactions with same ID vs. different IDs; outstanding transactions.
  - **Response Coverage:** OKAY, EXOKAY, SLVERR, DECERR.
- Add error injection sequences (e.g., 4KB crossing, invalid WRAP length) and ensure expected failures are distinguished from unexpected simulator exits.

**Exit criteria:** Scoreboard catches seeded data/response/order mismatches; coverage report lists required bins and measured results; no numerical closure claim until the required-bin set is reviewed and fixed.

**Evidence (2026-11-30, Verilator 5.054, UVM 1800.2-2020.3.1, `UVM_NO_DPI`), logs under `/tmp/opencode/axivip-logs/m6/`:**
- `axbuild make build VERILATOR_FLAGS=--lint-only BUILD_DIR="$PWD/build/obj_lint"` (`lint.log`): exit 0, 0 warnings across 448 modules.
- `axbuild make clean && axbuild make regress WAVE=off` (`regress.log`): exit 0, 19 of 19 tests pass (`REGRESSION: PASS`), 0 unexpected `UVM_ERROR`/`UVM_FATAL`.
- `axbuild make run TEST=amba_axi_m2_m3_test WAVE=off` (`m2_m3.log`): exit 0, `[M2_M3]`, exactly 12 expected `%Warning-UNSATCONSTR`.
- Scoreboard & memory responder (`docs/M6_SCOREBOARD.md`): `[M6_SB_MEM]` (`checked_reads=28 checked_writes=22 bytes_compared=622 in_order=45 ooo=6 unordered=0 violations=0 errors=0`), `[M6_SB_COLLISION]` (`checked_reads=4 unordered_collisions=2 write_overlap_events=0 errors=0`), `[M6_SB_MISMATCH]` (`caught data=1 resp=1 order=1 id=2 len=2 total=7`).
- Functional coverage & error injection (`docs/M6_COVERAGE_REPORT.md`): `[M6_COV_MATRIX]` (`reachable=52/52 sv_txn=93.75 sv_bp=100.00 sv_id=100.00 sv_resp=83.33`; 8 declared unreachable bins: 6 alignment constraints + 2 `EXOKAY` under `D-02`), `[M6_ERR_RESP]` (`bresp(okay=1 slverr=1 decerr=1) rresp(okay=5 slverr=5 decerr=5)`), `[M6_ERR_INJECT]` (`drv_reject=4 chk_delta=8 aw4kb=1 ar4kb=1 awlen=2 arlen=2 awburst=1 arburst=1`).
- Mutation evidence in worker branches (`m6-claude`, `m6-opencode`): 5 deliberate breaks (comparing collided reads, ignoring WSTRB in memory, suppressing `AXI_SB_DATA`, bypassing `enable_coverage`, bypassing 4 KiB checker) each failed the covering test and were reverted before merge.

**Carry-forward limits:** exclusive transport (`D-02`, leaving `EXOKAY` bins unreachable); passive `D-05` residual; `Burst_Size` 16B..128B not exercised on the 64-bit testbench; memory-backed slave responder operates in pipelined mode only; VCS and Questa remain unqualified (`M8`).

---

## M7 — Directed Suite, Sequence Library, and Seeded Regression

- Develop a Reusable VIP Sequence Library: Provide out-of-the-box sequences for users: `axi_basic_write_seq`, `axi_basic_read_seq`, `axi_burst_write_seq`, `axi_outstanding_seq`, and `axi_error_inject_seq`.
- Add smoke, single/multi-beat burst, backpressure, ordering, and error tests for the implemented feature set.
- Provide reproducible seed selection, timeout, log, and summary behavior.
- Run an initial seed set, then expand based on observed bugs and coverage holes.

**Exit criteria:** All directed tests pass; agreed regression seed list passes with zero unexpected errors; failures reproduce from the logged seed.

---

## M8 — VCS/Questa Portability Qualification

- Run the same minimal baseline and supported directed suite on each available commercial simulator with a supported UVM release.
- Resolve portability issues in shared source or in thin simulator-specific build options; do not fork protocol behavior by simulator.
- Keep a compatibility matrix with simulator version, UVM version, command, pass/fail status, and known limitations.

**Exit criteria:** Recorded passing runs on each simulator claimed as supported. Until a simulator is available and exercised, its status remains "unqualified".

---

## M9 — Release Readiness & Documentation

- **Comprehensive Documentation:** Create a `README.md`, `User_Guide.md` (how to instantiate, configure, and connect the VIP), and `API_Reference.md` (detailed class/sequence documentation).
- **Example Environment:** Provide a complete UVM example environment (e.g., a loopback testbench or a mock DUT) that users can copy-paste to start integrating the VIP.
- Review public API, supported-feature matrix, source/license provenance, integration steps, and known limitations.
- Re-run clean builds and the agreed regression on each qualified toolchain.
- Archive versioned logs and coverage summaries.

**Exit criteria:** All prior exits pass; release notes describe exact validated scope. No blanket "100% quality" claim is made.
