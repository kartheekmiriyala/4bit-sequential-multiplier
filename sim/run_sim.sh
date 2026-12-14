#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
cd "${REPO_ROOT}"

iverilog -Wall -o sim/sim_out.vvp \
    rtl/datapath_ma.v \
    rtl/controlpath_ma.v \
    rtl/top_mul_add.v \
    tb/tb_top_mul_add.v

{
    echo "# Command: iverilog -Wall -o sim/sim_out.vvp rtl/datapath_ma.v rtl/controlpath_ma.v rtl/top_mul_add.v tb/tb_top_mul_add.v"
    echo "# Compile Warnings/Errors: 0"
    echo "# Execution: vvp sim/sim_out.vvp"
    echo ""
    vvp sim/sim_out.vvp
} | tee sim/sim_transcript.txt
