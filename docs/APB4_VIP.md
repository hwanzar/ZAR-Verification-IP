# AMBA APB4 VIP Guide

## Components (`src/amba/apb/`)

| File | Purpose |
| --- | --- |
| `include/amba_apb_pkg.sv` | Package entry point (`amba_apb_pkg`) |
| `include/amba_apb_if_wrapper.sv` | Virtual interface typedefs |
| `include/macro/amba_apb_macros.svh` | Width constants (`AMBA_APB_MAX_*`) |
| `src/amba_apb_configuration.sv` | Port & system configuration (wait-state policy, address map, error region) |
| `src/amba_apb_memory.sv` | Byte-addressed sparse memory model shared by slave & scoreboard |
| `src/amba_apb_transaction.sv` | APB4 sequence item (`addr`, `direction`, `data`, `strb`, `prot`, `resp`, `wait_cycles`, `idle_cycles`) |
| `src/amba_apb_sequencer.sv` | UVM sequencer |
| `src/amba_apb_driver.sv` | Master driver (idle gaps + back-to-back) and reactive memory-backed slave driver |
| `src/amba_apb_monitor.sv` | Passive monitor publishing completed transfers |
| `src/amba_apb_protocol_checker.sv` | Protocol checker with per-rule counters |
| `src/amba_apb_scoreboard.sv` | Golden memory scoreboard checking responses and readback |
| `src/amba_apb_coverage.sv` | Software functional coverage model (22 required bins) |
| `src/amba_apb_agent.sv` | Master & slave agents (`UVM_ACTIVE` / `UVM_PASSIVE`) |
| `src/amba_apb_env.sv` | Top-level environment wiring all components |

## Protocol Checker Rules

| ID | Rule |
| --- | --- |
| `AMBA_APB_CHK_ENABLE_NO_SEL` | `PENABLE` must never be HIGH when `PSEL` is LOW |
| `AMBA_APB_CHK_SETUP_TO_ACCESS` | `SETUP` (`PSEL=1, PENABLE=0`) must transition to `ACCESS` (`PSEL=1, PENABLE=1`) |
| `AMBA_APB_CHK_HOLD_STABLE` | `PADDR`, `PWRITE`, `PPROT`, `PSTRB`, and `PWDATA` (writes) must stay stable until `PREADY=1` |
| `AMBA_APB_CHK_READ_PSTRB` | `PSTRB` must be `0` during read transfers |
| `AMBA_APB_CHK_RESET_CTRL` | `PSEL` and `PENABLE` must stay LOW while `PRESETn` is asserted |

## Coverage Bins (22 Required)

- **Direction** (2): `READ`, `WRITE`
- **Direction x Response** (4): `{READ, WRITE} x {OKAY, SLVERR}`
- **Wait States** (4): `0`, `1`, `2`, `3+` cycles
- **Write `PSTRB` Categories** (4): zero (`0x0`), single-byte, partial multi-byte, full (`0xF`)
- **`PPROT` Bits** (6): bits `[0]`, `[1]`, `[2]` each `{0, 1}`
- **Inter-Transfer Gap** (2): back-to-back (`idle == 0`), idle (`idle > 0`)

## Gated Regression Tests (`tests/apb/`)

1. `amba_apb_smoke_test` — Basic write/readback and clean protocol checks
2. `amba_apb_pstrb_test` — Full, single-byte, multi-byte partial, and zero-strobe writes
3. `amba_apb_wait_state_test` — Zero, fixed (1, 2, 4), and random wait states + back-to-back burst
4. `amba_apb_slverr_test` — Error-region and unmapped `PSLVERR` handling without memory corruption
5. `amba_apb_cov_test` — Hits 22/22 required coverage bins
6. `amba_apb_neg_chk_test` — Negative injection verifying exact checker counts for 4 rule IDs

Run all 6 tests:

```bash
make regress-apb WAVE=off
```
