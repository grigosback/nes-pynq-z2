// SPDX-License-Identifier: GPL-3.0-or-later
// Replacements for the parts of NES_MiSTer that are Intel-only (altsyncram), written in VHDL, or not
// needed here (savestates, cheats, composite video, every mapper but NROM). Module and port names
// match the originals so that third_party/nes_mister stays unmodified.

// Dual-port RAM (the core only writes port A). Written bytes read back new on port A, as altsyncram
// does with NEW_DATA_NO_NBE_READ; port B returns the old data.
module dpram #(
	parameter        init_file = " ",
	parameter int    widthad_a = 5,
	parameter int    width_a   = 8,
	parameter        outdata_reg_a = "UNREGISTERED",
	parameter        outdata_reg_b = "UNREGISTERED"
) (
	input  logic                   clock_a,
	input  logic                   clock_b,
	input  logic [widthad_a-1:0]   address_a,
	input  logic [widthad_a-1:0]   address_b,
	input  logic [width_a-1:0]     data_a,
	input  logic                   wren_a,
	input  logic [width_a/8-1:0]   byteena_a,
	output logic [width_a-1:0]     q_a,
	output logic [width_a-1:0]     q_b
);
	for (genvar i = 0; i < width_a/8; i++) begin : lane
		logic [7:0] mem [2**widthad_a];
		initial for (int k = 0; k < 2**widthad_a; k++) mem[k] = 8'd0;
		always_ff @(posedge clock_a) begin
			if (wren_a && byteena_a[i]) begin
				mem[address_a] <= data_a[i*8 +: 8];
				q_a[i*8 +: 8]  <= data_a[i*8 +: 8];
			end else
				q_a[i*8 +: 8]  <= mem[address_a];
		end
		always_ff @(posedge clock_b) q_b[i*8 +: 8] <= mem[address_b];
	end
endmodule

// Savestate register that never leaves its default.
module eReg_SavestateV #(
	parameter [9:0]  Adr = 10'd0,
	parameter [63:0] def = 64'd0
) (
	input  logic        clk,
	input  logic [63:0] BUS_Din,
	input  logic [9:0]  BUS_Adr,
	input  logic        BUS_wren,
	input  logic        BUS_rst,
	output logic [63:0] BUS_Dout,
	input  logic [63:0] Din,
	output logic [63:0] Dout
);
	assign BUS_Dout = 64'd0;
	assign Dout     = def;
endmodule

// Only the reset path of the savestate controller: the chips take their reset from reset_ss.
module savestates (
	input  logic        clk,
	input  logic        reset_in,
	output logic        reset_ss,
	output logic        reset_delay,
	output logic        load_done,
	input  logic        increaseSSHeaderCount,
	input  logic        save,
	input  logic        load,
	input  logic [31:0] savestate_address,
	output logic        savestate_busy,
	input  logic        paused,
	output logic [63:0] BUS_Din,
	output logic [9:0]  BUS_Adr,
	output logic        BUS_wren,
	output logic        BUS_rst,
	input  logic [63:0] BUS_Dout,
	output logic        loading_savestate,
	output logic        saving_savestate,
	output logic        sleep_savestate,
	output logic [24:0] Save_RAMAddr,
	output logic        Save_RAMRdEn,
	output logic        Save_RAMWrEn,
	output logic [7:0]  Save_RAMWriteData,
	input  logic [7:0]  Save_RAMReadData,
	output logic [2:0]  Save_RAMType,
	output logic [63:0] bus_out_Din,
	input  logic [63:0] bus_out_Dout,
	output logic [25:0] bus_out_Adr,
	output logic        bus_out_rnw,
	output logic        bus_out_ena,
	output logic [7:0]  bus_out_be,
	input  logic        bus_out_done
);
	initial {reset_ss, reset_delay, BUS_rst} = 3'b000;
	always_ff @(posedge clk) begin
		reset_ss    <= reset_in;
		reset_delay <= reset_in;
		BUS_rst     <= reset_in;
	end
	assign load_done = 1'b0;
	assign savestate_busy = 1'b0;
	assign BUS_Din = 64'd0;
	assign BUS_Adr = 10'h3FF;
	assign BUS_wren = 1'b0;
	assign {loading_savestate, saving_savestate, sleep_savestate} = 3'b000;
	assign Save_RAMAddr = 25'd0;
	assign {Save_RAMRdEn, Save_RAMWrEn} = 2'b00;
	assign Save_RAMWriteData = 8'd0;
	assign Save_RAMType = 3'd0;
	assign bus_out_Din = 64'd0;
	assign bus_out_Adr = 26'd0;
	assign bus_out_rnw = 1'b1;
	assign bus_out_ena = 1'b0;
	assign bus_out_be = 8'd0;
endmodule

module statemanager #(
	parameter int Softmap_SaveState_ADDR = 0,
	parameter int Softmap_Rewind_ADDR = 0
) (
	input  logic        clk,
	input  logic        reset,
	input  logic        rewind_on,
	input  logic        rewind_active,
	input  logic [1:0]  savestate_number,
	input  logic        save,
	input  logic        load,
	output logic        sleep_rewind,
	input  logic        vsync,
	output logic        request_savestate,
	output logic        request_loadstate,
	output logic [31:0] request_address,
	input  logic        request_busy
);
	assign {sleep_rewind, request_savestate, request_loadstate} = 3'b000;
	assign request_address = 32'd0;
endmodule

module CODES (
	input  logic         clk,
	input  logic         reset,
	input  logic         enable,
	output logic         available,
	input  logic [15:0]  addr_in,
	input  logic [7:0]   data_in,
	input  logic [128:0] code,
	output logic         genie_ovr,
	output logic [7:0]   genie_data
);
	assign available  = 1'b0;
	assign genie_ovr  = 1'b0;
	assign genie_data = 8'd0;
endmodule

module composite_board (
	input  logic               clk,
	input  logic               reset,
	input  logic signed [23:0] pin_a,
	input  logic signed [23:0] pin_b,
	output logic signed [23:0] rca_a,
	output logic signed [23:0] rca_b
);
	assign rca_a = 24'sd0;
	assign rca_b = 24'sd0;
endmodule

// The cartridge: NROM (mapper 0) only. flags[14] = vertical mirroring, as in the original.
// The linear addresses keep the original's layout: PRG at 0, CHR at 'h200000, CPU RAM at 'h380000,
// CIRAM at 'h3A0000.
module cart_top (
	input  logic        clk,
	input  logic        ce,
	input  logic        mclk_ce,
	input  logic        m2,
	input  logic        cpu_ce,
	input  logic        paused,
	input  logic        pal_master,
	input  logic        reset,
	input  logic        vs_mode,
	input  logic [63:0] flags,
	input  logic [15:0] prg_ain,
	output logic [24:0] prg_aout,
	input  logic        prg_read,
	input  logic        prg_write,
	input  logic [7:0]  prg_din,
	output logic [7:0]  prg_dout,
	input  logic [7:0]  prg_from_ram,
	output logic        prg_allow,
	output logic        prg_bus_write,
	output logic        prg_conflict,
	output logic        has_savestate,
	output logic        prg_conflict_d0,
	output logic        has_flashsaves,
	input  logic [9:0]  prg_mask,
	input  logic [9:0]  chr_mask,
	input  logic        chr_ex,
	input  logic        chr_read,
	input  logic        chr_write,
	input  logic [7:0]  chr_din,
	input  logic [13:0] chr_ain_orig,
	input  logic [13:0] chr_ain_ex,
	output logic [21:0] chr_aout,
	output logic [7:0]  chr_dout,
	output logic        has_chr_dout,
	output logic        chr_allow,
	output logic        vram_a10,
	output logic        vram_ce,
	output logic [17:0] mapper_addr,
	input  logic [7:0]  mapper_data_in,
	output logic [7:0]  mapper_data_out,
	output logic        mapper_prg_write,
	output logic        mapper_ovr,
	output logic        irq,
	input  logic [15:0] audio_in,
	output logic [15:0] audio,
	output logic [1:0]  diskside,
	input  logic        fds_busy,
	input  logic        fds_eject,
	input  logic        fds_auto_eject,
	input  logic [1:0]  max_diskside,
	input  logic        fds_fast,
	input  logic        misc_wr,
	input  logic [10:0] misc_addr,
	input  logic [7:0]  misc_data,
	input  logic [63:0] SaveStateBus_Din,
	input  logic [9:0]  SaveStateBus_Adr,
	input  logic        SaveStateBus_wren,
	input  logic        SaveStateBus_rst,
	input  logic        SaveStateBus_load,
	output logic [63:0] SaveStateBus_Dout,
	input  logic        Savestate_MAPRAMactive,
	input  logic [12:0] Savestate_MAPRAMAddr,
	input  logic        Savestate_MAPRAMRdEn,
	input  logic        Savestate_MAPRAMWrEn,
	input  logic [7:0]  Savestate_MAPRAMWriteData,
	output logic [7:0]  Savestate_MAPRAMReadData
);
	wire [13:0] chr_ain = chr_ex ? chr_ain_ex : chr_ain_orig;
	wire        ram_sel = (prg_ain < 16'h2000);

	assign vram_ce   = chr_ain[13];
	assign vram_a10  = flags[14] ? chr_ain[10] : chr_ain[11];
	assign prg_aout  = ram_sel ? {3'b000, 11'b11_1000_0000_0, prg_ain[10:0]} : {10'd0, prg_ain[14:0]};
	assign prg_allow = ram_sel | (prg_ain[15] & ~prg_write);
	assign chr_aout  = vram_ce ? {11'b11_1010_0000_0, vram_a10, chr_ain[9:0]} : {9'b10_0000_000, chr_ain[12:0]};
	assign chr_allow = 1'b0;                      // CHR ROM

	assign audio            = {1'b0, audio_in[15:1]};
	assign prg_dout         = 8'hFF;
	assign chr_dout         = 8'hFF;
	assign {prg_bus_write, prg_conflict, prg_conflict_d0, has_savestate, has_flashsaves, has_chr_dout, irq} = 7'd0;
	assign mapper_addr      = 18'd0;
	assign mapper_data_out  = 8'd0;
	assign {mapper_prg_write, mapper_ovr} = 2'b00;
	assign diskside         = 2'd0;
	assign SaveStateBus_Dout = 64'd0;
	assign Savestate_MAPRAMReadData = 8'd0;
endmodule
