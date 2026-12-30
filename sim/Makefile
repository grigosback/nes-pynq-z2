# Verilator bench. Override VERILATOR / VERILATOR_ROOT if it is not installed system-wide.
VERILATOR ?= verilator
OPT ?= -O3 -march=native
T := ../third_party/nes_mister
SRC := $(T)/regs_savestates.sv $(T)/mos6502/mos6502_pkg.sv $(T)/mos6502/mos6502_alu.sv $(T)/mos6502/mos6502_decode.sv \
  $(T)/mos6502/mos6502_dp.sv $(T)/mos6502/mos6502_ctl.sv $(T)/mos6502/mos6502.sv $(T)/dejitter.sv $(T)/core_pause.sv \
  $(T)/vs_board.sv $(T)/apu.sv $(T)/rp2a03_dma.sv $(T)/rp2a03.sv $(T)/ppu.sv $(T)/nes.v \
  $(addprefix ../rtl/,mister_compat.sv nes_mem.sv pad_replay.sv nes_audio.sv nes_system.sv)
obj/Vnes_system: $(SRC) sim_main.cpp Makefile
	$(VERILATOR) --cc --exe --build -j 8 -O3 --x-assign fast --x-initial fast --noassert -Wno-fatal -Wno-lint -Wno-style \
	  -Wno-MULTIDRIVEN -MAKEFLAGS "CXX=$(CXX) LINK=$(CXX) OPT_FAST=\"$(OPT)\" OPT_SLOW=\"$(OPT)\" OPT_GLOBAL=\"$(OPT)\"" --compiler $(if $(findstring clang,$(CXX)),clang,gcc) --top-module nes_system --Mdir obj $(SRC) sim_main.cpp
clean:
	rm -rf obj
