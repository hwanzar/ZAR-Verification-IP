# ZAR-Verification-IP

Multi-protocol SystemVerilog/UVM Verification IP (VIP) library verified with **Verilator 5.055+** and **Accellera UVM 1800.2-2020.3.1**.

## Repository Layout

```text
ZAR-Verification-IP/
├── include/
│   ├── amba_axi_if.sv          # AMBA AXI4 SystemVerilog interface
│   └── amba_apb_if.sv          # AMBA APB4 SystemVerilog interface
├── src/
│   ├── common/                 # Shared DV base classes, macros, and utilities (dv_common_pkg)
│   ├── amba/
│   │   ├── axi/                # AXI4 VIP        (done)
│   │   ├── apb/                # APB4 VIP        (done)
│   │   ├── ahb/                # AHB-Lite/AHB5   (planned, see PLAN.md)
│   │   ├── axil/               # AXI4-Lite       (planned)
│   │   └── axis/               # AXI4-Stream     (planned)
│   ├── bus/wishbone/           # Wishbone B4     (planned)
│   ├── peripheral/
│   │   ├── uart/               # UART            (planned)
│   │   ├── spi/                # SPI / QSPI      (planned)
│   │   └── i2c/                # I2C             (planned)
│   ├── automotive/can/         # CAN 2.0 / CAN-FD (planned)
│   └── video/dvp/              # DVP camera port (planned)
├── tests/
│   ├── *.sv, sim_main.cpp      # AXI4 UVM testbench and 19 gated tests
│   ├── apb/                    # APB4 UVM testbench and 6 gated tests
│   └── <proto>/                # One folder per planned VIP
├── docs/                       # Architecture specs, profiles, and verification reports
├── Makefile                    # Unified build / run / regression targets for AXI4 and APB4
└── setup.sh                    # Toolchain discovery helper
```

## Available VIPs

### 1. AMBA AXI4 VIP (`src/amba/axi/`)
- Pipelined master and memory-backed reactive slave agents (active & passive modes)
- Multiple outstanding transactions, W-before-AW, out-of-order responses across IDs, R interleaving
- Protocol checker, scoreboard with sparse memory model, error-response & negative injection tests
- Software functional coverage model (Verilator-compatible)
- See `docs/AXI4_PROFILE.md`, `docs/FEATURE_SPECS.md`, `docs/M6_SCOREBOARD.md`, and `docs/M6_COVERAGE_REPORT.md`

### 2. AMBA APB4 VIP (`src/amba/apb/`)
- Master driver with optional idle cycles and true zero-idle back-to-back transfers
- Memory-backed reactive slave supporting:
  - `PSTRB` byte-lane partial/zero-strobe writes
  - `PPROT` propagation and coverage
  - `PREADY` wait-state modes (`ZERO`, `FIXED`, `RANDOM`)
  - `PSLVERR` generation for error and unmapped address regions (without corrupting memory)
- Passive monitor, golden reference memory scoreboard, software functional coverage (22 required bins), and protocol checker (`AMBA_APB_CHK_*`)
- See `docs/APB4_VIP.md`

### 3. Planned VIPs
AHB-Lite/AHB5, AXI4-Lite, AXI4-Stream, Wishbone B4, UART, SPI/QSPI, I2C, CAN/CAN-FD, and DVP each have a folder skeleton and a detailed `PLAN.md`. See [`docs/ROADMAP.md`](docs/ROADMAP.md) for order, shared conventions, and the definition of done.

## Quick Start

Requires **Verilator 5.054+** (with `--timing`) and **UVM 1800.2-2020.3.1** (`UVM_HOME` defaults to `/home/giadang/uvm/1800.2-2020.3.1/src`).

```bash
# Show all targets
make help

# Build and run APB4 VIP regression (6 tests)
make regress-apb WAVE=off

# Run a single APB4 test with waveform dump
make run-apb APB_TEST=amba_apb_pstrb_test WAVE=vcd

# Build and run AXI4 VIP regression (19 tests)
make regress WAVE=off

# Run both AXI4 and APB4 regressions
make regress-all WAVE=off

# Clean all build artifacts
make clean
```

## Notes
- ARM AMBA specification PDFs are **not** distributed in this repository.
- Waveform tracing supports `WAVE=auto|fst|vcd|off` (run `make wave-deps` to fetch `liblz4-dev` locally without root for FST support).
