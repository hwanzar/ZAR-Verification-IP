SHELL := /usr/bin/env bash
PROJECT_ROOT := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
UVM_HOME ?= /home/giadang/uvm/1800.2-2020.3.1/src
TOP ?= tbench_top
TEST ?= amba_axi_m2_m3_test
JOBS ?= 6
BUILD_DIR ?= $(PROJECT_ROOT)/build/obj_dir

# Waveform dumping. WAVE=auto selects FST when lz4 headers are available,
# otherwise VCD. Set WAVE=off to build without tracing, or WAVE=fst/vcd to
# force a format. Tracing is a debug feature only; it does not change VIP
# protocol behaviour.
SIM_MAIN ?= $(PROJECT_ROOT)/tests/sim_main.cpp
WAVE ?= auto
LZ4_PREFIX ?= $(PROJECT_ROOT)/.deps/lz4

SYS_LZ4_H := $(firstword $(wildcard /usr/include/lz4.h /usr/local/include/lz4.h))
LOCAL_LZ4_H := $(wildcard $(LZ4_PREFIX)/include/lz4.h)
LOCAL_LZ4_A := $(wildcard $(LZ4_PREFIX)/lib/liblz4.a)
HAVE_LZ4 := $(if $(or $(SYS_LZ4_H),$(LOCAL_LZ4_H)),1,0)
WAVE_MODE := $(if $(filter auto,$(WAVE)),$(if $(filter 1,$(HAVE_LZ4)),fst,vcd),$(WAVE))

ifeq ($(WAVE_MODE),fst)
  WAVE_EXT := fst
  WAVE_FLAGS := --trace-fst
  WAVE_CFLAGS := -DAXIVIP_WAVE_FST
  ifneq ($(LOCAL_LZ4_H),)
    WAVE_CFLAGS += -I$(LZ4_PREFIX)/include
    WAVE_LDFLAGS := $(if $(LOCAL_LZ4_A),-L$(LZ4_PREFIX)/lib,)
  endif
else ifeq ($(WAVE_MODE),vcd)
  WAVE_EXT := vcd
  WAVE_FLAGS := --trace
  WAVE_CFLAGS := -DAXIVIP_WAVE_VCD
  WAVE_LDFLAGS :=
else
  WAVE_EXT := none
  WAVE_FLAGS :=
  WAVE_CFLAGS :=
  WAVE_LDFLAGS :=
endif

WAVE_FILE := $(PROJECT_ROOT)/build/dump.$(WAVE_EXT)
WAVE_TEST ?= axivip_uvm_smoke_test
SURFER ?= surfer

# Keep packages before their consumers in this ordered source list.
SV_SOURCES ?= $(PROJECT_ROOT)/include/amba_axi_if.sv \
	$(PROJECT_ROOT)/src/common/dv_common_pkg.sv \
	$(PROJECT_ROOT)/src/amba/axi/include/amba_axi_pkg.sv \
	$(PROJECT_ROOT)/tests/uvm_smoke_pkg.sv \
	$(PROJECT_ROOT)/tests/test_lib.sv \
	$(PROJECT_ROOT)/tests/tbench_top.sv
PROJECT_INCDIRS := $(PROJECT_ROOT)/include \
	$(PROJECT_ROOT)/src/common \
	$(PROJECT_ROOT)/src/common/base \
	$(PROJECT_ROOT)/src/common/macro \
	$(PROJECT_ROOT)/src/common/utils \
	$(PROJECT_ROOT)/src/amba/axi/include \
	$(PROJECT_ROOT)/src/amba/axi/include/macro \
	$(PROJECT_ROOT)/src/amba/axi/src \
	$(PROJECT_ROOT)/tests
UVM_DEFINES ?= +define+UVM_NO_DPI
VERILATOR_FLAGS ?= --cc --exe --build --timing

.PHONY: help setup check-sources build run run-m4 run-m5 regress build-apb run-apb exec-apb regress-apb regress-all wave wave-deps clean
help:
	@echo 'AXI4 targets: setup, check-sources, build, run, run-m4, run-m5, regress'
	@echo 'APB4 targets: build-apb, run-apb (APB_TEST=...), regress-apb'
	@echo 'All VIPs:     regress-all'
	@echo 'Utilities:    wave, wave-deps, clean'
	@echo 'Override SV_SOURCES with ordered package/interface/testbench source files.'
	@echo 'Waveforms: WAVE=auto|fst|vcd|off (default auto), WAVE_FILE overrides the dump path.'
	@echo 'wave:	run $(WAVE_TEST) and open the dump in Surfer.'
	@echo 'wave-deps: fetch liblz4 headers/static lib into .deps/lz4 for FST support (no root).'

setup:
	@./setup.sh

check-sources: setup
	@test -n "$(strip $(SV_SOURCES))" || { echo 'ERROR: SV_SOURCES is empty; add project SystemVerilog files first.' >&2; exit 2; }
	@for f in $(SV_SOURCES); do test -f "$$f" || { echo "ERROR: missing source: $$f" >&2; exit 2; }; done

build: check-sources
	@mkdir -p "$(BUILD_DIR)"
	@echo "Waveform mode: $(WAVE_MODE)$(if $(filter none,$(WAVE_EXT)), (disabled), (file: $(WAVE_FILE)))"
	CCACHE_DISABLE=1 verilator $(VERILATOR_FLAGS) $(WAVE_FLAGS) -j $(JOBS) --top-module $(TOP) --Mdir "$(BUILD_DIR)" \
	  +incdir+$(UVM_HOME) $(UVM_DEFINES) $(addprefix +incdir+,$(PROJECT_INCDIRS)) \
	  $(if $(WAVE_CFLAGS),-CFLAGS "$(WAVE_CFLAGS)",) \
	  $(if $(WAVE_LDFLAGS),-LDFLAGS "$(WAVE_LDFLAGS)",) \
	  $(UVM_HOME)/uvm_pkg.sv $(SV_SOURCES) $(SIM_MAIN)

run: build
	@mkdir -p "$(PROJECT_ROOT)/build"
	@set -o pipefail; AXIVIP_WAVE_FILE="$(WAVE_FILE)" "$(BUILD_DIR)/V$(TOP)" +UVM_TESTNAME=$(TEST) 2>&1 | tee "$(PROJECT_ROOT)/build/run.log"
	@grep -q '^--- UVM Report Summary ---$$' "$(PROJECT_ROOT)/build/run.log" || { echo 'ERROR: UVM report summary missing; inspect build/run.log' >&2; exit 1; }
	@if grep -Eq '^UVM_(ERROR|FATAL) *: *[1-9]' "$(PROJECT_ROOT)/build/run.log"; then echo 'ERROR: UVM reported errors/fatals; inspect build/run.log' >&2; exit 1; fi
	@if grep -E '^%Warning-' "$(PROJECT_ROOT)/build/run.log" | grep -v '^%Warning-UNSATCONSTR:'; then echo 'ERROR: unexpected Verilator runtime warning; inspect build/run.log' >&2; exit 1; fi
	@if [[ "$(TEST)" == "amba_axi_m2_m3_test" ]]; then \
	  count=$$(grep -c '^%Warning-UNSATCONSTR:' "$(PROJECT_ROOT)/build/run.log" || true); \
	  [[ "$$count" -eq 12 ]] || { echo "ERROR: expected exactly 12 diagnostics from the 3 deliberate M3 constraint rejections, saw $$count" >&2; exit 1; }; \
	  if grep '^%Warning-UNSATCONSTR:' "$(PROJECT_ROOT)/build/run.log" | grep -Ev -f "$(PROJECT_ROOT)/tests/m3_unsat_allowed.txt"; then \
	    echo 'ERROR: UNSATCONSTR diagnostic came from outside the M3 negative tests' >&2; exit 1; \
	  fi; \
	else \
	  ! grep -q '^%Warning-UNSATCONSTR:' "$(PROJECT_ROOT)/build/run.log" || { echo 'ERROR: unexpected UNSATCONSTR diagnostic' >&2; exit 1; }; \
	fi
	@if [[ "$(TEST)" == "axivip_uvm_smoke_test" ]] && ! grep -q '^AXIVIP_UVM_SMOKE_PASS$$' "$(PROJECT_ROOT)/build/run.log"; then echo 'ERROR: smoke pass marker missing; inspect build/run.log' >&2; exit 1; fi
	@if [[ "$(TEST)" == "amba_axi_m4_loopback_test" ]]; then \
	  grep -q '\[M4_LOOPBACK\]' "$(PROJECT_ROOT)/build/run.log" || { echo 'ERROR: M4 loopback completion marker missing' >&2; exit 1; }; \
	  grep -q '\[M4_INJECT\]' "$(PROJECT_ROOT)/build/run.log" || { echo 'ERROR: injected checker violation was not observed' >&2; exit 1; }; \
	fi
	@if [[ "$(TEST)" == "amba_axi_m5_env_active_test" ]]; then \
	  grep -q '\[M5_ACTIVE\]' "$(PROJECT_ROOT)/build/run.log" || { echo 'ERROR: M5 active completion marker missing' >&2; exit 1; }; \
	  grep -q '\[M5_CB\]' "$(PROJECT_ROOT)/build/run.log" || { echo 'ERROR: M5 callback marker missing' >&2; exit 1; }; \
	  if grep -q 'BDCLD\|BDCHLD' "$(PROJECT_ROOT)/build/run.log"; then echo 'ERROR: UVM build/connect error during M5 active elaboration' >&2; exit 1; fi; \
	  if grep -q 'Connection Error' "$(PROJECT_ROOT)/build/run.log"; then echo 'ERROR: unresolved UVM connection during M5 active test' >&2; exit 1; fi; \
	fi
	@if [[ "$(TEST)" == "amba_axi_m5_reconfig_test" ]]; then \
	  grep -q '\[M5_RECONFIG\]' "$(PROJECT_ROOT)/build/run.log" || { echo 'ERROR: M5 reconfig marker missing' >&2; exit 1; }; \
	  grep -q '\[M5_DRVCB\]' "$(PROJECT_ROOT)/build/run.log" || { echo 'ERROR: M5 driver callback marker missing' >&2; exit 1; }; \
	  grep -q '\[M5_LIMITS\]' "$(PROJECT_ROOT)/build/run.log" || { echo 'ERROR: M5 limits marker missing' >&2; exit 1; }; \
	  grep -q '\[M5_SLVCFG\]' "$(PROJECT_ROOT)/build/run.log" || { echo 'ERROR: M5 slave reconfig marker missing' >&2; exit 1; }; \
	  if grep -q 'BDCLD\|BDCHLD' "$(PROJECT_ROOT)/build/run.log"; then echo 'ERROR: UVM build/connect error during M5 reconfig elaboration' >&2; exit 1; fi; \
	  if grep -q 'Connection Error' "$(PROJECT_ROOT)/build/run.log"; then echo 'ERROR: unresolved UVM connection during M5 reconfig test' >&2; exit 1; fi; \
	fi
	@if [[ "$(TEST)" == "amba_axi_m5_env_passive_test" ]]; then \
	  grep -q '\[M5_PASSIVE\]' "$(PROJECT_ROOT)/build/run.log" || { echo 'ERROR: M5 passive completion marker missing' >&2; exit 1; }; \
	  if grep -q 'BDCLD\|BDCHLD' "$(PROJECT_ROOT)/build/run.log"; then echo 'ERROR: UVM build/connect error during M5 passive elaboration' >&2; exit 1; fi; \
	  if grep -q 'Connection Error' "$(PROJECT_ROOT)/build/run.log"; then echo 'ERROR: unresolved UVM connection during M5 passive test' >&2; exit 1; fi; \
	fi
	@test -f "$(PROJECT_ROOT)/tests/markers.txt" || { echo 'ERROR: tests/markers.txt is missing; the marker gate cannot run' >&2; exit 1; }
	@for m in $$(awk -v t="$(TEST)" '$$1==t {for (i=2;i<=NF;i++) if ($$i != "-") print $$i}' "$(PROJECT_ROOT)/tests/markers.txt"); do \
	  grep -q "\[$$m\]" "$(PROJECT_ROOT)/build/run.log" || { echo "ERROR: required marker [$$m] missing for $(TEST)" >&2; exit 1; }; \
	done
	@if [[ "$(WAVE_EXT)" != "none" ]]; then \
	  test -s "$(WAVE_FILE)" || { echo "ERROR: waveform file missing or empty: $(WAVE_FILE)" >&2; exit 1; }; \
	  echo "Waveform: $(WAVE_FILE) ($$(stat -c %s "$(WAVE_FILE)") bytes, $(WAVE_EXT))"; \
	fi

run-m4:
	$(MAKE) run TEST=amba_axi_m4_loopback_test

run-m5:
	$(MAKE) run TEST=amba_axi_m5_env_active_test
	$(MAKE) run TEST=amba_axi_m5_env_passive_test
	$(MAKE) run TEST=amba_axi_m5_reconfig_test

# Full regression: every gated test, one summary line each, non-zero exit if
# any test fails. Logs are kept under build/regress/ (wiped by `make clean`).
REGRESS_TESTS ?= axivip_uvm_smoke_test amba_axi_m2_m3_test amba_axi_m4_loopback_test \
	amba_axi_m5_env_active_test amba_axi_m5_env_passive_test amba_axi_m5_reconfig_test \
	amba_axi_pre6_bus_test amba_axi_pre6_wfirst_test amba_axi_pre6_ready_on_valid_test \
	amba_axi_pre6_user_test amba_axi_pre6_user_seq_test amba_axi_pre6_outstanding_test \
	amba_axi_pre6_env_test amba_axi_m6_sb_mem_test amba_axi_m6_sb_collision_test \
	amba_axi_m6_sb_mismatch_test amba_axi_m6_cov_matrix_test amba_axi_m6_err_resp_test \
	amba_axi_m6_err_inject_test
regress:
	@for t in $(REGRESS_TESTS); do \
	  grep -Eq "^$$t([[:space:]]|$$)" "$(PROJECT_ROOT)/tests/markers.txt" || { echo "ERROR: $$t has no line in tests/markers.txt (use '-' when it needs no extra marker)" >&2; exit 1; }; \
	done
	@mkdir -p "$(PROJECT_ROOT)/build/regress"; fail=0; : > "$(PROJECT_ROOT)/build/regress/summary.txt"; \
	for t in $(REGRESS_TESTS); do \
	  if $(MAKE) --no-print-directory run TEST=$$t > "$(PROJECT_ROOT)/build/regress/$$t.log" 2>&1; then \
	    echo "PASS $$t" | tee -a "$(PROJECT_ROOT)/build/regress/summary.txt"; \
	  else \
	    echo "FAIL $$t (see build/regress/$$t.log)" | tee -a "$(PROJECT_ROOT)/build/regress/summary.txt"; fail=1; \
	  fi; \
	done; \
	if [[ $$fail -ne 0 ]]; then echo 'REGRESSION: FAIL'; exit 1; else echo 'REGRESSION: PASS'; fi

# Run a test (smoke by default) and open the resulting dump in Surfer.
# Surfer needs a graphical session; on headless hosts use `make run` and
# inspect the dump with `surfer server --file build/dump.fst`.
wave:
	$(MAKE) run TEST=$(WAVE_TEST)
	@echo "Opening $(WAVE_FILE) with $(SURFER)"
	@$(SURFER) "$(WAVE_FILE)"

# Install the lz4 headers/static library used by Verilator FST tracing
# without requiring root. This is a debug-only build dependency.
wave-deps:
	@mkdir -p "$(LZ4_PREFIX)/include" "$(LZ4_PREFIX)/lib" "$(PROJECT_ROOT)/build/wave-deps"
	cd "$(PROJECT_ROOT)/build/wave-deps" && apt-get download liblz4-dev
	dpkg-deb -x "$$(ls "$(PROJECT_ROOT)"/build/wave-deps/liblz4-dev_*.deb | head -1)" "$(PROJECT_ROOT)/build/wave-deps/root"
	cp "$(PROJECT_ROOT)"/build/wave-deps/root/usr/include/lz4*.h "$(LZ4_PREFIX)/include/"
	cp "$$(find "$(PROJECT_ROOT)/build/wave-deps/root/usr/lib" -name liblz4.a | head -1)" "$(LZ4_PREFIX)/lib/"
	@echo "lz4 headers and static library installed under $(LZ4_PREFIX)"

# ----------------------------------------------------------------------
# APB4 VIP build / run / regression targets
# ----------------------------------------------------------------------
APB_TOP ?= amba_apb_tb_top
APB_TEST ?= amba_apb_smoke_test
APB_BUILD_DIR ?= $(PROJECT_ROOT)/build/apb/obj_dir
APB_SIM_MAIN ?= $(PROJECT_ROOT)/tests/apb/amba_apb_sim_main.cpp
APB_WAVE_FILE ?= $(PROJECT_ROOT)/build/apb/dump.$(WAVE_EXT)
APB_WAVE_CFLAGS := $(if $(filter fst,$(WAVE_MODE)),-DZARVIP_WAVE_FST $(if $(LOCAL_LZ4_H),-I$(LZ4_PREFIX)/include,),$(if $(filter vcd,$(WAVE_MODE)),-DZARVIP_WAVE_VCD,))
APB_SV_SOURCES ?= $(PROJECT_ROOT)/include/amba_apb_if.sv \
	$(PROJECT_ROOT)/src/common/dv_common_pkg.sv \
	$(PROJECT_ROOT)/src/amba/apb/include/amba_apb_pkg.sv \
	$(PROJECT_ROOT)/tests/apb/amba_apb_test_lib.sv \
	$(PROJECT_ROOT)/tests/apb/amba_apb_tb_top.sv
APB_INCDIRS := $(PROJECT_ROOT)/include \
	$(PROJECT_ROOT)/src/common \
	$(PROJECT_ROOT)/src/common/base \
	$(PROJECT_ROOT)/src/common/macro \
	$(PROJECT_ROOT)/src/common/utils \
	$(PROJECT_ROOT)/src/amba/apb/include \
	$(PROJECT_ROOT)/src/amba/apb/include/macro \
	$(PROJECT_ROOT)/src/amba/apb/src \
	$(PROJECT_ROOT)/tests/apb
APB_REGRESS_TESTS ?= amba_apb_smoke_test amba_apb_pstrb_test amba_apb_wait_state_test \
	amba_apb_slverr_test amba_apb_cov_test amba_apb_neg_chk_test

build-apb: setup
	@mkdir -p "$(APB_BUILD_DIR)"
	@echo "APB4 waveform mode: $(WAVE_MODE)$(if $(filter none,$(WAVE_EXT)), (disabled), (file: $(APB_WAVE_FILE)))"
	CCACHE_DISABLE=1 verilator $(VERILATOR_FLAGS) $(WAVE_FLAGS) -j $(JOBS) --top-module $(APB_TOP) --Mdir "$(APB_BUILD_DIR)" \
	  +incdir+$(UVM_HOME) $(UVM_DEFINES) $(addprefix +incdir+,$(APB_INCDIRS)) \
	  $(if $(APB_WAVE_CFLAGS),-CFLAGS "$(APB_WAVE_CFLAGS)",) \
	  $(if $(WAVE_LDFLAGS),-LDFLAGS "$(WAVE_LDFLAGS)",) \
	  $(UVM_HOME)/uvm_pkg.sv $(APB_SV_SOURCES) $(APB_SIM_MAIN)

run-apb: build-apb
	@$(MAKE) --no-print-directory exec-apb APB_TEST=$(APB_TEST)

exec-apb:
	@mkdir -p "$(PROJECT_ROOT)/build/apb"
	@set -o pipefail; ZARVIP_WAVE_FILE="$(APB_WAVE_FILE)" "$(APB_BUILD_DIR)/V$(APB_TOP)" +UVM_TESTNAME=$(APB_TEST) 2>&1 | tee "$(PROJECT_ROOT)/build/apb/run.log"
	@grep -q '^--- UVM Report Summary ---$$' "$(PROJECT_ROOT)/build/apb/run.log" || { echo 'ERROR: UVM report summary missing; inspect build/apb/run.log' >&2; exit 1; }
	@if grep -Eq '^UVM_(ERROR|FATAL) *: *[1-9]' "$(PROJECT_ROOT)/build/apb/run.log"; then echo 'ERROR: UVM reported errors/fatals; inspect build/apb/run.log' >&2; exit 1; fi
	@if grep -E '^%Warning-' "$(PROJECT_ROOT)/build/apb/run.log"; then echo 'ERROR: unexpected Verilator runtime warning; inspect build/apb/run.log' >&2; exit 1; fi
	@test -f "$(PROJECT_ROOT)/tests/apb/markers.txt" || { echo 'ERROR: tests/apb/markers.txt missing' >&2; exit 1; }
	@for m in $$(awk -v t="$(APB_TEST)" '$$1==t {for (i=2;i<=NF;i++) if ($$i != "-") print $$i}' "$(PROJECT_ROOT)/tests/apb/markers.txt"); do \
	  grep -qF "$$m" "$(PROJECT_ROOT)/build/apb/run.log" || { echo "ERROR: required marker $$m missing for $(APB_TEST)" >&2; exit 1; }; \
	done

regress-apb: build-apb
	@mkdir -p "$(PROJECT_ROOT)/build/apb/regress"; fail=0; : > "$(PROJECT_ROOT)/build/apb/regress/summary.txt"; \
	for t in $(APB_REGRESS_TESTS); do \
	  if $(MAKE) --no-print-directory exec-apb APB_TEST=$$t > "$(PROJECT_ROOT)/build/apb/regress/$$t.log" 2>&1; then \
	    echo "PASS $$t" | tee -a "$(PROJECT_ROOT)/build/apb/regress/summary.txt"; \
	  else \
	    echo "FAIL $$t (see build/apb/regress/$$t.log)" | tee -a "$(PROJECT_ROOT)/build/apb/regress/summary.txt"; fail=1; \
	  fi; \
	done; \
	if [[ $$fail -ne 0 ]]; then echo 'APB4 REGRESSION: FAIL'; exit 1; else echo 'APB4 REGRESSION: PASS'; fi

regress-all: regress regress-apb

clean:
	rm -rf "$(PROJECT_ROOT)/build"
