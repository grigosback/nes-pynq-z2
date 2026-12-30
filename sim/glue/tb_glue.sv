// SPDX-License-Identifier: GPL-3.0-or-later
// Checks the board glue against simple AXI models: register file and ROM windows, recording reader, recorder,
// triple buffer and scaler. Run with sim/glue/run.sh (xsim).
`timescale 1ns/1ps
module tb_glue;
	logic clk = 0, nclk = 0, pclk = 0;
	always #5 clk = ~clk;
	always #23.28 nclk = ~nclk;
	always #6.734 pclk = ~pclk;
	int errors = 0;
	task automatic check(input bit ok, input string what);
		if (!ok) begin errors++; $display("FAIL %s at %0t", what, $time); end
	endtask

	// ---- axi_regs
	logic rst_n = 0;
	logic [31:0] awaddr = 0, araddr = 0, wdata = 0, rdata, mem_wdata, ram_q;
	logic [3:0]  arlen = 0, wstrb = 15, prg_we, chr_we;
	logic awvalid = 0, arvalid = 0, wvalid = 0, wlast = 0, bready = 0, rready = 0;
	logic awready, arready, wready, bvalid, rvalid, rlast;
	logic [11:0] bid, rid;
	logic [31:0] ctl [16], sts [16];
	logic [12:0] mem_addr;
	initial for (int i = 0; i < 16; i++) sts[i] = 32'hA0000000 + i;
	axi_regs regs (.clk, .rst_n, .awaddr, .araddr, .wdata, .awid(12'h123), .arid(12'h456), .arlen, .wstrb, .awvalid, .arvalid,
		.wvalid, .wlast, .bready, .rready, .awready, .arready, .wready, .bvalid, .rvalid, .rlast, .bid, .rid, .rdata,
		.ctl, .sts, .mem_addr, .mem_wdata, .prg_we, .chr_we, .ram_q);
	logic [31:0] prg [8192], chr [2048];
	always_ff @(posedge clk) begin
		if (&prg_we) prg[mem_addr] <= mem_wdata;
		if (&chr_we) chr[mem_addr[10:0]] <= mem_wdata;
		ram_q <= 32'hC0DE0000 | mem_addr[8:0];
	end
	task automatic wr(input [31:0] a, input int n, input [31:0] d0);
		@(posedge clk); #1 awaddr = a; awvalid = 1;
		do @(posedge clk); while (!awready); #1 awvalid = 0;
		for (int i = 0; i < n; i++) begin
			wdata = d0 + i; wvalid = 1; wlast = (i == n - 1);
			do @(posedge clk); while (!wready); #1;
			if (i % 3 == 1) begin wvalid = 0; repeat (2) @(posedge clk); #1; end
		end
		wvalid = 0; wlast = 0; bready = 1;
		do @(posedge clk); while (!bvalid); check(bid == 12'h123, "bid"); #1 bready = 0;
	endtask
	task automatic rd(input [31:0] a, input int n, input [31:0] exp);
		@(posedge clk); #1 araddr = a; arlen = n - 1; arvalid = 1;
		do @(posedge clk); while (!arready); #1 arvalid = 0; rready = 1;
		for (int i = 0; i < n; i++) begin
			do @(posedge clk); while (!rvalid);
			check(rdata == exp + i, $sformatf("read %h beat %0d got %h want %h", a, i, rdata, exp + i));
			check(rlast == (i == n - 1), "rlast"); check(rid == 12'h456, "rid"); #1;
		end
		rready = 0;
	endtask

	// ---- watchdog
	logic wrun = 0, wgo, wexp; logic [31:0] wlim = 50, wbeat = 0;
	watchdog wd (.clk, .run(wrun), .limit(wlim), .beat(wbeat), .go(wgo), .expired(wexp));
	task automatic dog();
		wrun = 1; repeat (20) begin repeat (30) @(posedge clk); #1 wbeat++; check(wgo && !wexp, "watchdog fed"); end
		repeat (60) @(posedge clk); #1 check(!wgo && wexp, "watchdog expired");
		wbeat++; repeat (10) @(posedge clk); #1 check(!wgo, "watchdog stays expired");
		wrun = 0; repeat (3) @(posedge clk); #1 wrun = 1; repeat (3) @(posedge clk); #1 check(wgo && !wexp, "watchdog restart");
		wrun = 0; repeat (3) @(posedge clk); #1 wlim = 0; wrun = 1; repeat (200) @(posedge clk); #1 check(wgo && !wexp, "watchdog off");
		$display("watchdog done, errors %0d", errors);
	endtask

	// ---- DDR models
	logic [7:0]  mem [1 << 21];
	logic        run = 0, r_arv, r_arr = 0, r_rv = 0, r_rl = 0, r_rr, rec_valid, rec_pop = 0;
	logic [31:0] r_ara;
	logic [63:0] r_rd = 0;
	logic [15:0] rec_data;
	localparam int LEN = 40000;
	ddr_reader reader (.clk, .run, .base(32'h1000), .len(LEN), .araddr(r_ara), .arvalid(r_arv), .arready(r_arr), .rdata(r_rd),
		.rvalid(r_rv), .rlast(r_rl), .rready(r_rr), .nes_clk(nclk), .rec_data, .rec_valid, .rec_pop);
	initial forever begin
		logic [31:0] a;
		@(posedge clk);
		if (r_arv) begin
			#1 a = r_ara; r_arr = 1; @(posedge clk); #1 r_arr = 0;
			check(a[6:0] == 0, "burst alignment");
			repeat (20) @(posedge clk); #1;
			for (int b = 0; b < 16; b++) begin
				for (int k = 0; k < 8; k++) r_rd[k*8 +: 8] = mem[a + b*8 + k];
				r_rv = 1; r_rl = (b == 15); @(posedge clk); #1;
			end
			r_rv = 0; r_rl = 0;
		end
	end

	logic        px_we = 0, frame_end = 0, over, w_awv, w_awr = 0, w_wv, w_wr = 0, w_bv = 0, w_br, rreset = 1;
	logic [7:0]  px_x = 0, px_y = 0;
	logic [8:0]  px = 0;
	logic [31:0] frame = 0, abytes, w_awa;
	logic [63:0] w_wd;
	logic signed [15:0] audio = 0;
	ddr_recorder rec (.nes_clk(nclk), .reset(rreset), .enable(1'b1), .first(32'd2), .count(32'd3), .video_base(32'h100000), .audio_base(32'h80000), .video_mask(32'd1), .audio_mask(32'h3FF),
		.frame, .px_we, .px_x, .px_y, .px, .audio, .audio_bytes(abytes), .overflow(over), .clk, .rst_n, .awaddr(w_awa), .awvalid(w_awv),
		.awready(w_awr), .wdata(w_wd), .wvalid(w_wv), .wready(w_wr), .bvalid(w_bv), .bready(w_br));
	int writes = 0; bit awrap = 0;
	initial forever begin
		@(posedge clk);
		if (w_awv && w_wv) begin
			#1 for (int k = 0; k < 8; k++) mem[w_awa + k] = w_wd[k*8 +: 8];
			if (w_awa < 32'h100000) begin check(w_awa >= 32'h80000 && w_awa < 32'h80400, "audio ring"); if (writes > 100 && w_awa == 32'h80000) awrap = 1; end
			writes++; w_awr = 1; @(posedge clk); #1 w_awr = 0; w_wr = 1; @(posedge clk); #1 w_wr = 0;
			repeat (8) @(posedge clk); #1 w_bv = 1; @(posedge clk); #1 w_bv = 0;
		end
	end

	// ---- video
	logic [10:0] cx = 0; logic [9:0] cy = 700; logic [23:0] rgb;
	always_ff @(posedge pclk) begin
		cx <= cx == 1649 ? 0 : cx + 1;
		if (cx == 1649) cy <= cy == 749 ? 0 : cy + 1;
	end
	video_out video (.nes_clk(nclk), .px_we, .px_x, .px_y, .px, .frame_end, .clk(pclk), .cx, .cy, .rgb);
	function automatic [8:0] pat(input int f, x, y);
		return 9'(((x ^ y) + f) & 63);
	endfunction
	task automatic nes_frame(input int f);     // compressed blanking, real pixel rate
		for (int y = 0; y < 240; y++) for (int x = 0; x < 256; x++) begin
			@(posedge nclk); #1 px_we = 1; px_x = x; px_y = y; px = pat(f, x, y);
			@(posedge nclk); #1 px_we = 0; repeat (2) @(posedge nclk);
		end
		@(posedge nclk); #1 frame_end = 1; frame = frame + 1; @(posedge nclk); #1 frame_end = 0;
	endtask

	bit vdone = 0;
	initial begin : main
		for (int i = 0; i < LEN + 256; i++) mem[32'h1000 + i] = 8'((i * 7) ^ (i >> 8));
		repeat (10) @(posedge clk); #1 rst_n = 1;
		fork
			dog();
			begin : bus
				wr(32'h40010000, 16, 32'h11000000); wr(32'h40017FC0, 16, 32'h22000000); wr(32'h40021FFC, 1, 32'h33000000);
				wr(32'h40000004, 3, 32'h44000000);
				rd(32'h40000004, 3, 32'h44000000); rd(32'h40000040, 5, 32'hA0000000); rd(32'h40030010, 16, 32'hC0DE0004);
				check(prg[0] == 32'h11000000 && prg[15] == 32'h1100000F && prg[8191] == 32'h2200000F, "PRG window");
				check(chr[2047] == 32'h33000000, "CHR window");
				check(ctl[1] == 32'h44000000 && ctl[3] == 32'h44000002 && ctl[4] == 0, "control registers");
				$display("bus done, errors %0d", errors);
			end
			begin : replay
				run = 1;
				repeat (400) @(posedge nclk);
				for (int i = 0; i < LEN / 2; i++) begin
					@(posedge nclk); #1;
					check(rec_valid, $sformatf("replay empty at %0d", i));
					check(rec_data == {mem[32'h1001 + 2*i], mem[32'h1000 + 2*i]}, $sformatf("replay pair %0d", i));
					if (errors > 20) $finish;
					rec_pop = 1; @(posedge nclk); #1 rec_pop = 0; repeat (6) @(posedge nclk);
				end
				$display("replay done, errors %0d", errors);
				// restart from the beginning
				run = 0; repeat (100) @(posedge nclk); run = 1; repeat (400) @(posedge nclk); #1;
				check(rec_valid && rec_data == {mem[32'h1001], mem[32'h1000]}, "replay after restart");
			end
			begin : picture
				repeat (20) @(posedge nclk); #1 rreset = 0;
				for (int f = 0; f < 5; f++) nes_frame(f);
				repeat (300) @(posedge clk);
				for (int f = 2; f < 4; f++) for (int y = 0; y < 240; y++) for (int x = 0; x < 256; x++)
					check(mem[32'h100000 + (f - 2) * 65536 + y * 256 + x] == {2'b00, 6'(pat(f == 2 ? 4 : f, x, y))}, $sformatf("recorded f%0d %0d,%0d", f, x, y));
				check(writes >= 3 * 7680 && !over && abytes > 32'h400 && awrap, "recorder count");
				$display("recorder done, %0d writes, %0d audio bytes, errors %0d", writes, abytes, errors);
				// the newest frame is 4: scan one whole output frame
				while (!(cy == 749 && cx == 0)) @(posedge pclk);
				while (!(cy == 730 && cx == 100)) @(posedge pclk);
				while (cy != 0) @(posedge pclk);
				while (cy < 720) begin
					automatic int sx = int'(cx) - 1, sy = cy;     // rgb belongs to the previous cx
					if (sx >= 0 && sx < 1280) begin
						automatic logic [23:0] want = 0;
						if (sx >= 256 && sx < 1024) want = video.LUT[pat(4, (sx - 256) / 3, sy / 3) & 63];
						check(rgb == want, $sformatf("screen %0d,%0d got %h want %h", sx, sy, rgb, want));
						if (errors > 20) $finish;
					end
					@(posedge pclk); #1;
				end
				$display("screen done, errors %0d", errors);
			end
		join
		$display("%s (%0d errors)", errors ? "GLUE FAILED" : "GLUE PASSED", errors);
		$finish;
	end
	initial begin #130ms; $display("GLUE FAILED: timeout"); $finish; end
endmodule
