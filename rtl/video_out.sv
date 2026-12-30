// SPDX-License-Identifier: GPL-3.0-or-later
// Triple-buffered 256x240 picture to 720p60 RGB, tripled and centred. The NES makes 60.0988 frames a second,
// so one frame is dropped about every ten seconds and nothing ever tears.
module video_out (
	input  logic        nes_clk,
	input  logic        px_we,
	input  logic [7:0]  px_x,
	input  logic [7:0]  px_y,
	input  logic [8:0]  px,
	input  logic        frame_end,

	input  logic        clk,           // 74.25 MHz
	input  logic [10:0] cx,
	input  logic [9:0]  cy,
	output logic [23:0] rgb
);
	(* ram_style = "block" *) logic [8:0] fb [3*65536];

	// ---- NES side: write buffer wb, publish it as the latest at the end of each frame
	logic [1:0] wb = 2'd0, latest = 2'd2;
	(* ASYNC_REG = "TRUE" *) logic [1:0] rb_s1 = 2'd1, rb_s2 = 2'd1;
	logic [1:0] rb = 2'd1;             // buffer on screen, owned by the pixel clock
	always_ff @(posedge nes_clk) begin
		rb_s1 <= rb;
		rb_s2 <= rb_s1;
		if (px_we) fb[{wb, px_y, px_x}] <= px;
		if (frame_end) begin
			latest <= wb;
			// any buffer that is neither the new latest nor on screen
			if      (wb != 2'd0 && rb_s2 != 2'd0) wb <= 2'd0;
			else if (wb != 2'd1 && rb_s2 != 2'd1) wb <= 2'd1;
			else                                  wb <= 2'd2;
		end
	end

	// ---- pixel side
	(* ASYNC_REG = "TRUE" *) logic [1:0] l1 = 2'd2, l2 = 2'd2;
	logic [1:0] l3 = 2'd2;
	localparam int X0 = 256 - 3;       // the encoder expects rgb one clock after cx; this path takes four
	logic [7:0] nx = '0, ny = '0;
	logic [1:0] sx = '0, sy = '0;
	logic       vis = 1'b0;
	wire        hvis = (cx >= 11'(X0)) && (cx < 11'(X0 + 768));
	always_ff @(posedge clk) begin
		l1 <= latest; l2 <= l1; l3 <= l2;
		if (cy == 10'd730 && cx == 11'd0 && l2 == l3) rb <= l3;
		vis <= hvis && (cy < 10'd720);
		if (cx == 11'(X0)) begin
			nx <= '0; sx <= '0;
		end else if (hvis) begin
			sx <= (sx == 2'd2) ? 2'd0 : sx + 2'd1;
			if (sx == 2'd2) nx <= nx + 8'd1;
		end
		if (cx == 11'd1200) begin
			if (cy >= 10'd720) begin
				ny <= '0; sy <= '0;
			end else begin
				sy <= (sy == 2'd2) ? 2'd0 : sy + 2'd1;
				if (sy == 2'd2) ny <= ny + 8'd1;
			end
		end
	end

	logic [8:0]  q1, q2;
	logic        v1, v2;
	logic [23:0] pal;
	always_ff @(posedge clk) begin
		q1 <= fb[{rb, ny, nx}];
		q2 <= q1;
		{v2, v1} <= {v1, vis};
		rgb <= v2 ? pal : 24'd0;
	end

	// "Kitrinx 34" palette from NES_MiSTer, and its emphasis: a component that is not emphasised loses
	// about a quarter.
	localparam logic [23:0] LUT [64] = '{
		'h666666, 'h01247B, 'h1B1489, 'h39087C, 'h520257, 'h5C0725, 'h571300, 'h472300,
		'h2D3300, 'h0E4000, 'h004500, 'h004124, 'h003456, 'h000000, 'h000000, 'h000000,
		'hADADAD, 'h2759C9, 'h4845DB, 'h6F34CA, 'h922B9B, 'hA1305A, 'h9B4018, 'h885400,
		'h686700, 'h3E7A00, 'h1B8213, 'h0D7C57, 'h136C99, 'h000000, 'h000000, 'h000000,
		'hFFFFFF, 'h78ABFF, 'h9897FF, 'hC086FF, 'hE27DEF, 'hF281AF, 'hED916D, 'hDBA43B,
		'hBDB825, 'h92CB33, 'h6DD463, 'h5ECEA8, 'h65BEEA, 'h525252, 'h000000, 'h000000,
		'hFFFFFF, 'hCADBFF, 'hD8D2FF, 'hE7CCFF, 'hF4C9F9, 'hFACBDF, 'hF7D2C4, 'hEEDAAF,
		'hE1E3A5, 'hD0EBAB, 'hC2EEBF, 'hBDEBDB, 'hC0E4F7, 'hB8B8B8, 'h000000, 'h000000};
	wire [23:0] c = LUT[q2[5:0]];
	wire [2:0]  e = q2[8:6];
	wire        dim_r = |e[2:1], dim_g = e[2] | e[0], dim_b = |e[1:0];
	assign pal = {c[23:16] - (dim_r ? {2'b0, c[23:18]} : 8'd0),
	              c[15:8]  - (dim_g ? {2'b0, c[15:10]} : 8'd0),
	              c[7:0]   - (dim_b ? {2'b0, c[7:2]}   : 8'd0)};
endmodule
