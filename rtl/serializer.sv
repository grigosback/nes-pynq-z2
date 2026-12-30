// SPDX-License-Identifier: GPL-3.0-or-later
// 10:1 TMDS serializers for 7-series, replacing the one that comes with third_party/hdmi (same ports).
module serializer #(
	parameter int  NUM_CHANNELS = 3,
	parameter real VIDEO_RATE = 0.0
) (
	input  logic                    clk_pixel,
	input  logic                    clk_pixel_x5,
	input  logic                    reset,
	input  logic [9:0]              tmds_internal [NUM_CHANNELS-1:0],
	output logic [2:0]              tmds,
	output logic                    tmds_clock
);
	wire [3:0] oq;
	assign tmds       = oq[2:0];
	assign tmds_clock = oq[3];
	for (genvar i = 0; i < 4; i++) begin : ch
		wire [9:0] d;
		wire       s1, s2;
		if (i < 3) assign d = tmds_internal[i];
		else       assign d = 10'b0000011111;
		OSERDESE2 #(.DATA_RATE_OQ("DDR"), .DATA_RATE_TQ("SDR"), .DATA_WIDTH(10), .SERDES_MODE("MASTER"), .TRISTATE_WIDTH(1)) m (
			.OQ(oq[i]), .CLK(clk_pixel_x5), .CLKDIV(clk_pixel), .RST(reset), .OCE(1'b1),
			.D1(d[0]), .D2(d[1]), .D3(d[2]), .D4(d[3]), .D5(d[4]), .D6(d[5]), .D7(d[6]), .D8(d[7]),
			.SHIFTIN1(s1), .SHIFTIN2(s2), .SHIFTOUT1(), .SHIFTOUT2(), .OFB(), .TQ(), .TFB(), .TBYTEOUT(),
			.T1(1'b0), .T2(1'b0), .T3(1'b0), .T4(1'b0), .TCE(1'b0), .TBYTEIN(1'b0));
		OSERDESE2 #(.DATA_RATE_OQ("DDR"), .DATA_RATE_TQ("SDR"), .DATA_WIDTH(10), .SERDES_MODE("SLAVE"), .TRISTATE_WIDTH(1)) s (
			.OQ(), .CLK(clk_pixel_x5), .CLKDIV(clk_pixel), .RST(reset), .OCE(1'b1),
			.D1(1'b0), .D2(1'b0), .D3(d[8]), .D4(d[9]), .D5(1'b0), .D6(1'b0), .D7(1'b0), .D8(1'b0),
			.SHIFTIN1(1'b0), .SHIFTIN2(1'b0), .SHIFTOUT1(s1), .SHIFTOUT2(s2), .OFB(), .TQ(), .TFB(), .TBYTEOUT(),
			.T1(1'b0), .T2(1'b0), .T3(1'b0), .T4(1'b0), .TCE(1'b0), .TBYTEIN(1'b0));
	end
endmodule
