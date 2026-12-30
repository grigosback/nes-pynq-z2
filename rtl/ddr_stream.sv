// SPDX-License-Identifier: GPL-3.0-or-later
// DDR side of the design, on the PS high-performance port (AXI3, 64-bit).

// Reads the input recording [base, base + len) in 128-byte bursts into a FIFO that the NES clock empties
// two bytes (one pair of pads) at a time. base must be 128-byte aligned.
module ddr_reader (
	input  logic        clk, run,
	input  logic [31:0] base, len,
	output logic [31:0] araddr,
	output logic        arvalid,
	input  logic        arready,
	input  logic [63:0] rdata,
	input  logic        rvalid, rlast,
	output logic        rready,

	input  logic        nes_clk,
	output logic [15:0] rec_data,
	output logic        rec_valid,
	input  logic        rec_pop
);
	logic [31:0] off;
	logic        busy;
	logic        full, empty, rst_busy, rd_en, wrst;
	logic [9:0]  level;
	logic [63:0] q;
	logic [1:0]  lane = 2'd0;

	assign araddr = base + off;
	assign rready = 1'b1;              // a burst is only asked for when the FIFO has room for it
	always_ff @(posedge clk) begin
		wrst <= ~run;
		if (!run) begin
			off     <= 32'd0;
			arvalid <= 1'b0;
			if (!busy || (rvalid && rlast)) busy <= 1'b0;
		end else if (arvalid) begin
			if (arready) begin
				arvalid <= 1'b0;
				off     <= off + 32'd128;
			end
		end else if (busy) begin
			if (rvalid && rlast) busy <= 1'b0;
		end else if (!rst_busy && !wrst && off < len && level < 10'd480) begin
			arvalid <= 1'b1;
			busy    <= 1'b1;
		end
	end
	xpm_fifo_async #(.FIFO_WRITE_DEPTH(512), .WRITE_DATA_WIDTH(64), .READ_DATA_WIDTH(64), .READ_MODE("fwft"),
		.FIFO_READ_LATENCY(0), .WR_DATA_COUNT_WIDTH(10), .RD_DATA_COUNT_WIDTH(10), .USE_ADV_FEATURES("0004"),
		.FIFO_MEMORY_TYPE("block"), .CDC_SYNC_STAGES(3)) fifo (
		.rst(wrst), .wr_clk(clk), .wr_en(rvalid & run & ~rst_busy), .din(rdata), .full(full), .wr_data_count(level),
		.wr_rst_busy(rst_busy), .rd_clk(nes_clk), .rd_en(rd_en), .dout(q), .empty(empty), .rd_rst_busy(),
		.sleep(1'b0), .injectsbiterr(1'b0), .injectdbiterr(1'b0), .prog_full(), .prog_empty(), .overflow(),
		.underflow(), .wr_ack(), .data_valid(), .almost_full(), .almost_empty(), .rd_data_count(), .sbiterr(), .dbiterr());

	assign rec_valid = ~empty;
	assign rec_data  = q[lane*16 +: 16];
	assign rd_en     = rec_pop & (lane == 2'd3);
	always_ff @(posedge nes_clk)
		if (empty)        lane <= 2'd0;
		else if (rec_pop) lane <= lane + 2'd1;
endmodule

// Records the picture (64 KiB per frame, one byte per pixel: {any emphasis, 0, colour}) and the audio
// (signed 16-bit, one sample every 448 NES clocks = 47940.3 Hz) from frame `first` for `count` frames.
// video_mask (frames) and audio_mask (bytes) are 2^n - 1 to reuse the buffers in a loop, or 0 not to.
module ddr_recorder (
	input  logic        nes_clk,
	input  logic        reset,
	input  logic        enable,
	input  logic [31:0] first, count, video_base, audio_base, video_mask, audio_mask,
	input  logic [31:0] frame,
	input  logic        px_we,
	input  logic [7:0]  px_x, px_y,
	input  logic [8:0]  px,
	input  logic signed [15:0] audio,
	output logic [31:0] audio_bytes,
	output logic        overflow,

	input  logic        clk, rst_n,
	output logic [31:0] awaddr,
	output logic        awvalid,
	input  logic        awready,
	output logic [63:0] wdata,
	output logic        wvalid,
	input  logic        wready,
	input  logic        bvalid,
	output logic        bready
);
	wire [31:0] slot = frame - first;
	wire [31:0] vslot = (video_mask == 32'd0) ? slot : slot & video_mask;
	wire [31:0] aoff  = (audio_mask == 32'd0) ? audio_bytes : audio_bytes & audio_mask;
	wire        on   = enable & ~reset & (frame >= first) & (slot < count);

	logic [63:0] vw, aw;
	logic        vgo, ago;
	logic [31:0] va, aa;
	logic [8:0]  div;
	logic        full;
	logic        wr_en;
	logic [92:0] din, q;
	always_ff @(posedge nes_clk) begin
		vgo <= 1'b0;
		if (px_we) begin
			vw  <= {{|px[8:6], 1'b0, px[5:0]}, vw[63:8]};
			vgo <= on & (px_x[2:0] == 3'd7);
			va  <= video_base + {vslot[15:0], px_y, px_x[7:3], 3'd0};
		end
		div <= (div == 9'd447) ? 9'd0 : div + 9'd1;
		if (div == 9'd0 && on) begin
			aw          <= {audio, aw[63:16]};
			audio_bytes <= audio_bytes + 32'd2;
			if (audio_bytes[2:1] == 2'd3) begin
				ago <= 1'b1;
				aa  <= audio_base + {aoff[31:3], 3'd0};
			end
		end
		wr_en <= vgo | ago;
		din   <= vgo ? {va[31:3], vw} : {aa[31:3], aw};
		if (ago && !vgo) ago <= 1'b0;
		if (wr_en && full) overflow <= 1'b1;
		if (reset) begin
			audio_bytes <= 32'd0;
			ago         <= 1'b0;
			overflow    <= 1'b0;
			div         <= 9'd0;
		end
	end

	logic empty, take;
	logic aw_done, w_done, busy;
	xpm_fifo_async #(.FIFO_WRITE_DEPTH(512), .WRITE_DATA_WIDTH(93), .READ_DATA_WIDTH(93), .READ_MODE("fwft"),
		.FIFO_READ_LATENCY(0), .USE_ADV_FEATURES("0000"), .FIFO_MEMORY_TYPE("block"), .CDC_SYNC_STAGES(3)) fifo (
		.rst(1'b0), .wr_clk(nes_clk), .wr_en(wr_en), .din(din), .full(full), .wr_data_count(), .wr_rst_busy(),
		.rd_clk(clk), .rd_en(take), .dout(q), .empty(empty), .rd_rst_busy(),
		.sleep(1'b0), .injectsbiterr(1'b0), .injectdbiterr(1'b0), .prog_full(), .prog_empty(), .overflow(),
		.underflow(), .wr_ack(), .data_valid(), .almost_full(), .almost_empty(), .rd_data_count(), .sbiterr(), .dbiterr());

	assign take   = ~busy & ~empty;
	assign bready = 1'b1;
	always_ff @(posedge clk) begin
		if (take) begin
			awaddr  <= {q[92:64], 3'd0};
			wdata   <= q[63:0];
			awvalid <= 1'b1;
			wvalid  <= 1'b1;
			busy    <= 1'b1;
		end else begin
			if (awready) awvalid <= 1'b0;
			if (wready)  wvalid  <= 1'b0;
			if (bvalid)  busy    <= 1'b0;
		end
		if (!rst_n) {awvalid, wvalid, busy} <= 3'b000;
	end
endmodule

// Carries a slowly changing bus to another clock: sample, toggle, take.
module bus_sync #(parameter int W = 32) (
	input  logic         src_clk,
	input  logic [W-1:0] src,
	input  logic         dst_clk,
	output logic [W-1:0] dst
);
	logic [5:0]   n = '0;
	logic [W-1:0] hold = '0;
	logic         t = 1'b0;
	(* ASYNC_REG = "TRUE" *) logic [2:0] s = '0;
	always_ff @(posedge src_clk) begin
		n <= n + 6'd1;
		if (n == 6'd0)  hold <= src;
		if (n == 6'd8)  t <= ~t;
	end
	always_ff @(posedge dst_clk) begin
		s <= {s[1:0], t};
		if (s[2] ^ s[1]) dst <= hold;
	end
endmodule
