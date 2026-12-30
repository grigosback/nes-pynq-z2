// SPDX-License-Identifier: GPL-3.0-or-later
// Core sample (unsigned, 21.48 MHz) to signed 16-bit audio: average 64 clocks, then the console's own kind of
// filtering: a 13 kHz low-pass and a 50 Hz high-pass that also removes the DC level.
module nes_audio (
	input  logic               clk,
	input  logic               reset,
	input  logic [15:0]        sample,
	output logic signed [15:0] out
);
	logic [5:0]  n = '0;
	logic [21:0] acc = '0;
	logic [15:0] avg = '0;
	logic        tick = 1'b0;
	always_ff @(posedge clk) begin
		n    <= n + 6'd1;
		tick <= (n == 6'd63);
		if (n == 6'd63) begin
			avg <= 16'((acc + 22'(sample)) >> 6);
			acc <= '0;
		end else
			acc <= acc + 22'(sample);
	end

	logic signed [27:0] lp = '0;       // Q16.10
	logic signed [31:0] dc = '0;       // Q16.14
	wire  signed [27:0] x  = $signed({2'b00, avg, 10'd0});
	wire  signed [31:0] hp = (32'(lp) <<< 4) - dc;
	wire  signed [17:0] y  = 18'(hp >>> 13);   // gain 2: the cart halves the level
	always_ff @(posedge clk) begin
		if (reset) begin
			lp <= '0;
			dc <= '0;
			out <= '0;
		end else if (tick) begin
			lp  <= lp + ((x - lp) >>> 2);
			dc  <= dc + (hp >>> 10);
			out <= (y > 18'sd32767) ? 16'sh7FFF : (y < -18'sd32768) ? 16'sh8000 : y[15:0];
		end
	end
endmodule
