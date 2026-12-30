// SPDX-License-Identifier: GPL-3.0-or-later
// AXI3 slave on the PS general-purpose port: one transaction at a time, INCR bursts of 32-bit words.
//   0x0_0000  control registers (16, read/write), 0x0_0040 status registers (16, read only)
//   0x1_0000  PRG ROM (32K, write)   0x2_0000  CHR ROM (8K, write)   0x3_0000  CPU RAM (2K, read)
module axi_regs (
	input  logic        clk, rst_n,
	input  logic [31:0] awaddr, araddr, wdata,
	input  logic [11:0] awid, arid,
	input  logic [3:0]  arlen, wstrb,
	input  logic        awvalid, arvalid, wvalid, wlast, bready, rready,
	output logic        awready, arready, wready, bvalid, rvalid, rlast,
	output logic [11:0] bid, rid,
	output logic [31:0] rdata,

	output logic [31:0] ctl [16],
	input  logic [31:0] sts [16],
	output logic [12:0] mem_addr,
	output logic [31:0] mem_wdata,
	output logic [3:0]  prg_we, chr_we,
	input  logic [31:0] ram_q
);
	typedef enum logic [2:0] {IDLE, WDAT, BRSP, RADR, RMEM, RSEL, RDAT} st_t;
	st_t         st = IDLE;
	logic [17:0] a;
	logic [3:0]  left;
	assign awready = (st == IDLE);
	assign arready = (st == IDLE) & ~awvalid;
	assign wready  = (st == WDAT);
	assign bvalid  = (st == BRSP);
	assign rvalid  = (st == RDAT);
	assign rlast   = (st == RDAT) & (left == 4'd0);

	always_ff @(posedge clk) begin
		prg_we <= 4'd0;
		chr_we <= 4'd0;
		case (st)
			IDLE:
				if (awvalid) begin
					a <= awaddr[17:0]; bid <= awid; st <= WDAT;
				end else if (arvalid) begin
					a <= araddr[17:0]; rid <= arid; left <= arlen; st <= RADR;
				end
			WDAT: if (wvalid) begin
				mem_addr  <= a[14:2];
				mem_wdata <= wdata;
				if (a[17:16] == 2'd1) prg_we <= wstrb;
				if (a[17:16] == 2'd2) chr_we <= wstrb;
				if (a[17:6] == 12'd0)
					for (int i = 0; i < 4; i++)
						if (wstrb[i]) ctl[a[5:2]][i*8 +: 8] <= wdata[i*8 +: 8];
				a <= a + 18'd4;
				if (wlast) st <= BRSP;
			end
			BRSP: if (bready) st <= IDLE;
			RADR: begin mem_addr <= a[14:2]; st <= RMEM; end
			RMEM: st <= RSEL;                       // the RAM takes mem_addr here
			RSEL: begin
				rdata <= (a[17:16] == 2'd3) ? ram_q : a[6] ? sts[a[5:2]] : ctl[a[5:2]];
				st    <= RDAT;
			end
			RDAT: if (rready) begin
				a    <= a + 18'd4;
				left <= left - 4'd1;
				st   <= (left == 4'd0) ? IDLE : RADR;
			end
			default: st <= IDLE;
		endcase
		if (!rst_n) begin
			st <= IDLE;
			for (int i = 0; i < 16; i++) ctl[i] <= 32'd0;
		end
	end
endmodule

// Stops the console when the program that started it is gone: with limit > 0, `beat` must change at least every
// `limit` clocks. The FPGA would otherwise keep writing frames into memory that Linux has given to someone else.
module watchdog (
	input  logic        clk,
	input  logic        run,
	input  logic [31:0] limit, beat,
	output logic        go = 1'b0,
	output logic        expired = 1'b0
);
	logic [31:0] n = '0, last = '0;
	always_ff @(posedge clk) begin
		last <= beat;
		go   <= run & ~expired;
		if (!run) begin
			n       <= 32'd0;
			expired <= 1'b0;
		end else if (beat != last || limit == 32'd0)
			n <= 32'd0;
		else if (n >= limit)
			expired <= 1'b1;             // stays until run is taken away
		else
			n <= n + 32'd1;
	end
endmodule
