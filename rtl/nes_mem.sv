// SPDX-License-Identifier: GPL-3.0-or-later
// All NES memories in block RAM: PRG ROM (32K), CHR ROM (8K), CPU RAM (2K) and CIRAM (2K), decoded from
// the core's linear addresses. The host side (another clock) writes the ROMs and reads the CPU RAM as
// 32-bit little-endian words.
module nes_mem (
	input  logic        clk,
	input  logic        clear,          // fills both RAMs while high (4096 clocks at least)
	input  logic [7:0]  fill,

	input  logic [24:0] cpu_addr,
	input  logic        cpu_rd,
	input  logic        cpu_wr,
	input  logic [7:0]  cpu_din,
	output logic [7:0]  cpu_dout,

	input  logic [21:0] ppu_addr,
	input  logic        ppu_rd,
	input  logic        ppu_wr,
	input  logic [7:0]  ppu_din,
	output logic [7:0]  ppu_dout,

	input  logic        host_clk,
	input  logic [12:0] host_addr,      // word address
	input  logic [31:0] host_wdata,
	input  logic [3:0]  host_prg_we,
	input  logic [3:0]  host_chr_we,
	output logic [31:0] host_ram_q      // CPU RAM word, one clock after host_addr
);
	// The core holds a CPU request for five clocks with the address steady, and write data settles inside
	// that window, so the last clock wins. A PPU read is taken on its first clock and then held, the way
	// the original SDRAM controller did it.
	logic ppu_rd_d = 1'b0;
	always_ff @(posedge clk) ppu_rd_d <= ppu_rd;
	wire ppu_req = ppu_rd & ~ppu_rd_d;

	wire cpu_is_ram = cpu_addr[21];
	wire ppu_is_vram = ppu_addr[20];

	logic [10:0] clr = '0;
	always_ff @(posedge clk) clr <= clr + 11'd1;

	logic [7:0] prg_q [4], chr_q [4], ram_q, vram_q;
	logic [1:0] prg_lane, chr_lane;
	logic       cpu_sel_ram, ppu_sel_vram;

	for (genvar i = 0; i < 4; i++) begin : lane
		(* ram_style = "block" *) logic [7:0] prg [8192];
		(* ram_style = "block" *) logic [7:0] chr [2048];
		always_ff @(posedge host_clk) begin
			if (host_prg_we[i]) prg[host_addr[12:0]] <= host_wdata[i*8 +: 8];
			if (host_chr_we[i]) chr[host_addr[10:0]] <= host_wdata[i*8 +: 8];
		end
		always_ff @(posedge clk) begin
			if (cpu_rd)  prg_q[i] <= prg[cpu_addr[14:2]];
			if (ppu_req) chr_q[i] <= chr[ppu_addr[12:2]];
		end
	end

	// CPU RAM: one copy for the CPU, a second, byte-laned one for the host to read.
	(* ram_style = "block" *) logic [7:0] ram [2048];
	wire        ram_we = clear | (cpu_wr & cpu_is_ram);
	wire [10:0] ram_a  = clear ? clr : cpu_addr[10:0];
	wire [7:0]  ram_d  = clear ? fill : cpu_din;
	always_ff @(posedge clk) begin
		if (ram_we) begin
			ram[ram_a] <= ram_d;
			ram_q      <= ram_d;
		end else if (cpu_rd)
			ram_q      <= ram[ram_a];
	end
	for (genvar i = 0; i < 4; i++) begin : shadow
		(* ram_style = "block" *) logic [7:0] m [512];
		always_ff @(posedge clk) if (ram_we && ram_a[1:0] == 2'(i)) m[ram_a[10:2]] <= ram_d;
		always_ff @(posedge host_clk) host_ram_q[i*8 +: 8] <= m[host_addr[8:0]];
	end

	(* ram_style = "block" *) logic [7:0] vram [2048];
	wire        vram_we = clear | (ppu_wr & ppu_is_vram);
	wire [10:0] vram_a  = clear ? clr : ppu_addr[10:0];
	always_ff @(posedge clk) begin
		if (vram_we)
			vram[vram_a] <= clear ? fill : ppu_din;
		else if (ppu_req)
			vram_q <= vram[vram_a];
	end

	always_ff @(posedge clk) begin
		if (cpu_rd | cpu_wr) begin
			prg_lane    <= cpu_addr[1:0];
			cpu_sel_ram <= cpu_is_ram;
		end
		if (ppu_req) begin
			chr_lane     <= ppu_addr[1:0];
			ppu_sel_vram <= ppu_is_vram;
		end
	end
	assign cpu_dout = cpu_sel_ram  ? ram_q  : prg_q[prg_lane];
	assign ppu_dout = ppu_sel_vram ? vram_q : chr_q[chr_lane];

`ifdef VERILATOR
	export "DPI-C" function rom_poke;
	export "DPI-C" function ram_peek;
	function void rom_poke(input int is_chr, input int a, input int d);
		if (is_chr != 0)
			case (a & 3) 0: lane[0].chr[a>>2] = 8'(d); 1: lane[1].chr[a>>2] = 8'(d); 2: lane[2].chr[a>>2] = 8'(d); default: lane[3].chr[a>>2] = 8'(d); endcase
		else
			case (a & 3) 0: lane[0].prg[a>>2] = 8'(d); 1: lane[1].prg[a>>2] = 8'(d); 2: lane[2].prg[a>>2] = 8'(d); default: lane[3].prg[a>>2] = 8'(d); endcase
	endfunction
	function int ram_peek(input int a);
		return int'(ram[a[10:0]]);
	endfunction
`endif
endmodule
