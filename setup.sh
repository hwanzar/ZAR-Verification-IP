#!/usr/bin/env bash
# Configure this checkout to use the existing local Verilator and Accellera UVM.
set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
UVM_HOME="${UVM_HOME:-/home/giadang/uvm/1800.2-2020.3.1/src}"

if ! command -v verilator >/dev/null 2>&1; then
  echo "ERROR: verilator is not on PATH" >&2
  exit 1
fi
if [[ ! -f "$UVM_HOME/uvm_pkg.sv" || ! -f "$UVM_HOME/uvm_macros.svh" ]]; then
  echo "ERROR: UVM sources not found under UVM_HOME=$UVM_HOME" >&2
  echo "Set UVM_HOME to the directory containing uvm_pkg.sv and uvm_macros.svh." >&2
  exit 1
fi

export PROJECT_ROOT UVM_HOME
echo "PROJECT_ROOT=$PROJECT_ROOT"
echo "UVM_HOME=$UVM_HOME"
echo "VERILATOR=$(command -v verilator)"
verilator --version
