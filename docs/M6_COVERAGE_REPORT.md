# M6 Package B Coverage and Negative-Test Report

| Field | Value |
| --- | --- |
| Document | `docs/M6_COVERAGE_REPORT.md` |
| Review date | `2026-11-30` |
| Branch | `swarm/axivip/opencode` |
| Scope | `FS-M6-06`, `FS-M6-07`, `FS-M6-08`, `FS-M6-09`, `FS-M6-10`, `FS-M6-11` |
| Toolchain | Verilator 5.054 (`rev v5.054-62-ge4c94116f`), Accellera UVM `1800.2-2020.3.1`, `+define+UVM_NO_DPI` |
| Test configuration | `addr_width=32`, `data_width=64` (max `AxSIZE=3`, 8 bytes/beat), `id_width=4`, `max_outstanding_read=4`, `max_outstanding_write=4` (matrix & error-resp); `pipelined=0`, depth `1` (error-inject) |

## 1. Summary of Coverage Model (`amba_axi_coverage`)

`src/amba/axi/src/amba_axi_coverage.sv` implements `amba_axi_coverage` (`uvm_component`) with four SystemVerilog `covergroup` instances (`cg_txn`, `cg_bp`, `cg_id_order`, `cg_resp`) active on Verilator 5.054 alongside per-bin software hit counters and dynamic `cfg.enable_coverage` gating:

- **Reachable bins hit in `amba_axi_m6_cov_matrix_test`:** `52 / 52` reachable bins (`52` sampled transactions: `27` writes, `25` reads; Phase 1 with `enable_coverage=0` verified `0` sampled transactions and `0.00` SV covergroup scores before Phase 2 enabled collection).
- **Declared unreachable bins:** `8` total (`6` in `Burst_Type x Burst_Size x Alignment` due to AXI4 rules; `2` in `BRESP`/`RRESP` `EXOKAY` due to open deviation `D-02`).
- **SV `get_coverage()` values (`amba_axi_m6_cov_matrix_test`):**
  - `cg_txn.get_coverage()` = `93.75` (`cp_burst` 3/3, `cp_size` 4/4, `cp_align` 2/2, `cx_txn` 18/24)
  - `cg_bp.get_coverage()` = `100.00` (5 channels x 4 delay bins = 20/20)
  - `cg_id_order.get_coverage()` = `100.00` (8/8 ordering/concurrency coverpoints)
  - `cg_resp.get_coverage()` = `83.33` (`cp_dir` 2/2, `cp_code` 3/4, `cx_resp` 6/8)

No numerical closure or blanket compliance claim is made; all counts reflect the reviewed bin set under the declared AXI4 profile (`docs/AXI4_PROFILE.md`).

## 2. Measured Bin Tables (`amba_axi_m6_cov_matrix_test`)

### 2.1 Transaction Coverage: `Burst_Type x Burst_Size x Alignment` (`FS-M6-06`)

| Burst Type | Burst Size | Alignment | Hits | Status / Rationale |
| --- | --- | --- | ---: | --- |
| `FIXED` | `1B` (`3'd0`) | `unaligned` | 0 | `[UNREACHABLE]` — every byte address is 1-byte aligned |
| `FIXED` | `1B` (`3'd0`) | `aligned` | 1 | `REACHABLE` |
| `FIXED` | `2B` (`3'd1`) | `unaligned` | 1 | `REACHABLE` |
| `FIXED` | `2B` (`3'd1`) | `aligned` | 1 | `REACHABLE` |
| `FIXED` | `4B` (`3'd2`) | `unaligned` | 1 | `REACHABLE` |
| `FIXED` | `4B` (`3'd2`) | `aligned` | 1 | `REACHABLE` |
| `FIXED` | `8B` (`3'd3`) | `unaligned` | 1 | `REACHABLE` |
| `FIXED` | `8B` (`3'd3`) | `aligned` | 1 | `REACHABLE` |
| `INCR` | `1B` (`3'd0`) | `unaligned` | 0 | `[UNREACHABLE]` — every byte address is 1-byte aligned |
| `INCR` | `1B` (`3'd0`) | `aligned` | 1 | `REACHABLE` |
| `INCR` | `2B` (`3'd1`) | `unaligned` | 1 | `REACHABLE` |
| `INCR` | `2B` (`3'd1`) | `aligned` | 1 | `REACHABLE` |
| `INCR` | `4B` (`3'd2`) | `unaligned` | 1 | `REACHABLE` |
| `INCR` | `4B` (`3'd2`) | `aligned` | 23 | `REACHABLE` |
| `INCR` | `8B` (`3'd3`) | `unaligned` | 1 | `REACHABLE` |
| `INCR` | `8B` (`3'd3`) | `aligned` | 13 | `REACHABLE` |
| `WRAP` | `1B` (`3'd0`) | `unaligned` | 0 | `[UNREACHABLE]` — 1-byte transfers cannot be unaligned |
| `WRAP` | `1B` (`3'd0`) | `aligned` | 1 | `REACHABLE` |
| `WRAP` | `2B` (`3'd1`) | `unaligned` | 0 | `[UNREACHABLE]` — AXI4 A3.4.1 requires WRAP start address alignment |
| `WRAP` | `2B` (`3'd1`) | `aligned` | 1 | `REACHABLE` |
| `WRAP` | `4B` (`3'd2`) | `unaligned` | 0 | `[UNREACHABLE]` — AXI4 A3.4.1 requires WRAP start address alignment |
| `WRAP` | `4B` (`3'd2`) | `aligned` | 1 | `REACHABLE` |
| `WRAP` | `8B` (`3'd3`) | `unaligned` | 0 | `[UNREACHABLE]` — AXI4 A3.4.1 requires WRAP start address alignment |
| `WRAP` | `8B` (`3'd3`) | `aligned` | 1 | `REACHABLE` |

### 2.2 Backpressure Coverage: `Channel x READY Delay` (`FS-M6-07`)

| Channel | `delay=0` | `delay=1` | `delay=2` | `delay>2` |
| --- | ---: | ---: | ---: | ---: |
| `AW` | 23 | 2 | 1 | 1 |
| `W` | 40 | 2 | 2 | 2 |
| `AR` | 22 | 1 | 1 | 1 |
| `B` | 24 | 1 | 1 | 1 |
| `R` | 44 | 1 | 1 | 1 |

### 2.3 ID, Ordering, and Concurrency Coverage (`FS-M6-08`)

| Bin | Hits | Notes |
| --- | ---: | --- |
| `same_id` | 4 | Same-ID request accepted while prior/active same-direction ID exists |
| `diff_id` | 37 | Different-ID request accepted in same direction |
| `depth_1` | 35 | Outstanding queue size equals `1` at acceptance |
| `depth_multi` | 13 | Outstanding queue size `>= 2` at acceptance (enabled by Pre-M6 D-01 closure) |
| `rw_overlap` | 11 | Opposite direction queue non-empty at `AW`/`AR` acceptance |
| `b_reord` | 2 | Out-of-order `B` response across IDs (`AMBA_AXI_SLV_ORDER_REVERSE`) |
| `r_reord` | 2 | Out-of-order `R` completion across IDs (`AMBA_AXI_SLV_ORDER_REVERSE`) |
| `r_interleave` | 6 | Beat-level `R` data interleaving across IDs before `RLAST` (`AMBA_AXI_SLV_ORDER_INTERLEAVE`) |

### 2.4 Response Coverage (`FS-M6-09`)

| Channel | `OKAY` | `EXOKAY` | `SLVERR` | `DECERR` |
| --- | ---: | ---: | ---: | ---: |
| `BRESP` (matrix) | 23 | 0 (`[UNREACHABLE D-02]`) | 2 | 2 |
| `RRESP` (matrix) | 39 | 0 (`[UNREACHABLE D-02]`) | 4 | 4 |
| `BRESP` (`err_resp`) | 1 | 0 (`[UNREACHABLE D-02]`) | 1 | 1 |
| `RRESP` (`err_resp`) | 5 | 0 (`[UNREACHABLE D-02]`) | 5 | 5 |

`EXOKAY` remains unreachable while exclusive read/write transport (`D-02`) is deferred.

## 3. Error-Response & Negative Tests (`FS-M6-09`, `FS-M6-10`)

- **`amba_axi_m6_err_resp_test`** (`[M6_ERR_RESP]`): Exercises `OKAY`, `SLVERR`, and `DECERR` on `BRESP` and `RRESP`, including multi-beat reads with mixed per-beat responses in both `INORDER` and `INTERLEAVE` slave policies. Verifies master `response.resp[]`, `master_fifo` and `slave_fifo` monitor views, coverage response counts, `chk.violation_count == 0`, empty `plan_q`, and empty FIFOs.
- **`amba_axi_m6_err_inject_test`** (`[M6_ERR_INJECT]`):
  1. Master driver rejection (`AXI_DRV_REQ`, count `4`): 4 KiB crossing `INCR`, invalid 3-beat `WRAP`, unaligned `WRAP`, and reserved `2'b11` burst each fail `is_transaction_valid()` and return `response.aborted == 1` with zero simulator crash/fatal.
  2. Independent checker bus injection (`chk.violation_count` delta `8`): 6 bus transactions injected on `vif` trigger `AXI_CHK_AW_4KB` (`1`), `AXI_CHK_AR_4KB` (`1`), `AXI_CHK_AWBURST` (`1`), `AXI_CHK_ARBURST` (`1`), `AXI_CHK_AWLEN` (`2`, 3-beat WRAP + `2'b11` burst), and `AXI_CHK_ARLEN` (`2`, 3-beat WRAP + `2'b11` burst).
  3. Post-injection recovery: legal write + read pair via drivers completes cleanly with `!aborted`, matching monitor views, and zero additional checker violations.

## 4. Verification Commands, Gates, and Mutation Evidence

All heavy commands were serialized via `axbuild`. Logs are archived under `/tmp/opencode/axivip-logs/m6-opencode/`.

| Check | Command | Exit | Key Observed Markers / Outcome | Log Path |
| --- | --- | ---: | --- | --- |
| Lint check | `axbuild make build VERILATOR_FLAGS=--lint-only BUILD_DIR=$PWD/build/obj_lint` | 0 | 0 `%Warning-`, 0 errors | `lint_final.log` |
| Full regression (16/16) | `axbuild make clean && axbuild make regress WAVE=off` | 0 | `REGRESSION: PASS` (`16` tests incl. 3 new `amba_axi_m6_*`) | `regress.log` |
| M3 UNSATCONSTR gate | `axbuild make run TEST=amba_axi_m2_m3_test WAVE=off` | 0 | `[M2_M3]`, exactly `12` `%Warning-UNSATCONSTR:` | `m2_m3.log` |
| Coverage matrix (no wave) | `axbuild make run TEST=amba_axi_m6_cov_matrix_test WAVE=off` | 0 | `[M6_COV_MATRIX]`, `[AXI_COV_REPORT]` (`52/52` reachable), `UVM_ERROR : 0`, `UVM_FATAL : 0` | `cov_matrix.log` |
| Coverage matrix (wave) | `axbuild make run TEST=amba_axi_m6_cov_matrix_test` | 0 | `[M6_COV_MATRIX]`, waveform `build/dump.vcd` (`28304` bytes) | `cov_matrix_wave.log` |
| Error response test | `axbuild make run TEST=amba_axi_m6_err_resp_test WAVE=off` | 0 | `[M6_ERR_RESP]`, `UVM_ERROR : 0`, `UVM_FATAL : 0` | `err_resp.log` |
| Error inject test | `axbuild make run TEST=amba_axi_m6_err_inject_test WAVE=off` | 0 | `[M6_ERR_INJECT]` (`drv_reject=4 chk_delta=8`), `UVM_ERROR : 0`, `UVM_FATAL : 0` | `err_inject.log` |
| Mutation 1 (broken `enable_coverage` gate) | `axbuild make run TEST=amba_axi_m6_cov_matrix_test WAVE=off` (reverted) | 2 | `UVM_ERROR : 6` (`PRE6_CHECK` caught disabled sampling leak) | `mut1_enable_cov.log` |
| Mutation 2 (broken `AXI_CHK_AW_4KB`) | `axbuild make run TEST=amba_axi_m6_err_inject_test WAVE=off` (reverted) | 2 | `UVM_ERROR : 4` (`PRE6_CHECK` caught missing 4 KiB violations) | `mut2_4kb_chk.log` |
