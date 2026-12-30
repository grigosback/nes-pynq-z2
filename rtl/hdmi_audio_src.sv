// SPDX-License-Identifier: GPL-3.0-or-later
// 48 kHz clock for the HDMI encoder made from the 74.25 MHz pixel clock, and the NES sample carried over to it.
module hdmi_audio_src (
	input  logic               pclk,
	input  logic               nes_clk,
	input  logic signed [15:0] nes_audio,
	output logic               clk_audio,
	output logic signed [15:0] audio
);
	// The clock toggles at 96 kHz: 74.25 MHz / 96 kHz = 12375 / 16.
	logic [14:0] acc = '0;
	logic        tog = 1'b0;
	always_ff @(posedge pclk)
		if (acc >= 15'(12375 - 16)) begin
			acc <= acc - 15'(12375 - 16);
			tog <= ~tog;
		end else
			acc <= acc + 15'd16;
	BUFG bufg (.I(tog), .O(clk_audio));

	// Refresh the held sample on the falling edge, half a period away from where it is taken.
	(* ASYNC_REG = "TRUE" *) logic [2:0] s = '0;
	logic signed [15:0] hold = '0;
	always_ff @(posedge nes_clk) begin
		s <= {s[1:0], tog};
		if (s[2] & ~s[1]) hold <= nes_audio;
	end
	always_ff @(posedge clk_audio) audio <= hold;
endmodule
