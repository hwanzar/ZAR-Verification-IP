# Project setup

## Current local setup

This checkout is configured to reuse the tools already installed on this machine:

- Verilator from `PATH` (the current environment reports 5.054).
- Accellera UVM 1800.2-2020.3.1 at `/home/giadang/uvm/1800.2-2020.3.1/src`.

No simulator or UVM sources are copied into this repository. Override `UVM_HOME`
if the UVM tree moves.

## Check the setup

```sh
./setup.sh
```

This checks the simulator and the required UVM source files and prints the
resolved paths. It does not compile the VIP.

## Build and run

The repository's default run compiles the common and AXI packages with the tests:

```sh
make run
```

It runs `amba_axi_m2_m3_test`. The run must produce a UVM summary with zero
errors/fatals. The M1 baseline remains available with
`make run TEST=axivip_uvm_smoke_test`; it must print its pass marker. UVM fatal
reports alone may not cause a nonzero Verilator exit, so the Makefile checks the
report. Build output is under `build/`; `make clean` removes it.

## Waveform dumping

The build supplies `tests/sim_main.cpp` instead of Verilator's generated main
so the dump lifecycle is explicit. `WAVE=auto` (the default) uses FST when lz4
headers are found in the system include path or in `.deps/lz4`, and falls back
to VCD otherwise. `make wave-deps` fetches the `liblz4-dev` package contents
into `.deps/lz4` without root; `.deps/` and `build/` are gitignored. Tracing is
debug-only and does not change VIP protocol behavior.

To select a different test or source list later:

```sh
make run TEST=my_test SV_SOURCES="path/to/pkg.sv path/to/tb_top.sv" TOP=tbench_top
```

Packages must appear before files that import them. `UVM_HOME` may be overridden
on the make command line or in the environment.

## Current project readiness

M2–M3 adds common UVM infrastructure, AXI configuration, the transaction model,
and unit-level tests for utilities, constraints, and analysis connectivity. It
does not implement bus drivers/monitors or claim full AXI protocol verification.

This flow defines `UVM_NO_DPI`, following the existing local Verilator/UVM
example. Verilator's SystemVerilog and UVM feature support differs from
commercial simulators, so interface clocking blocks, assertions, coverage
constructs, or other unsupported features may need portable alternatives or
small simulator-specific build options. A successful M2–M3 run does not
establish that all planned AXI features compile, nor does it qualify VCS/Questa.
The constraint-rejection checks intentionally cause Verilator's runtime
`%Warning-UNSATCONSTR` messages as evidence that illegal randomizations have no
solution; other Verilator runtime warning kinds fail the Makefile run check.
