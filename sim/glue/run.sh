#!/bin/sh
# Simulates the board glue with Vivado's xsim. Prints GLUE PASSED or GLUE FAILED.
: "${XILINX_VIVADO:=$(dirname "$(dirname "$(command -v vivado)")")}"
r=$(cd "$(dirname "$0")/../.." && pwd); d=$(mktemp -d); cd "$d" || exit 1
xvlog -sv -nolog -L xpm "$r/rtl/axi_regs.sv" "$r/rtl/ddr_stream.sv" "$r/rtl/video_out.sv" "$r/sim/glue/tb_glue.sv" "$XILINX_VIVADO/data/verilog/src/glbl.v" > xvlog.txt 2>&1 || { cat xvlog.txt; exit 1; }
xelab -nolog -L xpm -L unisims_ver tb_glue glbl -s tb -timescale 1ns/1ps > xelab.txt 2>&1 || { tail -20 xelab.txt; exit 1; }
xsim -nolog tb -R | grep -E "done|FAIL|PASS|rror" | head -40; rm -rf "$d"
