# AXI VIP command guide

```bash
cd /home/giadang/projects/alterdv-project/axivip
```

```bash
./setup.sh
```

```bash
make clean
```

```bash
make check-sources
```

```bash
make build
```

```bash
make run TEST=axivip_uvm_smoke_test
```

```bash
make run TEST=amba_axi_m2_m3_test
```

```bash
make run-m4
```

```bash
make run TEST=amba_axi_m4_loopback_test
```

```bash
make build VERILATOR_FLAGS=--lint-only
```

```bash
grep -E '^UVM_(ERROR|FATAL) *: *[1-9]' build/run.log
```

```bash
grep -E '^%Warning-' build/run.log
```

```bash
tail -n 40 build/run.log
```

```bash
tail -n 40 build/m4-run.log
```

```bash
tail -n 40 build/m3-run.log
```

```bash
tail -n 40 build/smoke-run.log
```

```bash
make clean && make run TEST=axivip_uvm_smoke_test
```

```bash
make clean && make run TEST=amba_axi_m2_m3_test
```

```bash
make clean && make run-m4
```

# Waveform dumping

Every `make run` builds with tracing enabled and writes `build/dump.fst`
(FST) or `build/dump.vcd` (VCD) and the run checks that the file is
non-empty. `build/` is gitignored.

```bash
# Default: FST when lz4 headers are available, VCD otherwise.
make run

# Force a format, or disable tracing completely.
make run WAVE=vcd
make run WAVE=fst
make run WAVE=off

# Fetch liblz4 headers + static lib into .deps/lz4 (no root required).
# Only needed when the system lacks /usr/include/lz4.h.
make wave-deps

# Run a test (smoke by default) and open the dump in Surfer.
make wave
make wave WAVE_TEST=amba_axi_m4_loopback_test

# Open an existing dump.
surfer build/dump.fst

# Headless load check (also works without a display).
surver build/dump.fst --bind-address 127.0.0.1 --port 58432
```

# Multi-agent workflow

OpenCode starts in `axivip/orchestrator`, which routes a change through
`axivip/plan` → `axivip/build` → `axivip/review` and adds `axivip/debug` when a
step fails. `axivip/build` is the only agent allowed to edit the tree.

```bash
# Verify the agents are loaded.
opencode debug agents

# Run one role directly.
opencode run --agent axivip/review "verify the current tree against the baseline"
opencode run --agent axivip/plan "how does the monitor handle W before AW?"
```

See `docs/MULTIAGENT.md` for roles, permission boundaries, model pinning and
limits; `AGENTS.md` holds the shared project rules.
