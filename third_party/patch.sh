#!/bin/sh
# Quartus accepts procedural assignments to nets, Vivado and Verilator do not. This turns the seven nets in
# ppu.sv that are assigned in always blocks into variables. No logic changes. Safe to run twice.
cd "$(dirname "$0")/nes_mister" || exit 1
sed -i -E \
  -e 's/^wire \[8:0\] (vblank_start_sl|vblank_end_sl|vsync_start_sl);/reg [8:0] \1;/' \
  -e 's/^wire skip_en;/reg skip_en;/' \
  -e 's/^wire \[7:0\] load_temp;/reg [7:0] load_temp;/' \
  -e 's/^wire \[13:0\] vram_a;/reg [13:0] vram_a;/' \
  -e 's/^(\t)output \[5:0\] new_color/\1output reg [5:0] new_color/' ppu.sv
# Each file is its own compilation unit in Vivado, so the two files that lean on another file's import need one.
# Outputs assigned in always blocks.
sed -i -E "s/^(\toutput) (\[7:0\] +Savestate_OAMReadData)/\1 reg \2/; s/^(\toutput) ( *vram_r_ex)/\1 reg \2/" ppu.sv
for f in apu.sv nes.v; do
  grep -q '^import regs_savestates' $f || sed -i '1i import regs_savestates::*;' $f
done
