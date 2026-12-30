// SPDX-License-Identifier: GPL-3.0-or-later
// The console: MiSTer core, memories, controllers, pixel stream and audio. One clock, 21.477272 MHz.
// The board top and the Verilator bench both use this module.
module nes_system (
	input  logic        clk,
	input  logic        cold,          // power-on: keep high for 4096 clocks or more

	input  logic        nes_wiring,    // 1: /RES reaches the PPU (NES-001), 0: Famicom
	input  logic [2:0]  align,
	input  logic [3:0]  res_point,
	input  logic        oam_corrupt,
	input  logic        vmirror,
	input  logic [7:0]  ram_fill,
	input  logic [31:0] pause_frame,   // stop when this frame starts, 0 = never

	input  logic        replay,
	input  logic [7:0]  live1,
	input  logic [7:0]  live2,
	input  logic [15:0] rec_data,
	input  logic        rec_valid,
	output logic        rec_pop,

	input  logic        host_clk,
	input  logic [12:0] host_addr,
	input  logic [31:0] host_wdata,
	input  logic [3:0]  host_prg_we,
	input  logic [3:0]  host_chr_we,
	output logic [31:0] host_ram_q,

	output logic        px_we,
	output logic [7:0]  px_x,
	output logic [7:0]  px_y,
	output logic [8:0]  px,            // {emphasis, colour}
	output logic        frame_end,     // one clock, after the last visible line
	output logic [31:0] frame,
	output logic signed [15:0] audio,

	output logic [31:0] strobes,
	output logic        starved,
	output logic        paused
);
	logic [24:0] cpu_a;
	logic [21:0] ppu_a;
	logic        cpu_rd, cpu_wr, ppu_rd, ppu_wr;
	logic [7:0]  cpu_d, cpu_q, ppu_d, ppu_q;
	logic [2:0]  video_div, joy_out, emphasis;
	logic [1:0]  joy_oe, pad_d0;
	logic [15:0] sample;
	logic [5:0]  color;
	logic [8:0]  cycle, scanline;

	logic reset_nes = 1'b1;
	always_ff @(posedge clk) reset_nes <= cold;

	logic pause_req = 1'b0;
	always_ff @(posedge clk) pause_req <= ~cold && (pause_frame != 0) && (frame >= pause_frame);

	NES nes (
		.clk(clk), .reset_nes(reset_nes), .cold_start(reset_nes), .ppu_rst_behavior(nes_wiring),
		.cold_reset(reset_nes), .pausecore(pause_req), .corepaused(paused),
		.sys_type(2'b00), .cpu_ppu_align(align), .res_point(res_point), .vs_dip_switches(8'd0),
		.nes_div(), .video_div(video_div), .mapper_flags({49'd0, vmirror, 14'd0}),
		.sample(sample), .color(color), .joypad_clock(joy_oe), .joypad_out(joy_out), .joypad_oe(),
		.joypad1_data({4'd0, pad_d0[0]}), .joypad2_data({4'd0, pad_d0[1]}),
		.fds_busy(1'b0), .fds_eject(1'b0), .fds_auto_eject(1'b0), .max_diskside(2'd0), .fds_fast(1'b0),
		.misc_wr(1'b0), .misc_addr(11'd0), .misc_data(8'd0), .diskside(),
		.audio_channels(5'b11111), .ex_sprites(1'b0), .mask(2'b00), .dejitter_timing(1'b1),
		.cpumem_addr(cpu_a), .cpumem_read(cpu_rd), .cpumem_write(cpu_wr), .cpumem_dout(cpu_d), .cpumem_din(cpu_q),
		.ppumem_addr(ppu_a), .ppumem_read(ppu_rd), .ppumem_write(ppu_wr), .ppumem_dout(ppu_d), .ppumem_din(ppu_q),
		.refresh(), .prg_mask(10'd0), .chr_mask(10'd0),
		.bram_addr(), .bram_din(8'd0), .bram_dout(), .bram_write(), .bram_override(),
		.cycle(cycle), .scanline(scanline), .int_audio(1'b1), .ext_audio(1'b1),
		.gg(1'b1), .gg_code(129'd0), .gg_avail(), .gg_reset(reset_nes), .emphasis(emphasis),
		.save_written(), .mapper_has_flashsaves(), .debug_dots(1'b0), .oam_corrupt(oam_corrupt),
		.chr_settle(1'b0), .pin30(1'b0), .pad_diodes(1'b0),
		.mapper_has_savestate(), .increaseSSHeaderCount(1'b0), .save_state(1'b0), .load_state(1'b0),
		.savestate_number(2'd0), .sleep_savestate(), .state_loaded(),
		.hsync(), .hblank(), .vsync(), .vblank(), .composite_a(), .composite_b(),
		.Savestate_SDRAMAddr(), .Savestate_SDRAMRdEn(), .Savestate_SDRAMWrEn(), .Savestate_SDRAMWriteData(),
		.Savestate_SDRAMReadData(8'd0),
		.SaveStateExt_Din(), .SaveStateExt_Adr(), .SaveStateExt_wren(), .SaveStateExt_rst(),
		.SaveStateExt_Dout(64'd0), .SaveStateExt_load(),
		.SAVE_out_Din(), .SAVE_out_Dout(64'd0), .SAVE_out_Adr(), .SAVE_out_rnw(), .SAVE_out_ena(),
		.SAVE_out_be(), .SAVE_out_done(1'b0)
	);

	nes_mem mem (
		.clk, .clear(cold), .fill(ram_fill),
		.cpu_addr(cpu_a), .cpu_rd, .cpu_wr, .cpu_din(cpu_d), .cpu_dout(cpu_q),
		.ppu_addr(ppu_a), .ppu_rd, .ppu_wr, .ppu_din(ppu_d), .ppu_dout(ppu_q),
		.host_clk, .host_addr, .host_wdata, .host_prg_we, .host_chr_we, .host_ram_q
	);

	pad_replay pads (
		.clk, .reset(reset_nes), .replay, .live1, .live2, .rec_data, .rec_valid, .rec_pop,
		.strobe(joy_out[0]), .oe(joy_oe), .d0(pad_d0), .strobes, .starved
	);

	nes_audio aud (.clk, .reset(reset_nes), .sample, .out(audio));

	// The colour leaves the PPU a few dots behind the counters: pixel 0 is there at cycle 5 (see the
	// blanking delays in the original video.sv).
	logic       ce_pix = 1'b0;
	logic [8:0] line_d = '0;
	wire  [8:0] x = cycle - 9'd5;
	always_ff @(posedge clk) begin
		ce_pix    <= (video_div == 3'd0);
		px_we     <= 1'b0;
		frame_end <= 1'b0;
		if (ce_pix) begin
			px_we  <= (cycle >= 9'd5) && (x < 9'd256) && (scanline < 9'd240) && !paused;
			px_x   <= x[7:0];
			px_y   <= scanline[7:0];
			px     <= {emphasis, color};
			line_d <= scanline;
			if (scanline == 9'd241 && line_d != 9'd241) begin
				frame_end <= 1'b1;
				frame     <= frame + 32'd1;
			end
		end
		if (cold) frame <= 32'd0;
	end
endmodule
