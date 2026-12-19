# AXI VIP Feature Specifications

| Field | Value |
| --- | --- |
| Document | `docs/FEATURE_SPECS.md` |
| Revision | 1.2 |
| Date | 2026-11-30 |
| Baseline | M0–M5, Pre-M6 hardening, and M6 complete as recorded in `MILESTONES.md`; M7–M9 specified for implementation |
| Protocol source | ARM IHI 0022H (ID040120), *AMBA AXI and ACE Protocol Specification*, Issue H, 2020 |
| Implemented profile | AXI4, as declared in `docs/AXI4_PROFILE.md` |
| Companion documents | `MILESTONES.md`, `docs/AXI4_PROFILE.md`, `AGENTS.md`, `RUN_GUIDE.md` |

> This is the feature-level contract for the AXI VIP. It does not replace
> `MILESTONES.md`; it makes each milestone actionable and testable. A milestone
> is not allowed to advance until its gate in this document is signed off and
> the next milestone's entry decisions have been recorded.

## 1. Purpose and authority

`MILESTONES.md` defines the project milestones and their status. This document
turns each milestone into a set of identifiable features, protocol references,
acceptance checks, and exit gates. It is intentionally a single evolving file:
every milestone revision updates this file before the next milestone starts.

Authority order when documents disagree:

1. `MILESTONES.md` is authoritative for milestone status and high-level scope.
2. `docs/AXI4_PROFILE.md` is authoritative for the AXI4 subset actually
   implemented through M4.
3. The Issue H specification is authoritative for protocol requirements, subject
   to the AXI4 applicability rules in Section 2.
4. This document is authoritative for feature identifiers, acceptance mapping,
   deviations, and the adaptation protocol.
5. `AGENTS.md` is authoritative for repository commands, safety rules, and
   evidence discipline.

If two protocol requirements appear to conflict, do not guess and do not
silently select one. Record the item as `needs-review` with the exact clause and
page, then resolve it before marking the related feature `verified`.

## 2. Source baseline and AXI4 applicability

### 2.1 Specification edition and AXI4 applicability

The protocol source is **ARM IHI 0022H (ID040120), Issue H, 2020**. Unlike the
later Issue J/K/L editions (which removed AXI3/AXI4/AXI4-Lite/ACE and are AXI5/
ACE5 documents), **Issue H directly contains AXI4**. Its structure is:

- **Part A — AMBA AXI Protocol Specification** (chapters A1–A9): the AXI3/AXI4
  interface, signals, single-interface requirements, transaction structure,
  attributes, identifiers, ordering model, atomic/exclusive/locked accesses,
  AMBA 4 additional signaling (QoS, Region, USER), and interoperability. This is
  the authoritative source for the declared AXI4 profile and is cited directly.
- **Part B — AMBA AXI4-Lite** (B1): excluded by this project (`axi4_lite_mode`
  is rejected).
- **Part C — AMBA AXI5 and AXI5-Lite** (C1, C2): out of scope.
- **Part D — AMBA ACE and ACE-Lite** (D1–D14): out of scope.
- **Part E — AMBA 5 Protocol Features** (E1–E2): atomics, cache stashing,
  poison/parity, and other AMBA 5 additions; out of scope.
- **Part F — ACE5/ACE5-Lite variants**: out of scope.
- **Part G — Appendices**: signal lists (G2), interface property summary (G3),
  ID-constraint summary (G5), response-code summary (G6); used as navigation and
  cross-check references.

This project declares an **AXI4** profile. The following rules keep the project
from claiming AXI5/ACE or AMBA 5 behavior as AXI4 behavior:

- **AXI4 clauses in Part A are cited directly.** Transport, handshake, burst,
  address, response, ID-ordering, and exclusive-access rules come from Part A
  and apply to the AXI4 profile without reinterpretation.
- **AXI4/AXI3 differences are respected.** Where a Part A clause distinguishes
  AXI3 from AXI4 (for example, INCR burst length extended to 1–256 in AXI4, or
  the AXI4 `AxLOCK`/memory-attribute changes), the AXI4 wording is used.
- **Parts B–F are excluded.** AXI4-Lite, AXI5, AXI5-Lite, ACE/ACE-Lite, ACE5
  variants, and AMBA 5 features (atomics, CMOs, cache stash, poison/parity,
  DVM, barriers, credited transport) are not AXI4 requirements for this project.
- **Project narrowing is marked `Adapted`.** When this project implements only a
  subset of an AXI4 clause (for example single-outstanding transport, or
  exclusive constraints without full transport), the feature row is marked
  `Adapted` and the narrowing is stated in the row or `docs/AXI4_PROFILE.md`.
- **No retroactive AXI5/ACE claims.** A feature may only be marked AXI5- or
  ACE-capable if a milestone explicitly adopts it and `docs/AXI4_PROFILE.md` is
  revised.

### 2.2 Applicability codes used in this document

| Code | Meaning |
| --- | --- |
| `Direct` | Part A (AXI4) Issue H clause that applies to the AXI4 profile without changing protocol meaning. |
| `Adapted` | Part A (AXI4) Issue H clause that this project implements as a declared subset (for example single-outstanding, or exclusive constraints without full transport). The narrowing must be stated in the feature row or `docs/AXI4_PROFILE.md`. |
| `AXI5/ACE-only` | Defined only in Parts B–F. Not part of the AXI4 profile. Must not be claimed, tested as supported, or used to justify implementation. |
| `Project` | Repository, tooling, documentation, or verification requirement with no protocol clause. |

### 2.3 AXI4 profile facts that constrain every milestone

These are the currently declared limits from `docs/AXI4_PROFILE.md`. They are
inputs to M3–M4 and must be revisited at every milestone exit.

- Default port configuration: 32-bit address, 64-bit data, 4-bit ID.
- Address width: 1–64 bits.
- Data width: 8–1024 bits, a multiple of 8, with a power-of-two byte count.
- ID width: 0–32 bits; `ID_WIDTH=0` is normalized to one physical signal bit
  while configuration and transaction validation require ID zero.
- Maximum outstanding depth: **1** in the M3/M4 implementation. The existence of
  a depth limit is declared, but multiple outstanding support is not yet
  implemented.
- Burst types: FIXED, INCR, WRAP. Reserved encoding `2'b11` is rejected.
- FIXED: 1–16 beats.
- INCR: 1–256 beats, subject to the 4 KiB boundary.
- WRAP: 2, 4, 8, or 16 beats, with wrap alignment and boundary rules.
- Exclusive accesses are modeled by M3 transaction constraints but are rejected
  by the active M4 driver. Full exclusive transport and monitor semantics are
  not implemented.
- AXI4-Lite is rejected; `axi4_lite_mode` is not a supported mode.

## 3. Status and evidence model

### 3.1 Allowed status values

| Status | Meaning | May advance? |
| --- | --- | --- |
| `not-started` | No implementation or acceptance work has begun. | No |
| `in-progress` | Work is active; no verified result yet. | No |
| `implemented` | Code exists, but the acceptance command has not been captured at this revision. | No |
| `verified` | The acceptance command ran, exited successfully, and produced the required markers/log. | Yes |
| `partial` | A defined subset is verified; the remainder has a deviation ID, owner, and target. | Only with an explicit gate decision |
| `deferred` | Deliberately not implemented in this milestone; a deviation ID and target milestone exist. | Only with an explicit gate decision |
| `blocked` | Cannot proceed because of an external dependency, missing tool, or unresolved protocol question. | No |
| `out-of-scope` | Excluded from the declared profile for all milestones unless explicitly promoted. | Yes, but never claimed as supported |
| `needs-review` | A clause or requirement is ambiguous or not yet mapped. | No |

### 3.2 Evidence standard

A feature is `verified` only when all of the following are recorded:

- Feature ID and revision of this document.
- Exact command, including test name, seed, and simulator.
- Exit code.
- Required marker(s) and UVM report summary.
- Log path outside `build/`, for example
  `/tmp/opencode/axivip-logs/<milestone>/<name>.log`.
- For waveform-enabled runs, the waveform path and non-zero size.
- For a negative test, the expected error/warning and the proof that it was
  detected, not merely that the simulator exited.

Use the repository pattern:

```sh
mkdir -p /tmp/opencode/axivip-logs/<milestone>
make <target> 2>&1 | tee /tmp/opencode/axivip-logs/<milestone>/<name>.log
echo "exit=${PIPESTATUS[0]}"
```

`make run` and `make run-m4` perform the authoritative gate checks described in
`AGENTS.md`. New milestone tests must add checks; existing checks must not be
weakened, deleted, or bypassed to make a run pass.

### 3.3 Prohibited claims

- Do not write "100%", "fully compliant", "all AXI4", or "bug-free".
- Do not mark a feature `verified` from source inspection alone.
- Do not treat a passing loopback test as proof of multiple-outstanding,
  exclusive, interleaving, or AXI5 support.
- Do not suppress a simulator warning without a named rationale and a command
  demonstrating it is a false positive.
- Do not change a test, marker, counter, or Makefile gate to hide a failure.

## 4. Global AXI4 invariants

These invariants apply to every milestone in which the relevant behavior exists.
A milestone feature may add scope, but it may not contradict a global invariant.

| ID | Invariant | Issue H reference | Applicability |
| --- | --- | --- | --- |
| G-01 | All interface signals are sampled on the rising edge of `ACLK`. Outputs change only after a rising edge; there are no combinational paths between interface inputs and outputs. `ARESETn` is active-LOW, may assert asynchronously, and deasserts synchronously. `VALID` is LOW during reset. | A3.1, A3.1.1, A3.1.2 | Direct |
| G-02 | A transfer occurs only when `VALID` and `READY` are both HIGH. A transmitter must not wait for `READY` before asserting `VALID`; once asserted, `VALID` remains asserted until the handshake; payload remains stable while `VALID` is HIGH and `READY` is LOW. A receiver may wait for `VALID`, and may deassert `READY` before `VALID` is asserted. | A3.2.1, A3.2.2 | Direct |
| G-03 | Write dependencies: the Manager must not wait for `AWREADY`/`WREADY`; the Subordinate waits for the required address/data handshakes before `BVALID`; `BVALID` must not wait for `BREADY`. Read dependencies: the Manager must not wait for `ARREADY`; the Subordinate must not wait for `RREADY` before `RVALID`; `RVALID` follows the accepted `AR` request. | A3.3.1 | Direct |
| G-04 | Request and data payloads are stable while stalled: address/control while `AxVALID` is HIGH, write data/`WSTRB`/`WLAST` while `WVALID` is HIGH, and read data/`RRESP`/`RLAST` while `RVALID` is HIGH. | A3.2.2, A3.4.4 | Direct |
| G-05 | `AxSIZE` encodes 1–128 bytes per transfer and must not exceed the data-channel width. `AxLEN` encodes beats minus one. `AxBURST` selects FIXED, INCR, or WRAP; `2'b11` is reserved. The first address and subsequent addresses follow the A3.4.1/A3.4.2 equations. | A3.4.1, A3.4.2, Tables A3-2/A3-3 | Direct |
| G-06 | A transaction must not cross a 4 KiB address boundary. Early termination is not supported: the Manager completes all beats; for writes it may deassert all strobes, and for reads it may discard data. | A3.4.1 | Direct |
| G-07 | WRAP requires a size-aligned start address and a length of 2, 4, 8, or 16 beats; the wrap boundary is the start address aligned to `Size * Length`. FIXED keeps the address constant and is limited to 16 beats. INCR increments by `Size` after the first transfer (AXI4 INCR extends to 1–256 beats). | A3.4.1 | Direct |
| G-08 | Each write transaction receives one completion response on `B`; `BID` must match `AWID`. Each read beat carries `RRESP`; `RID` must match `ARID`; `RLAST` marks the final read beat. AXI4 response encodings are `OKAY`, `EXOKAY`, `SLVERR`, and `DECERR`. | A3.4.4, A3.4.5, Table A3-5; A5.1 | Direct |
| G-09 | Transactions with the same ID and destination remain ordered; responses with the same ID return in request order. Different IDs have no ordering guarantee. Write data is issued in request order. Read data from different IDs may be interleaved. | A5.1, A5.2, A6.3, A6.5 | Direct |
| G-10 | An exclusive sequence is an exclusive read followed by an exclusive write to the same address with the same ID. The address is aligned to `Size * Length`; the byte count is a power of two; the length is at most 16 beats. `EXOKAY` indicates success; `OKAY` on an exclusive read or write indicates failure/unsupported. The A7.2.4 shareable-domain restriction relies on the ACE `AxDOMAIN` signal, which is not present in the pure AXI4 profile. | A7.2, A7.2.1–A7.2.5 | Adapted: full transport/monitor is deferred; ACE `AxDOMAIN` excluded |
| G-11 | The configured profile is explicit: address, data, ID, user widths, outstanding depth, burst support, and unsupported features are declared and enforced. Unsupported modes are rejected, not silently approximated. | Project; G3 interface property summary | Adapted |
| G-12 | The protocol checker is independent of the driver/monitor. Checks are named, actionable, and must not be disabled to obtain a pass. | Project; A3.3.1 | Project |

## 5. Milestone map and current gate status

| Milestone | Theme | Current status | Primary gate |
| --- | --- | --- | --- |
| M0 | Reproducible project setup | `complete` | `./setup.sh`, clean build |
| M1 | Minimal UVM compile/run baseline | `complete` | `make clean && make run TEST=axivip_uvm_smoke_test` |
| M2 | Common infrastructure | `complete` | `make run TEST=amba_axi_m2_m3_test`, lint |
| M3 | AXI protocol model and transactions | `complete for docs/AXI4_PROFILE.md` | `make run TEST=amba_axi_m2_m3_test` |
| M4 | Interface, driver, monitor, checker | `complete for single-outstanding loopback; deviations D-01–D-03, D-05` | `make run-m4` |
| M5 | Agents, environment, callbacks, analysis | `complete`; sequential depth-1 engines verified by M5, pipelined engines verified by Pre-M6 | `make run-m5` |
| Pre-M6 | Hardening: multiple outstanding, USER, byte lanes, stall detection, test hygiene | `complete`; closes D-01 and D-03, partly closes D-05 | `make regress` |
| M6 | Scoreboard, coverage, error handling | `complete` (`PASS WITH DEVIATIONS`: `EXOKAY` unreachable under `D-02`) | `make regress` (19/19) |
| M7 | Directed suite, sequences, seeded regression | `not-started` | planned M7 regression |
| M8 | VCS/Questa portability qualification | `not-started`; unqualified | recorded runs per claimed simulator |
| M9 | Release readiness and documentation | `not-started` | all prior gates plus release review |

**M4 was not a clean full-scope pass.** `MILESTONES.md` records it as complete for
the single-outstanding loopback profile. The Pre-M6 work (Section 6.6a) extends
the VIP and closes D-01 and D-03; D-02 stays open and D-05 is closed only for its
observable consequences. The M4 evidence itself is unchanged: the depth-1
engines and their timing are kept so the M4/M5 tests still run against them.

## 6. Per-milestone feature specifications

Each milestone section contains: goal, entry condition, feature table, exit
gate, evidence, and the adaptation required before the next milestone. Every
feature has an ID of the form `FS-Mx-nn`.

### 6.1 M0 — Reproducible project setup

**Goal:** a new checkout can find the toolchain, build in an isolated directory,
and run the documented entry points.

**Entry:** repository sources and `setup.sh` are present.

| ID | Requirement | Reference / applicability | Acceptance and evidence | Status |
| --- | --- | --- | --- | --- |
| FS-M0-01 | `setup.sh` locates Verilator and validates `UVM_HOME`, with a clear failure when either is missing. | Project | `./setup.sh` exits 0 and prints the resolved tool/UVM paths. Missing-variable negative check is recorded. | `verified` (MILESTONES M0) |
| FS-M0-02 | The default source manifest includes the interface, `dv_common_pkg`, AXI package, smoke test, and unit-test package in a valid order. | Project | Clean build compiles every listed source; include order is documented. | `verified` (MILESTONES M0) |
| FS-M0-03 | Generated outputs live under `build/`; `build/` is ignored and removable by `make clean`. | Project | `make clean` removes generated outputs; `.gitignore` covers `/build/`, `/.deps/`, `*.fst`, `*.vcd`. | `verified` (MILESTONES M0) |
| FS-M0-04 | Build/run entry points and setup notes exist and match the Makefile. | Project | `PROJECT_SETUP.md` and `RUN_GUIDE.md` commands execute as written. | `verified` (MILESTONES M0) |
| FS-M0-05 | A missing or misordered source fails with an actionable message rather than a cryptic simulator error. | Project | Negative check is recorded in the milestone evidence. | `verified` (historical, MILESTONES M0) |

**Exit gate M0**

- [x] `./setup.sh` succeeds.
- [x] Clean build runs from documented commands.
- [x] Build output isolation and ignore rules are present.
- [x] Missing-source diagnostic was demonstrated.

**Evidence:** `MILESTONES.md` M0; the clean build is re-covered by M1.

**Adaptation to M1:** freeze the tool versions and source order in the M1
evidence record. Do not add protocol behavior during setup work.

---

### 6.2 M1 — Minimal UVM compile and run baseline

**Goal:** prove that the pinned open-source toolchain can compile and run one
named UVM test deterministically.

**Entry:** M0 gate passes.

| ID | Requirement | Reference / applicability | Acceptance and evidence | Status |
| --- | --- | --- | --- | --- |
| FS-M1-01 | A minimal top, test, and package use only supported SystemVerilog/UVM constructs. | Project | Source set builds under Verilator 5.054 + UVM 1800.2-2020.3.1. | `verified` |
| FS-M1-02 | Tool and UVM versions are pinned and recorded. | Project | Version strings appear in the run log or `PROJECT_SETUP.md`. | `verified` |
| FS-M1-03 | `UVM_NO_DPI` limitations are documented, and the expected UVM warnings remain visible. | Project | `NO_DPI_USED` and `NO_VISIT_CHECK` are recorded; no Verilator warnings. | `verified` |
| FS-M1-04 | A named smoke test prints a unique pass marker and a UVM report summary. | Project | `axivip_uvm_smoke_test` prints `AXIVIP_UVM_SMOKE_PASS`; `UVM_ERROR : 0`, `UVM_FATAL : 0`. | `verified` |
| FS-M1-05 | A clean build and run are deterministic from a clean checkout. | Project | `make clean && make run TEST=axivip_uvm_smoke_test` exits 0; repeat run is identical in pass/fail outcome. | `verified` |
| FS-M1-06 | Exact command, exit status, versions, and UVM report are recorded. | Project | Evidence is in `MILESTONES.md` M1 and the captured log. | `verified` |

**Exit gate M1**

- [x] Clean build succeeds with the pinned toolchain.
- [x] Named smoke test runs and prints the pass marker.
- [x] Zero `UVM_ERROR` and zero `UVM_FATAL`.
- [x] `UVM_NO_DPI` warnings are visible and explained.
- [x] Exact command and log are recorded.

**Evidence:** `MILESTONES.md` M1 (2026-11-08); `make clean && make run
TEST=axivip_uvm_smoke_test`.

**Adaptation to M2:** record the exact Verilator/UVM versions and the
`UVM_NO_DPI` limitation in the M2 entry notes. M2 may add common code but may not
change the smoke marker or its gate.

---

### 6.3 M2 — Common infrastructure

**Goal:** provide only the shared utilities, macros, base classes, and UVM
infrastructure that the AXI VIP actually uses.

**Entry:** M1 gate passes.

| ID | Requirement | Reference / applicability | Acceptance and evidence | Status |
| --- | --- | --- | --- | --- |
| FS-M2-01 | `dv_common_pkg` provides the common utilities, macros, and minimal base classes needed by the AXI components; no speculative framework layers. | Project | Package compiles; used symbols are traceable to AXI components. | `verified` |
| FS-M2-02 | Focused tests cover utility boundaries, base transaction copy/compare, factory-created configuration and sequencers, and analysis connectivity. | Project | M2 test passes; TLM FIFO receives the expected item. | `verified` |
| FS-M2-03 | Source remains standard SystemVerilog/UVM; simulator-specific workarounds are small, isolated, and documented. | Project | Clean lint/build; each workaround has a tool/version note. | `verified` |
| FS-M2-04 | Package dependencies and include order are documented. | Project | `PROJECT_SETUP.md` or package comments list the order and dependencies. | `verified` |
| FS-M2-05 | No warning is suppressed without a named rationale. | Project | Log shows warnings; no blanket `-Wno-*` or equivalent. | `verified` |

**Exit gate M2**

- [x] Clean Verilator lint and build pass.
- [x] Focused common-infrastructure tests pass.
- [x] Factory, configuration, sequencer, and analysis connectivity are exercised.
- [x] Include order and dependencies are documented.
- [x] No unjustified warning suppression.

**Evidence:** `MILESTONES.md` M2 (2026-11-08); `make run
TEST=amba_axi_m2_m3_test` and the lint command in `AGENTS.md`.

**Adaptation to M3:** freeze the common API used by the AXI package. New common
features require a written justification tied to an M3 feature ID; do not expand
the framework speculatively.

---

### 6.4 M3 — AXI protocol model and transactions

**Goal:** define and enforce the declared AXI4 transaction model, including
widths, burst/address rules, ordering assumptions, unsupported features, typed
virtual interface, and master/slave sequencers.

**Entry:** M2 gate passes.

| ID | Requirement | Reference / applicability | Acceptance and evidence | Status |
| --- | --- | --- | --- | --- |
| FS-M3-01 | Declare the supported profile as AXI4 (not AXI5) and document deferred features. | Project; Issue H Part G (G3) interface property summary and Parts B–F are used only as a checklist of AXI4-Lite/AXI5/ACE-only options | `docs/AXI4_PROFILE.md` declares AXI4, widths, outstanding depth, and exclusions. | `verified` |
| FS-M3-02 | Define address, data, ID, and interface `USER` widths with defaults and legal ranges. | A3.4.1 (address); A3.4.4 (data width); A5.1, A5.2 (ID); A8.3 (USER) | Default 32/64/4; address 1–64; data 8–1024 power-of-two bytes; ID 0–32; interface `USER_WIDTH` defaults to 8 (per-channel widths 0..64 are configured in the port configuration, Pre-M6). Transaction-level `USER` propagation is FS-M4-13. | `verified` |
| FS-M3-03 | Transaction fields include ID, address, length, size, burst, lock, cache, protection, QoS, and region. | A3.4.1; A4.3, A4.7; A5.1, A5.2; A8.1, A8.2; A2 signal lists as names only | Transaction class exposes and copies these fields; field widths match configuration. Interface `USER` signals exist, but transaction-level propagation is deferred to FS-M4-13. | `verified` |
| FS-M3-04 | Configuration and transaction constraints enforce the declared profile and reject unsupported modes. | Project; A3.4.1 | `apply_configuration()` and `is_transaction_valid()` enforce widths and burst capabilities; AXI4-Lite is rejected. | `verified` |
| FS-M3-05 | Represent and validate the A3.4.1 address/burst rules for INCR, FIXED, and WRAP, including alignment, wrap boundary, and 4 KiB containment. | A3.4.1, A3.4.2 | Directed tests cover the 4 KiB boundary, aligned/misaligned WRAP, FIXED constant address, and exclusive alignment. Byte-lane cases are covered by FS-PRE6-06. | `verified` |
| FS-M3-06 | Reject any transaction that crosses a 4 KiB boundary. | A3.4.1 | Directed boundary tests pass; crossing item is rejected with a named reason. | `verified` |
| FS-M3-07 | Enforce FIXED ≤16 beats, WRAP lengths 2/4/8/16 with aligned start, INCR ≤256 beats, and reserved `2'b11` rejection. | A3.4.1, Tables A3-2/A3-3 | Directed legal/illegal cases pass with explicit expected results. | `verified` |
| FS-M3-08 | Model narrow transfers, unaligned starts, and write strobes consistently with `AxSIZE` and byte lanes. | A3.4.4 | Width tests cover a narrow configuration; narrow/unaligned byte-lane examples and the checker are covered by FS-PRE6-06. | `verified` (closed in Pre-M6) |
| FS-M3-09 | Implement `AxID`, `AxLEN`, `AxSIZE`, `AxBURST`, `AxCACHE`, and `AxPROT` fields and constraints. | A3.4.1; A4.3, A4.7; A5.1, A5.2 | Constraint tests reject illegal FIXED length, 4 KiB crossing, and illegal WRAP length; size bounds and reserved-encoding rejection are enforced by the constraint; cache/prot bits are stored and copied. | `verified` |
| FS-M3-10 | Model exclusive-request legality: same-ID read/write pair rule, INCR, alignment to `Size * Length`, power-of-two bytes, and ≤16 beats. | A7.2.1, A7.2.4 | Alignment tests pass; power-of-two/≤16 are enforced by the constraint but not yet explicitly directed. The same-ID pair rule is not exercised because the M4 driver rejects exclusive items. The ACE `AxDOMAIN` shareable-domain bullet is excluded. | `partial` — D-02 |
| FS-M3-11 | Provide the typed virtual-interface handle and master/slave sequencers. | Project | Sequencers construct and can be started by tests. | `verified` |
| FS-M3-12 | Directed tests cover legal/illegal burst length, alignment, 4 KiB boundary, WRAP rules, and width/support cases; the reserved encoding is rejected by the transaction constraint. | Project; A3.4.1 | M2/M3 test passes; exactly 12 deliberate `UNSATCONSTR` warnings from the documented M3 negative tests; zero UVM errors/fatals. | `verified` |
| FS-M3-13 | Randomization is repeatable by seed on Verilator, and boundary cases have explicit expected results. | Project | A recorded seed reproduces the same legal/illegal classification. | `verified` |
| FS-M3-14 | Declare a finite maximum outstanding depth and ID width policy. | A5.1, A5.2; project | Profile declares depth 1 for the current implementation and the ID-width policy. Multiple outstanding capability is tracked as D-01. | `verified` |

**Exit gate M3**

- [x] AXI4 profile, widths, defaults, and exclusions are documented.
- [x] Transaction model and constraints enforce burst, address, size, length, and 4 KiB rules.
- [x] Directed legal/illegal tests pass with explicit expected results.
- [x] Seeded randomization reproduces the same result.
- [x] The 12 deliberate `UNSATCONSTR` warnings are exactly the documented ones.
- [x] Typed interface and sequencers are present.

**Evidence:** `MILESTONES.md` M3; `make run TEST=amba_axi_m2_m3_test`;
`docs/AXI4_PROFILE.md`.

**Adaptation to M4:** the M4 implementation must consume the M3 profile, not
redefine it. Before M4 starts, record which M3 `partial` items are implemented in
M4 and which remain deferred. The single-outstanding limitation must be stated
in every M4 test summary.

---

### 6.5 M4 — Interface, driver, monitor, and protocol checks

**Goal:** implement and verify the minimal master/slave loopback path, independent
protocol checker, monitor reconstruction, response plans, reset abort, and
injected-violation detection for the single-outstanding profile.

**Entry:** M3 gate passes, with FS-M3-08, FS-M3-10, and D-01 explicitly carried.

| ID | Requirement | Reference / applicability | Acceptance and evidence | Status |
| --- | --- | --- | --- | --- |
| FS-M4-01 | Implement one master/slave path with reset, AW/W/B/AR/R handshakes, independent address/data progress, and backpressure. | A3.1, A3.2, A3.3.1 | `make run-m4` exits 0; waveform shows handshake under delayed READY. | `verified` |
| FS-M4-02 | Provide an independent checker for payload stability, reset behavior, burst legality, 4 KiB crossings, LAST position, response ordering, and ID matching, plus an explicit handshake-dependency assertion that VALID does not wait for READY. | A3.2.2, A3.3.1, A3.4.1, A3.4.5, A5.1 | Named checks fire on injected faults; checker is separate from driver/monitor. The current checker covers stability/reset/burst/response/ID but has no explicit VALID-not-waiting-for-READY check ID; normal handshakes are exercised structurally. | `partial` — D-05 (see FS-PRE6-09 for the closed part) |
| FS-M4-03 | Slave response plans control response data, response codes, and delays for address READY, write-data READY, and response VALID. | A3.4.5; project | Directed delayed-READY and response-delay cases pass. | `verified` |
| FS-M4-04 | Monitor reconstructs completed reads and writes and publishes master/slave transaction views through analysis ports. | Project; A3.4.4, A3.4.5 | Analysis subscribers receive reconstructed items; `[M4_LOOPBACK]` is logged. | `verified` |
| FS-M4-05 | Reset or watchdog interrupt returns a copied response item with `aborted=1`; the request remains unchanged. | A3.1.2; project | Reset-abort directed test passes; no partial response is reported as successful. | `verified` |
| FS-M4-06 | Directed loopback tests cover FIXED, INCR, and WRAP reads/writes, delayed READY, response backpressure, reset abort, and recovery. | A3.4.1, A3.4.5 | `make run-m4` logs `[M4_LOOPBACK]`; all directed cases pass. | `verified` |
| FS-M4-07 | An injected violation is detected by a named check, not by a simulator crash. | A3.2.2 | `[M4_INJECT]` is logged; the expected check name appears. | `verified` |
| FS-M4-08 | Bounded tests show no deadlock. | A3.3.1 | Test timeout is not reached; handshakes complete in all directed cases. | `verified` |
| FS-M4-09 | Support multiple outstanding requests distinguished by `AxID`, with per-ID ordering and cross-ID independence. | A5.1, A5.2, A6.3 | Closed in Pre-M6: see FS-PRE6-01, FS-PRE6-03. | `verified` (Pre-M6) |
| FS-M4-10 | Support read-data interleaving for different IDs and maintain write-data ordering. AXI4 does not permit write-data interleaving; AXI5 Resource-Plane interleaving is out of scope. | A5.2.1, A5.2.2 | **Not implemented.** Single-outstanding path cannot exercise it. The MILESTONES "write data interleaving" wording is interpreted as write-data ordering under multiple outstanding, not as AXI5 Resource-Plane interleaving. | `verified` (Pre-M6: FS-PRE6-02) |
| FS-M4-11 | Support full exclusive read/write transport and an exclusive monitor. | A7.2 | **Not implemented.** M3 constraints exist, but the active driver rejects exclusive items. | `deferred` — D-02 |
| FS-M4-12 | Full checker coverage for narrow/unaligned transfers and `WSTRB` lane legality. | A3.4.4 | Closed in Pre-M6: see FS-PRE6-06. | `verified` (Pre-M6) |
| FS-M4-13 | Propagate and check `USER` fields end-to-end. | A8.3 user-defined signaling | Closed in Pre-M6: see FS-PRE6-07. | `verified` (Pre-M6) |

**Exit gate M4**

- [x] Directed read/write FIXED/INCR/WRAP loopback tests pass.
- [x] Normal and delayed READY/backpressure cases pass.
- [x] Independent checker detects the injected payload-stability violation by name.
- [x] D-05 recorded: the checker has no explicit VALID-not-waiting-for-READY assertion.
- [x] Monitor reconstruction and analysis ports work.
- [x] Reset abort returns `aborted=1` and recovery works.
- [x] No deadlock in bounded tests.
- [x] `make run-m4` exits 0 with `[M4_LOOPBACK]` and `[M4_INJECT]`.
- [x] **Gate result: PASS WITH DEVIATIONS D-01, D-02, D-03, D-05.** Multiple outstanding, read-data interleaving, exclusive transport, full narrow/unaligned/strobe checks, USER propagation, and an explicit VALID-not-waiting-for-READY checker assertion are not claimed.

**Evidence:** `MILESTONES.md` M4; `make run-m4`.

**Adaptation to M5:** M5 must not expose configuration that implies multiple
outstanding, read-data interleaving, exclusive, or USER support. If M5 adds an
outstanding depth field, values greater than 1 must be rejected or clearly capped
at 1 with a warning. The M5 environment and tests must state D-01, D-02, D-03,
and D-05 in their coverage/limitations. If the project chooses to close D-01
before M5, that is a separate, explicitly verified change and this document must
be revised first.

---

### 6.6 M5 — UVM agents, environment, callbacks, and analysis integration

**Goal:** turn the tested driver/monitor/checker into reusable active/passive
agents and a configurable environment, without overstating the M4 transport
limitations.

**Entry:** M4 gate signed; D-01 through D-03 and D-05 disposition recorded.

| ID | Requirement | Reference / applicability | Acceptance and evidence | Status |
| --- | --- | --- | --- | --- |
| FS-M5-01 | Active and passive agent configurations are supported; passive mode creates no driver and does not drive the interface. | Project | Active and passive tests instantiate the expected components; passive mode has no driver. | `verified` |
| FS-M5-02 | Environment builds agent(s), checker, scoreboard hook, and analysis connections from configuration. | Project | Environment smoke runs; expected topology is logged. | `verified` |
| FS-M5-03 | Configuration supports dynamic reconfiguration of delays and outstanding-depth limits, within the implemented transport. | Project | Reconfiguration test changes delays; depth >1 is rejected or capped at 1 with a clear message until D-01 is closed. | `verified` (master `extra_resp_ready_delay` and slave `extra_slave_ready_delay` via `reconfigure()`; outstanding >1 rejected with `reconfigure()` returning 0; `[M5_RECONFIG]`, `[M5_SLVCFG]`). |
| FS-M5-04 | Factory creates each expected component exactly once. | Project; UVM factory | Component-count check passes; no duplicates. | `verified` |
| FS-M5-05 | Configuration object propagates to agent, driver, monitor, checker, and sequencer as intended. | Project | Each component observes the expected config values. | `verified` for agent, master driver, slave driver, both monitors and the checker's vif/instance (`[M5_RECONFIG]` propagation). The sequencers and protocol checker take no cfg object by design, so no value check applies. |
| FS-M5-06 | Pre/post-drive callback hooks are invoked at documented points and can observe or modify the transaction. | Project | Callback counter/flags prove invocation order. | `verified` (monitor `pre_collect`/`post_observe`; master driver `pre_drive`/`post_drive`; slave driver `pre_drive`/`post_drive` via `amba_axi_slave_driver_callback`, `[M5_SLVCFG]`). |
| FS-M5-07 | Analysis ports connect monitor/checker outputs to subscribers without unresolved connections. | Project | TLM FIFO/subscriber receives expected transaction views. | `verified` |
| FS-M5-08 | Active and passive smoke cases pass. | Project | `amba_axi_m5_env_active_test` (`[M5_ACTIVE]`, `[M5_CB]`) and `amba_axi_m5_env_passive_test` (`[M5_PASSIVE]`) pass via `make run-m5`. | `verified` |
| FS-M5-09 | No unresolved UVM connection warnings or errors. | Project | UVM report summary shows zero errors/fatals; no unresolved-connection warning. | `verified` |
| FS-M5-10 | Carry-forward limits are visible in the environment and tests. | Project; M4 deviations | Config/test output states depth=1 and excludes read-data interleaving, exclusive, USER claims, and the D-05 checker gap. | `verified` |

**Exit gate M5**

- [x] Active and passive smoke cases pass.
- [x] Each expected component is created exactly once.
- [x] Config propagation (FS-M5-05), master and slave driver callbacks, and analysis connections are verified.
- [x] Depth >1 is rejected or clearly capped until D-01 is closed.
- [x] No unresolved UVM connection warnings; zero UVM errors/fatals.
- [x] Logs and exact commands are recorded (MILESTONES.md, M5).

**Adaptation to M6:** freeze the analysis transaction schema, the memory-model
assumptions, and the coverage-bin list. Record whether D-01, D-02, and D-05 are
still open; the M6 scoreboard/coverage scope must exclude unsupported behavior or
explicitly add it as new M6 work.

---

### 6.6a Pre-M6 hardening

**Goal:** close the limitations that would otherwise make the M6 scoreboard and
coverage unreliable, and make the regression and its gates trustworthy.

| ID | Requirement | Reference / applicability | Acceptance and evidence | Status |
| --- | --- | --- | --- | --- |
| FS-PRE6-01 | Multiple outstanding reads and writes up to `max_outstanding_*` (1..16). Same-ID responses stay in order; responses to different IDs may return out of order. | A5.1, A6.3 | `amba_axi_pre6_outstanding_test`: `[PRE6_OUTSTANDING]` (driver 4 writes and 4 reads outstanding; checker 3 writes and 4 reads), `[PRE6_ORDER]`, `[PRE6_REORDER]` | `verified` (closes D-01) |
| FS-PRE6-02 | Read data of different IDs may be interleaved beat by beat; write data is never interleaved. | A5.2, A6.3 | `[PRE6_INTERLEAVE]` switches=6 for two 4-beat reads | `verified` |
| FS-PRE6-03 | The driver never exceeds the configured depth; the checker reports a request above it by name. | Project | `[PRE6_LIMIT]` max_wr=2 at depth 2; `[PRE6_OUTLIM]` negative test for `AXI_CHK_WRITE_OUTSTANDING` and `AXI_CHK_READ_OUTSTANDING`, legal again at depth 2 | `verified` |
| FS-PRE6-04 | A read may overlap a write; `AXI_CHK_MIXED_OUTSTANDING` is removed. | A3.1 | `[PRE6_RW_OVERLAP]`, checker 0 violations | `verified` |
| FS-PRE6-05 | The monitor accepts W data before AW and matches B/R by ID. | A3.3.1 | `[PRE6_WFIRST]` W at cycle 1, AW at cycle 5, data and strobes intact | `verified` |
| FS-PRE6-06 | WSTRB may enable only byte lanes that carry data for the beat. Stimulus, `is_transaction_valid()` and the checker use one lane function. | A3.4.1, A3.4.4 | `[PRE6_LANES]` hand-computed values; `[PRE6_WSTRB]` two illegal strobes reported once each by `AXI_CHK_WSTRB_LANE` | `verified` (closes the WSTRB part of D-03) |
| FS-PRE6-07 | USER is carried on AW, W, B, AR and R with per-channel widths, in both driver engines, and is part of the stability checks. | A8.3 | `[PRE6_USER]` in `amba_axi_pre6_user_test` (pipelined) and `amba_axi_pre6_user_seq_test` (sequential) | `verified` (closes the USER part of D-03) |
| FS-PRE6-08 | During reset only VALID outputs are constrained; a reset with k outstanding requests aborts all k and traffic recovers. | A3.1.2 | `[PRE6_RESETRULE]`: READY high during reset is not reported, AWVALID during two reset cycles is reported twice; `[PRE6_RESET]` 3 aborted responses then recovery | `verified` |
| FS-PRE6-09 | A stall (work pending, no handshake for `handshake_timeout` cycles) is reported by `AXI_CHK_HS_STALL`. The VIP master raises VALID without waiting for READY. | A3.2.1 | `[PRE6_HS_STALL]` stuck VALID and missing B each reported once; `[PRE6_RV]` master completes 4 transactions against a slave that raises READY only after VALID | `verified` for observable consequences; see D-05 |
| FS-PRE6-10 | An exclusive access address is aligned to the total transaction size. | A7.2.4 (text checked in the Issue H PDF) | `[PRE6_EXCL]` | `verified` (constraint only; transport is D-02) |
| FS-PRE6-11 | Environment-level agents use the pipelined engines and the shared checker. | Project | `[PRE6_ENV]` 8 transactions, driver 4/4, checker 4/4 | `verified` |
| FS-PRE6-12 | Test hygiene: unconsumed monitor items fail the test; the marker gate fails when `tests/markers.txt` or a test's line is missing; the UNSATCONSTR gate matches constraint text, not line numbers. | Project | `[PRE6_FIFO]`; `make regress REGRESS_TESTS=unknown` fails; exactly 12 UNSATCONSTR in `amba_axi_m2_m3_test` | `verified` |

**Evidence (2026-11-17, Verilator 5.054, UVM 1800.2-2020.3.1, `UVM_NO_DPI`):**
`make regress WAVE=off` in a clean `git worktree` of the committed tree exit 0, 13 of 13 tests pass
(`/tmp/opencode/axivip-logs/pre6/regress.log`, per-test logs in the same folder). The same 13 also passed in the working tree after `make clean`. Do not run two regressions in one working tree at once: they share `build/` and corrupt each other.

**Mutation evidence.** To show the new tests are not vacuous, four deliberate
breaks were applied one at a time and each made the named test fail before
being reverted: monitor ignoring W before AW (`wfirst`), checker without the
WSTRB lane check (`bus`), slave ignoring the reorder policy (`outstanding`),
monitor matching B to the oldest write instead of by ID (`outstanding`).

**Defects found while building the tests (all fixed):**
1. M4/M5 stimulus enabled all 8 byte lanes for 4-byte beats (A3.4.4 "Write strobes" violation, previously undetected).
2. `AXI_CHK_RESET` also constrained READY, which the specification leaves free.
3. The read watchdog of the pipelined master aborted a read that was accepted in the same cycle another round ended.
4. Exclusive alignment was checked per beat instead of per transaction.

**M6 entry decisions (frozen here):**

| Topic | Decision |
| --- | --- |
| Reference memory | Byte addressable, associative array keyed by byte address. A write changes only the bytes whose lane is strobed, using `amba_axi_beat_lane_mask()`. A byte never written reads as `mem_default_byte` (default `8'h00`). |
| Memory-backed responder | M6 adds a slave responder that reads and writes the same memory model; plan-driven tests stay valid. The generated default response is not memory data and is not checked by the scoreboard. |
| Read/write collision | AXI gives no ordering between the read and write channels without a dependency. The scoreboard checks a read's data only when no overlapping write was in flight at AR acceptance, or the overlapping write's B was accepted before the AR. Other overlaps are counted as unordered and not compared. |
| Analysis schema | The master view carries id, direction, addr, len, size, burst, lock, cache, prot, qos, region, awuser/aruser, wuser[], ruser[], buser, data[], strb[], resp[]. The slave view carries id, direction, burst_len, data[], resp[], buser, ruser[]. Items are published in completion order. |
| Ordering rules | Same ID in order; different IDs free; read data may interleave across IDs; write data follows AW order. |
| Coverage bins | Per FS-M6-06..09. The outstanding, ID and interleave bins are reachable (D-01 closed); USER bins are reachable. EXOKAY remains unreachable while D-02 is open. |
| Limits | Outstanding depth cap 16, ID width up to 32 (4 in the tests), USER width up to 64. |

---

### 6.7 M6 — Scoreboard, functional coverage, and error handling

**Goal:** verify data, response, ID, and ordering behavior against a memory
reference model, and measure the required functional coverage without claiming
numerical closure prematurely.

**Entry:** M5 gate and Pre-M6 hardening signed; analysis schema and M6 entry decisions frozen in Section 6.6a.

| ID | Requirement | Reference / applicability | Acceptance and evidence | Status |
| --- | --- | --- | --- | --- |
| FS-M6-01 | Define memory-model assumptions: byte-addressable storage, read returns last written byte, writes affect only strobed lanes, unaligned/narrow accesses use the AXI byte lanes. | A3.4.4 | Documented in `docs/M6_SCOREBOARD.md` (Section 1) and implemented in `amba_axi_memory.sv`. | `verified` |
| FS-M6-02 | Implement an associative memory `mem[addr] = data` with strobe-aware writes and byte-lane merging. | A3.4.4 | `amba_axi_m6_sb_mem_test` (`[M6_SB_MEM]`): unit tests cover default, full, partial strobe, narrow, unaligned, FIXED, WRAP, and 16-byte bus, plus end-to-end loopback (`checked_writes=22`). | `verified` |
| FS-M6-03 | Scoreboard compares expected/actual data, response code, ID, LAST, and transaction length. | A3.4.5; A5.1, A5.2 | `amba_axi_scoreboard` checks `AXI_SB_DATA`, `AXI_SB_RESP`, `AXI_SB_ID`, `AXI_SB_LEN`; bus-level LAST is enforced by `AXI_CHK_WLAST`/`AXI_CHK_RLAST` (`[M6_SB_MEM]`, `[M6_SB_MISMATCH]`). | `verified` |
| FS-M6-04 | Check same-ID ordering and response order; allow different-ID reordering only where implemented. | A6.3, A6.5, A6.6 | `[M6_SB_MEM]` verifies `in_order=45 ooo=6`; `[M6_SB_MISMATCH]` catches injected same-ID overtaking (`AXI_SB_ORDER`, count 1). | `verified` |
| FS-M6-05 | Handle read/write collisions and ordering according to the reference model and the implemented outstanding depth. | A6.5, A6.6 | `[M6_SB_COLLISION]`: `checked_reads=4 unordered_collisions=2 errors=0` (ordered write->B->read compared; concurrent overlapping writes/reads skipped as unordered). | `verified` |
| FS-M6-06 | Transaction coverage crosses Burst_Type × Burst_Size × Alignment. | Project; A3.4.1 | `amba_axi_m6_cov_matrix_test` (`[M6_COV_MATRIX]`, `[AXI_COV_REPORT]`): 18/18 reachable bins hit; 6 unreachable alignment bins (`1B x unaligned`, `WRAP x unaligned`) documented in `docs/M6_COVERAGE_REPORT.md`. | `verified` |
| FS-M6-07 | Backpressure coverage bins READY delay 0, 1, 2, and >2 cycles. | A3.2 | `[M6_COV_MATRIX]`: all 20/20 `Channel (AW/W/AR/B/R) x READY delay (0, 1, 2, >2)` bins hit (`sv_bp=100.00`). | `verified` |
| FS-M6-08 | ID/ordering coverage includes same ID, different IDs, and outstanding transactions where supported. | A5.1, A5.2, A6.3 | `[M6_COV_MATRIX]`: all 8/8 bins hit (`same_id=4`, `diff_id=37`, `depth_1=35`, `depth_multi=13`, `rw_overlap=11`, `b_reord=2`, `r_reord=2`, `r_interleave=6`; `sv_id=100.00`), enabled by Pre-M6 closure of D-01. | `verified` |
| FS-M6-09 | Response coverage includes OKAY, EXOKAY, SLVERR, and DECERR. | A3.4.5, Table A3-5 | `[M6_COV_MATRIX]` (`sv_resp=83.33`) and `[M6_ERR_RESP]` (`bresp(okay=1 slverr=1 decerr=1) rresp(okay=5 slverr=5 decerr=5)`); `EXOKAY` remains unreachable while `D-02` is open. | `partial` — D-02 (`EXOKAY` unreachable) |
| FS-M6-10 | Error-injection sequences cover 4 KiB crossing and invalid WRAP length, and distinguish expected failures from unexpected simulator exits. | A3.4.1 | `amba_axi_m6_err_inject_test` (`[M6_ERR_INJECT]`): `drv_reject=4`, `chk_delta=8` (`aw4kb=1`, `ar4kb=1`, `awlen=2`, `arlen=2`, `awburst=1`, `arburst=1`), recovery clean, `UVM_ERROR : 0`, `UVM_FATAL : 0`. | `verified` |
| FS-M6-11 | Produce a coverage report with required bins reviewed and fixed before any closure statement. | Project | `docs/M6_COVERAGE_REPORT.md` reviewed `2026-11-30`: lists all 52 reachable bins (52/52 hit) and 8 unreachable bins explicitly without a 100% claim. | `verified` |
| FS-M6-12 | Seeded data/response/order mismatches are caught by the scoreboard. | Project | `amba_axi_m6_sb_mismatch_test` (`[M6_SB_MISMATCH]`): `caught data=1 resp=1 order=1 id=2 len=2 total=7`, `UVM_ERROR : 0`. | `verified` |

**Exit gate M6**

- [x] Memory model and scoreboard assumptions are documented (`docs/M6_SCOREBOARD.md`).
- [x] Seeded data, response, and ordering mismatches are caught (`[M6_SB_MISMATCH]`).
- [x] Required coverage bins are reviewed and measured (`docs/M6_COVERAGE_REPORT.md`).
- [x] Unreachable bins (`EXOKAY` under D-02, `1B x unaligned`, `WRAP x unaligned`) are explicitly documented.
- [x] Negative tests distinguish expected protocol failures from crashes (`[M6_ERR_INJECT]`, `[M6_SB_MISMATCH]`).
- [x] No numerical closure or "100%" claim is made.
- [x] **Gate result: PASS WITH DEVIATIONS (`D-02` keeps `EXOKAY` unreachable).**

**Gate sign-off M6**

```text
Milestone: M6
Document revision: 1.2
Date: 2026-11-30
Evaluator: lead (merged pre-m6 faa663c)
Commands:
  axbuild make build VERILATOR_FLAGS=--lint-only BUILD_DIR="$PWD/build/obj_lint"
  axbuild make clean && axbuild make regress WAVE=off
  axbuild make run TEST=amba_axi_m2_m3_test WAVE=off
Exit codes: 0, 0, 0 (19/19 PASS)
Markers observed: M6_SB_MEM, M6_SB_COLLISION, M6_SB_MISMATCH, M6_COV_MATRIX, AXI_COV_REPORT, M6_ERR_RESP, M6_ERR_INJECT (plus all 13 prior gate markers)
UVM_ERROR / UVM_FATAL: 0 / 0 across all 19 tests (12 expected %Warning-UNSATCONSTR in amba_axi_m2_m3_test)
Waveform: WAVE=off per .swarm/WORKER_RULES.md (pre-merge waveform runs verified in m6-claude/mem_wave.log and m6-opencode-review/cov_matrix_wave.log)
Features verified: FS-M6-01..08, FS-M6-10..12
Features partial/deferred: FS-M6-09 (D-02: EXOKAY unreachable)
Gate result: PASS WITH DEVIATIONS
Notes: 64-bit data width in tests limits Burst_Size to 1B..8B; exclusive transport (D-02) and residual passive D-05 remain open.
```

**Adaptation to M7:** freeze the required-bin set (`docs/M6_COVERAGE_REPORT.md`), seed list, timeout policy, and known-unreachable bins (`EXOKAY` under `D-02`). M7 sequences and tests may use multi-outstanding traffic (D-01 closed in Pre-M6) and must continue excluding exclusive transport while `D-02` remains open.

---

### 6.8 M7 — Directed suite, sequence library, and seeded regression

**Goal:** provide reusable sequences, a directed suite, reproducible seeds,
timeouts, logs, and summaries, then run and expand a regression seed set.

**Entry:** M6 gate signed; required bins and known gaps frozen.

| ID | Requirement | Reference / applicability | Acceptance and evidence | Status |
| --- | --- | --- | --- | --- |
| FS-M7-01 | Provide `axi_basic_write_seq`. | Project | Sequence runs a directed write and passes the scoreboard. | `not-started` |
| FS-M7-02 | Provide `axi_basic_read_seq`. | Project | Sequence runs a directed read and passes the scoreboard. | `not-started` |
| FS-M7-03 | Provide `axi_burst_write_seq`. | Project; A3.4.1 | Sequence covers INCR/FIXED/WRAP within the implemented profile. | `not-started` |
| FS-M7-04 | Provide `axi_outstanding_seq`. | Project; A5.1, A5.2, A6.3 | Blocked until D-01 is closed; otherwise it must be explicitly reduced to the single-outstanding profile and named accordingly. | `not-started` |
| FS-M7-05 | Provide `axi_error_inject_seq`. | Project; A3.4.1 | Injected errors are detected by named checks with expected results. | `not-started` |
| FS-M7-06 | Directed suite covers smoke, single/multi-beat burst, backpressure, ordering, and error cases for the implemented feature set. | Project | `make run` + M7 target pass; all directed tests report expected status. | `not-started` |
| FS-M7-07 | Provide documented seed selection, timeout, log, and summary behavior. | Project | Exact plusarg/Make variable is documented at M7 entry; logs include seed and timeout. | `not-started` |
| FS-M7-08 | Run an initial seed set, then expand based on observed bugs and coverage holes. | Project | Seed list and results are recorded; expansion rationale is documented. | `not-started` |
| FS-M7-09 | Any failure reproduces from the logged seed and command. | Project | Re-run of the logged seed produces the same failure. | `not-started` |
| FS-M7-10 | Agreed regression seed list passes with zero unexpected errors. | Project | Summary shows seed count, pass/fail, and zero unexpected UVM errors/fatals. | `not-started` |

**Exit gate M7**

- [ ] All directed tests pass.
- [ ] The agreed seed list passes with zero unexpected errors.
- [ ] Failures reproduce from the logged seed and command.
- [ ] Outstanding-sequence scope matches D-01 status.
- [ ] Coverage holes found by regression are recorded and either fixed or carried with a target.

**Adaptation to M8:** freeze the exact regression command set, seed list, timeout,
log format, and known limitations. These become the portability suite; do not
fork protocol behavior by simulator.

---

### 6.9 M8 — VCS/Questa portability qualification

**Goal:** qualify each claimed commercial toolchain with the same baseline and
directed suite, without changing protocol behavior per simulator.

**Entry:** M7 gate signed.

| ID | Requirement | Reference / applicability | Acceptance and evidence | Status |
| --- | --- | --- | --- | --- |
| FS-M8-01 | Run the minimal baseline and supported directed suite on VCS with a supported UVM release. | Project | Recorded command, versions, exit code, markers, and UVM report. | `not-started` |
| FS-M8-02 | Run the same baseline and suite on Questa with a supported UVM release. | Project | Recorded command, versions, exit code, markers, and UVM report. | `not-started` |
| FS-M8-03 | The same tests, seeds, and expected markers are used on each simulator. | Project | Test list and seed list match the M7 baseline. | `not-started` |
| FS-M8-04 | Portability fixes live in shared source or thin simulator-specific build options; no protocol behavior fork. | Project | Diff review shows no simulator-specific protocol branch. | `not-started` |
| FS-M8-05 | Maintain a compatibility matrix: simulator, version, UVM version, command, pass/fail, known limitations. | Project | Matrix is checked into the documentation and updated at M8 exit. | `not-started` |
| FS-M8-06 | A simulator that is unavailable or not exercised remains `unqualified`; it is never marked pass from source inspection. | Project | Matrix uses `unqualified` explicitly. | `not-started` |
| FS-M8-07 | Clean builds are run on each claimed toolchain. | Project | `make clean` plus the toolchain command exits 0; log recorded. | `not-started` |

**Exit gate M8**

- [ ] Each claimed simulator has a recorded passing run.
- [ ] Each unexercised simulator is explicitly `unqualified`.
- [ ] Compatibility matrix is complete for the claimed scope.
- [ ] No simulator-specific protocol behavior fork exists.
- [ ] Known limitations are recorded.

**Adaptation to M9:** freeze the compatibility matrix, qualified toolchain list,
commands, seeds, and limitations. M9 release notes may only claim the frozen
scope.

---

### 6.10 M9 — Release readiness and documentation

**Goal:** make the VIP usable and honestly documented, with an example
environment, API reference, support matrix, archived evidence, and release notes
that state the exact validated scope.

**Entry:** M8 gate signed for the toolchains claimed; unqualified toolchains are
recorded.

| ID | Requirement | Reference / applicability | Acceptance and evidence | Status |
| --- | --- | --- | --- | --- |
| FS-M9-01 | `README.md` explains purpose, supported profile, quick start, and documentation links. | Project | Commands in README execute as written. | `not-started` |
| FS-M9-02 | `User_Guide.md` explains instantiation, configuration, connection, active/passive use, sequences, and limitations. | Project | A new user can follow it to build the example. | `not-started` |
| FS-M9-03 | `API_Reference.md` documents public classes, configuration fields, sequences, callbacks, and analysis ports. | Project | Every public API used by the example is documented. | `not-started` |
| FS-M9-04 | Provide a complete UVM example environment (loopback or mock DUT) that can be copied and run. | Project | Example runs with documented command and marker. | `not-started` |
| FS-M9-05 | Review public API, supported-feature matrix, source/license provenance, integration steps, and known limitations. | Project | Review record identifies version, reviewer, date, and open items. | `not-started` |
| FS-M9-06 | Re-run clean builds and the agreed regression on each qualified toolchain. | Project | Logs and exit codes recorded for each claimed toolchain. | `not-started` |
| FS-M9-07 | Archive versioned logs and coverage summaries. | Project | Archive path and manifest are recorded; artifacts are not only under `build/`. | `not-started` |
| FS-M9-08 | Release notes state the exact validated scope and explicitly list unqualified tools/features; no blanket "100% quality" claim. | Project; `MILESTONES.md` Quality Goals | Release notes reviewed against the compatibility matrix and deviations. | `not-started` |

**Exit gate M9**

- [ ] All prior gates pass for the claimed scope.
- [ ] README, User Guide, API Reference, and example environment are complete and executable.
- [ ] Public API, support matrix, provenance, integration, and limitations are reviewed.
- [ ] Clean builds and regression run on each qualified toolchain.
- [ ] Logs and coverage summaries are archived outside `build/`.
- [ ] Release notes state exact scope; unqualified items remain explicit.
- [ ] No blanket "100% quality" claim.

**Adaptation after M9:** none. Future protocol or feature changes require a new
document revision and an explicitly scoped milestone; do not silently reopen a
released claim.

## 7. Milestone adaptation protocol

This is the procedure that makes this document evolve with the project. It is
mandatory at every milestone entry and exit.

### 7.1 At milestone entry

1. Confirm the prior milestone gate in Section 6 is signed and its deviations are
   listed in Section 10.
2. Add a revision row to Section 12 with the new milestone, date, and author.
3. Fill in the **entry decisions** for the new milestone. At minimum:
   - exact toolchain versions and commands;
   - configured address/data/ID/user widths;
   - outstanding-depth policy and whether D-01 applies;
   - exclusive-access policy and whether D-02 applies;
   - narrow/unaligned/strobe/USER policy and whether D-03 applies;
   - test names, markers, seeds, and log locations.
4. Replace every `planned` acceptance statement in the new milestone with an
   exact command and expected marker before implementation starts.
5. If a requirement cannot be implemented, create a deviation ID **before**
   coding and record its impact on later milestones.

### 7.2 During the milestone

- Set the feature status to `in-progress` when work starts.
- Keep each change small enough to compile and run.
- Map each change to one or more feature IDs.
- Add tests and gate checks; never weaken an existing gate.
- If a new protocol requirement is discovered, add a new feature ID or a
  `needs-review` row. Do not renumber existing IDs.
- If a previously verified feature regresses, reopen it and record the failure;
  do not leave the old `verified` status in place.

### 7.3 At milestone exit

1. Run every acceptance command for the milestone and capture the log outside
   `build/`.
2. For each feature, set exactly one status: `verified`, `partial`, `deferred`,
   `blocked`, `out-of-scope`, or `needs-review`.
3. For each `partial`/`deferred` item, record:
   - deviation ID;
   - what is missing;
   - impact on later milestones;
   - owner and target milestone;
   - whether downstream claims must exclude it.
4. Update the traceability matrix in Section 8.
5. Update `docs/AXI4_PROFILE.md` if the implemented behavior or declared limits
   changed.
6. Update `MILESTONES.md` status only after the gate result is known.
7. Sign the gate block below.
8. Only then start the next milestone.

### 7.4 Gate sign-off template

Copy this block into the milestone evidence record when the gate is evaluated:

```text
Milestone: Mx
Document revision: <rev>
Date: <UTC date>
Evaluator: <name/agent>
Commands: <exact commands>
Exit codes: <code per command>
Markers observed: <markers>
UVM_ERROR / UVM_FATAL: <counts>
Waveform: <path and size, or not enabled>
Features verified: <IDs>
Features partial/deferred: <IDs and deviation IDs>
Gate result: PASS | PASS WITH DEVIATIONS | FAIL
Notes: <scope limits and follow-ups>
```

### 7.5 Advancement rules

- A milestone may advance only when every required feature is `verified`, or a
  `partial`/`deferred` item has an explicit gate decision and a downstream plan.
- `not-started`, `in-progress`, `blocked`, and `needs-review` block advancement.
- A `partial`/`deferred` item must never be described as supported in a later
  milestone, README, release note, or API document.
- If a later milestone depends on a deferred item (for example M7's outstanding
  sequence depends on D-01), that milestone must either close the item or narrow
  its own claim and record the narrowing.
- A failed gate means the project stays in the current milestone. Do not edit the
  gate, marker, or test to make it pass.
- Reopening a prior milestone creates a new revision row; it does not erase the
  earlier evidence.

## 8. Traceability matrix

The matrix maps protocol clauses to features and acceptance. It is a navigation
aid, not a substitute for the feature tables. Clause numbers are from Issue H
(Part A unless a Part is named).

| Issue H clause / table | Requirement summary | Feature(s) | Milestone | Acceptance |
| --- | --- | --- | --- | --- |
| A3.1, A3.1.1, A3.1.2 | Clock, reset, no combinational paths, reset deassertion | G-01, FS-M4-01, FS-M4-05 | M4 | `make run-m4`, reset-abort test |
| A3.2.1, A3.2.2 | VALID/READY transfer, VALID persistence, payload stability | G-02, G-04, FS-M4-01, FS-M4-02 | M4 | Checker + delayed-READY tests |
| A3.3.1 | Write/read channel handshake dependencies | G-03, FS-M4-02 | M4 | Named checker checks; explicit VALID-not-waiting-for-READY assertion deferred as D-05 |
| A3.4.1 | Request, burst length/size/type, 4 KiB boundary, no early termination | G-05, G-06, G-07, FS-M3-05, FS-M3-06, FS-M3-07 | M3 | Directed boundary/burst tests |
| A3.4.1, Table A3-2 | Size encoding (AxSIZE) and data-width limit | G-05, FS-M3-09 | M3 | Constraint tests |
| A3.4.1, Table A3-3 | FIXED/INCR/WRAP (AxBURST), reserved encoding | G-07, FS-M3-07 | M3 | Burst tests |
| A3.4.1, A3.4.2 | Burst address, wrap boundary, byte lanes, pseudocode equations | G-05, FS-M3-05 | M3 | Address/equation tests |
| A3.4.4 | WDATA/WLAST, RDATA/RLAST, write strobes, narrow/unaligned | G-04, FS-M3-08, FS-M4-04, FS-M4-12 | M3/M4 | Monitor reconstruction; lane/strobe checks in FS-PRE6-06 |
| A3.4.5, Table A3-5 | BRESP/RRESP encodings and read/write response structure | G-08, FS-M4-03, FS-M6-09 | M4/M6 | Response tests and coverage |
| A5.1, A5.2 | ID signals (AxID) and same-ID data ordering | G-09, FS-M3-09, FS-M4-09 | M3/M4 | Constraint tests; multi-outstanding in FS-PRE6-01 |
| A5.2.1 | Read data ordering; RID = ARID; read-data interleaving for different IDs | G-09, FS-M4-10, FS-M6-04 | M4/M6 | FS-PRE6-01, FS-PRE6-02 |
| A5.2.2 | Write data ordering; BID = AWID | G-09, FS-M4-09, FS-M4-10, FS-M6-04 | M4/M6 | FS-PRE6-01 |
| A6.3, A6.5, A6.6 | Transaction/response ordering guarantees | G-09, FS-M6-04, FS-M6-05 | M6 | Scoreboard ordering tests |
| A7.2, A7.2.1–A7.2.5 | Exclusive access sequence, restrictions, EXOKAY/OKAY | G-10, FS-M3-10, FS-M4-11 | M3/M4 | Constraint tests; transport deferred (D-02) |
| A4.3, A4.7 | AxCACHE / AxPROT attributes | G-11, FS-M3-09 | M3 | Field store/copy tests |
| A8.1, A8.2, A8.3 | QoS, Region, and User-defined signaling | FS-M3-03, FS-M4-13 | M3/M4 | Fields present; USER propagation in FS-PRE6-07 |
| A2, G2 | AXI4 signal descriptions and signal lists | G-11 | Profile | Names/widths only |
| G3 | Interface property summary | G-11 | Profile | Used as an exclusion checklist, not an AXI4 feature list |
| Part B (B1) | AXI4-Lite | — | Out-of-scope | `axi4_lite_mode` is rejected |
| Part C (C1, C2) | AXI5 / AXI5-Lite signals and features | — | Out-of-scope | Do not infer AXI5 support |
| Part D–F | ACE/ACE-Lite, AMBA 5 features, ACE5 variants | — | Out-of-scope | Excluded by the AXI4 profile |

## 9. Out-of-scope and deferred features

### 9.1 Out of scope for the declared AXI4 profile

These are **never claimed** by any M0–M9 gate unless a future revision explicitly
adopts them and updates `docs/AXI4_PROFILE.md`:

- AXI5 credited transport, `PENDING`, `CRDT`, `CRDTSH`, Resource Planes, shared
  credits, and activation/stop signaling (Part C, AXI5).
- Atomic transactions (`AWATOP`, AtomicStore/Load/Swap/Compare) (Part E, E1.1).
- Cache maintenance operations, Persist, WriteZero, WriteDeferrable, Prefetch,
  Cache Stash (Part E, E1.2), DeAllocation, InvalidateHint, and ACE cache
  maintenance (Part D, D7).
- Poison and parity-check signals (Part E, E2), Memory Encryption Contexts (MEC),
  MPAM, MTE, RME/GDI, PAS, ACT, DVM (Part D, D13), barriers (Part D, D8), QoS
  accept, busy indicator, trace, loopback, wakeup, and coherency connection
  signals (Parts C–F).
- Read-data chunking (`ARCHUNKEN`, `RCHUNKV`, `RCHUNKNUM`, `RCHUNKSTRB`) (Part C,
  AXI5).
- Unique-ID signaling and AXI5 unique-in-flight rules beyond the generic AXI4
  same-ID ordering (Part C, AXI5).
- Untranslated transactions v1–v4 and MMU flow signaling (Parts C–F).
- AXI5-Lite (Part C), ACE, ACE-Lite, ACE5, ACE5-Lite, ACE5-LiteDVM,
  ACE5-LiteACP (Parts D, F), CHI, APB, and AHB.
- AXI4-Lite (`axi4_lite_mode` is rejected) (Part B).
- Interconnect and full system-level reference-memory modeling beyond the M6
  scoreboard memory model.

### 9.2 Deferred within the current AXI4 plan

| ID | Deferred item | Reason | Target |
| --- | --- | --- | --- |
| D-01 | ~~Multiple outstanding requests, per-ID ordering, cross-ID reordering, read-data interleaving~~ | **Closed in Pre-M6** (FS-PRE6-01..04) | Done |
| D-02 | Full exclusive read/write transport and exclusive monitor | M3 models constraints; active M4 driver rejects exclusive items | M4 extension or a dedicated later work package; M6 EXOKAY coverage marked unreachable until closed |
| D-03 | ~~Narrow/unaligned/`WSTRB` lane-legality checking and `USER` propagation~~ | **Closed in Pre-M6** (FS-PRE6-06, FS-PRE6-07) | Done |
| D-04 | AXI4-Lite, AXI5, ACE/CHI, APB, AHB | Not part of the declared profile | Out of scope unless a future revision adopts them |
| D-05 | Explicit checker assertion that VALID must not wait for READY | **Partly closed in Pre-M6.** A passive checker cannot observe a transmitter that never raises VALID. `AXI_CHK_HS_STALL` reports the observable consequence (pending work, no handshake for N cycles) and the VIP master is shown not to wait for READY (FS-PRE6-09). The dependency itself is not provable from the bus alone. | Residual gap stays documented; a white-box check in the driver of the DUT is out of scope |

> D-02 and the residual part of D-05 are real limitations. They must appear in
> M6–M9 status reports and release notes until they are closed by verified work.

## 10. Current deviations carried forward

| ID | Current state | Impact on M5 | Impact on M6 | Impact on M7 | Closure condition |
| --- | --- | --- | --- | --- | --- |
| D-01 | **Closed in Pre-M6.** Was: single outstanding only | Depth >1 must be rejected/capped; environment must not imply concurrency | Outstanding and read-interleaving coverage bins unreachable | `axi_outstanding_seq` blocked or explicitly renamed/reduced | Implement and verify multi-outstanding + per-ID ordering + read-data interleaving; write data remains ordered (AXI4) |
| D-02 | Exclusive constraints only; driver rejects | No exclusive agent path | EXOKAY bin unreachable; exclusive scoreboard cases excluded | Exclusive sequence cases excluded | Implement and verify exclusive read/write and monitor semantics |
| D-03 | **Closed in Pre-M6.** Was: narrow/unaligned model only; `WSTRB`/USER checks incomplete | No claim of full lane checking | Narrow/unaligned coverage may be partial; USER bins absent | Sequence coverage limited to verified fields | Add full lane-legality and USER propagation checks with tests |
| D-04 | AXI4-Lite/AXI5/ACE/CHI/APB/AHB excluded | No impact; must remain explicit | No impact; must remain explicit | No impact; must remain explicit | Only by a new profile revision and milestone |
| D-05 | **Partly closed in Pre-M6** (`AXI_CHK_HS_STALL`, VIP master proven not to wait). Was: no explicit VALID-waits-for-READY checker ID; normal handshakes are exercised structurally | No claim that the checker proves handshake independence | Checker extension and injected test required before claiming dependency coverage | Regression cannot claim the dependency check | Add an explicit check plus a negative test where a transmitter waits for READY before VALID |

## 11. Entry decisions required at each milestone

Record these before implementation. If a decision is unknown, mark it
`needs-review` and do not start the dependent feature.

| Milestone | Decisions to freeze |
| --- | --- |
| M0 | Toolchain paths, `UVM_HOME`, build directory, source manifest |
| M1 | Verilator/UVM versions, `UVM_NO_DPI` limitations, smoke test name/marker |
| M2 | Common API surface, include order, compatibility workarounds |
| M3 | Address/data/ID/user widths, outstanding depth, burst support, exclusive policy, seed policy |
| M4 | Transport profile, checker check list, reset-abort policy, response-plan schema, M4 deviations |
| M5 | Agent active/passive defaults, config fields, callback signatures, analysis port types, depth policy |
| Pre-M6 | Depth cap, USER widths, slave ordering policies, engine selection (`pipelined` or depth > 1), stall timeout, M6 entry decisions (Section 6.6a) |
| M6 | Memory-model byte semantics, collision policy, required coverage bins, unreachable-bin policy |
| M7 | Seed mechanism, timeout, log/summary format, regression seed list, outstanding-sequence scope |
| M8 | Simulator/UVM versions, commands, compatibility-matrix format, claimed vs unqualified tools |
| M9 | Doc filenames/locations, example scope, archive path, provenance/license review, release-note scope |

## 12. Revision history

| Revision | Date | Milestone | Change | Evidence |
| --- | --- | --- | --- | --- |
| 1.2 | 2026-11-30 | M6 Scoreboard, Coverage & Error Handling | Completes M6 (`FS-M6-01`..`FS-M6-12`), adds memory reference model, memory-backed slave responder, AXI scoreboard, functional coverage model, and M6 tests (`docs/M6_SCOREBOARD.md`, `docs/M6_COVERAGE_REPORT.md`). | `axbuild make regress WAVE=off` on merged `pre-m6`, 19 of 19 PASS; `/tmp/opencode/axivip-logs/m6/` |
| 1.1 | 2026-11-17 | Pre-M6 hardening | Adds Section 6.6a (FS-PRE6-01..12), closes D-01 and D-03, partly closes D-05, records M6 entry decisions, updates the milestone map. | `make regress` in a clean worktree, 13 of 13; `/tmp/opencode/axivip-logs/pre6/regress.log` |
| 1.0 | 2026-11-16 | M0–M4 baseline; M5–M9 forward spec | Initial feature specification derived from `MILESTONES.md`, `docs/AXI4_PROFILE.md`, and Issue L. Records M4 deviations D-01–D-03 and D-05, plus AXI5/AXI4 applicability rules. | `MILESTONES.md`; `docs/AXI4_PROFILE.md`; Issue L extraction; checker source review |

---

## Appendix A — AXI5-only content that must not be cited as AXI4 support

This appendix is a guardrail, not a feature list. It records the major Issue L
areas that are excluded because Issue L is an AXI5/ACE5 document.

| Area | Issue L location | Treatment here |
| --- | --- | --- |
| Credited transport, Resource Planes, shared credits | A2.4, A5.5 | Out of scope (AXI5-only) |
| `BCOMP`, persistence, `BRESP_WIDTH`/`RRESP_WIDTH` extensions | A3.3.1, A3.3.2 | AXI4 uses the 2-bit OKAY/EXOKAY/SLVERR/DECERR subset |
| Atomic transactions (`AWATOP`) | A6.4 | Out of scope |
| CMO/Persist/WriteZero/WriteDeferrable/Prefetch/Stash/DeAllocation | A9 and later | Out of scope |
| MEC, MPAM, MTE, RME/GDI, PAS, ACT, AXI5 `AxDOMAIN`/shareable-domain semantics | A8–A16 | Out of scope; AXI4 has no `AxDOMAIN` signal |
| DVM and snoop channels | A2, B1.3 | Out of scope |
| Read-data chunking | A5.6.2 | Out of scope |
| Unique-ID signaling | A5.2, B3 | Out of scope; generic same-ID ordering still applies |
| Untranslated transactions and MMU flow | A2, B2.4 | Out of scope |
| AXI5-Lite, ACE5-Lite variants | B2.1 | Out of scope |
| QoS accept, busy, parity, trace, loopback, wakeup, coherency connection | B1, B2 | Out of scope |

If a future milestone wants any item in this appendix, it must first add an
explicit profile revision, new feature IDs, new acceptance tests, and a new
compatibility matrix. It cannot be added by reinterpreting an existing AXI4
feature.
