// SPDX-License-Identifier: GPL-3.0-or-later
// Both controllers. In replay mode every strobe (1 then 0 written to $4016) takes the next recorded pair of
// bytes, exactly what the author's Mesen script does. Otherwise the pads follow the live inputs.
// Bytes are {A, B, Select, Start, Up, Down, Left, Right}, A first out.
module pad_replay (
	input  logic        clk,
	input  logic        reset,
	input  logic        replay,

	input  logic [7:0]  live1,
	input  logic [7:0]  live2,

	input  logic [15:0] rec_data,      // {pad 2, pad 1}
	input  logic        rec_valid,
	output logic        rec_pop,

	input  logic        strobe,        // OUT0
	input  logic [1:0]  oe,            // high while $4016 / $4017 is being read
	output logic [1:0]  d0,

	output logic [31:0] strobes,       // strobes since reset
	output logic        starved        // a strobe found no recorded data
);
	logic [7:0] sr1, sr2;
	logic       strobe_d;
	logic [1:0] oe_d;

	assign d0      = {sr2[7], sr1[7]};
	assign rec_pop = replay & ~reset & strobe_d & ~strobe & rec_valid;

	always_ff @(posedge clk) begin
		strobe_d <= strobe;
		oe_d     <= oe;
		if (reset) begin
			sr1 <= 8'd0;
			sr2 <= 8'd0;
			strobe_d <= 1'b0;
			oe_d     <= 2'b00;
			strobes  <= 32'd0;
			starved  <= 1'b0;
		end else if (strobe_d & ~strobe) begin
			strobes <= strobes + 32'd1;
			if (replay) begin
				{sr2, sr1} <= rec_valid ? rec_data : 16'd0;
				if (!rec_valid) starved <= 1'b1;
			end else
				{sr2, sr1} <= {live2, live1};
		end else begin
			// A read ends: shift. An official pad returns 1 after the eighth bit.
			if (oe_d[0] & ~oe[0]) sr1 <= {sr1[6:0], 1'b1};
			if (oe_d[1] & ~oe[1]) sr2 <= {sr2[6:0], 1'b1};
		end
	end
endmodule
