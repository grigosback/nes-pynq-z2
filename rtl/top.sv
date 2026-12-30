// SPDX-License-Identifier: GPL-3.0-or-later
// PYNQ-Z2 top: PS (DDR and JTAG access only, no software), NES, HDMI out.
//
// Control registers (0x4000_0000)                    Status registers (0x4000_0040)
//  00 [0] run [1] replay [2] NES-001 reset wiring     40 "NES1"
//     [3] record [4] OAM corruption [5] v. mirroring  44 frames since power-on
//     [10:8] CPU/PPU alignment [15:12] /RES point     48 controller strobes since power-on
//     [23:16] RAM fill                                4C [0] PLLs locked [1] starved [2] recorder overflow [3] paused [4] watchdog expired
//  04 recording base  08 recording length             50 recorded audio bytes
//  0C pause at frame (0: never)
//  10 record from frame  14 frames to record
//  18 video base  1C audio base   20 [7:0] pad 1 [15:8] pad 2
//  2C watchdog limit in 10 ns units (0: off)  30 heartbeat, change it to keep the console running
//  24 video ring: frames - 1  28 audio ring: bytes - 1 (powers of two; 0: no ring)
module top (
	inout  wire [14:0] DDR_addr,
	inout  wire [2:0]  DDR_ba,
	inout  wire        DDR_cas_n, DDR_ck_n, DDR_ck_p, DDR_cke, DDR_cs_n,
	inout  wire [3:0]  DDR_dm,
	inout  wire [31:0] DDR_dq,
	inout  wire [3:0]  DDR_dqs_n, DDR_dqs_p,
	inout  wire        DDR_odt, DDR_ras_n, DDR_reset_n, DDR_we_n,
	inout  wire        FIXED_IO_ddr_vrn, FIXED_IO_ddr_vrp,
	inout  wire [53:0] FIXED_IO_mio,
	inout  wire        FIXED_IO_ps_clk, FIXED_IO_ps_porb, FIXED_IO_ps_srstb,

	output wire        hdmi_out_clk_p, hdmi_out_clk_n,
	output wire [2:0]  hdmi_out_data_p, hdmi_out_data_n,
	input  wire [3:0]  btn,
	input  wire [1:0]  sw,
	output wire [3:0]  led
);
	// ------------------------------------------------------------ PS
	wire         clk100, rst_n;
	wire  [31:0] gp_awaddr, gp_araddr, gp_wdata, gp_rdata;
	wire  [11:0] gp_awid, gp_arid, gp_bid, gp_rid;
	wire  [3:0]  gp_arlen, gp_wstrb;
	wire         gp_awvalid, gp_awready, gp_arvalid, gp_arready, gp_wvalid, gp_wready, gp_wlast;
	wire         gp_bvalid, gp_bready, gp_rvalid, gp_rready, gp_rlast;
	wire  [31:0] hp_araddr, hp_awaddr;
	wire  [63:0] hp_rdata, hp_wdata;
	wire         hp_arvalid, hp_arready, hp_rvalid, hp_rready, hp_rlast;
	wire         hp_awvalid, hp_awready, hp_wvalid, hp_wready, hp_bvalid, hp_bready;

	zynq_ps ps (
		.M_AXI_GP0_ACLK(clk100),
		.M_AXI_GP0_AWADDR(gp_awaddr), .M_AXI_GP0_AWID(gp_awid), .M_AXI_GP0_AWVALID(gp_awvalid), .M_AXI_GP0_AWREADY(gp_awready),
		.M_AXI_GP0_AWLEN(), .M_AXI_GP0_AWSIZE(), .M_AXI_GP0_AWBURST(), .M_AXI_GP0_AWLOCK(), .M_AXI_GP0_AWCACHE(),
		.M_AXI_GP0_AWPROT(), .M_AXI_GP0_AWQOS(),
		.M_AXI_GP0_WDATA(gp_wdata), .M_AXI_GP0_WSTRB(gp_wstrb), .M_AXI_GP0_WLAST(gp_wlast), .M_AXI_GP0_WVALID(gp_wvalid),
		.M_AXI_GP0_WREADY(gp_wready), .M_AXI_GP0_WID(),
		.M_AXI_GP0_BID(gp_bid), .M_AXI_GP0_BRESP(2'b00), .M_AXI_GP0_BVALID(gp_bvalid), .M_AXI_GP0_BREADY(gp_bready),
		.M_AXI_GP0_ARADDR(gp_araddr), .M_AXI_GP0_ARID(gp_arid), .M_AXI_GP0_ARLEN(gp_arlen), .M_AXI_GP0_ARVALID(gp_arvalid),
		.M_AXI_GP0_ARREADY(gp_arready), .M_AXI_GP0_ARSIZE(), .M_AXI_GP0_ARBURST(), .M_AXI_GP0_ARLOCK(),
		.M_AXI_GP0_ARCACHE(), .M_AXI_GP0_ARPROT(), .M_AXI_GP0_ARQOS(),
		.M_AXI_GP0_RDATA(gp_rdata), .M_AXI_GP0_RID(gp_rid), .M_AXI_GP0_RRESP(2'b00), .M_AXI_GP0_RLAST(gp_rlast),
		.M_AXI_GP0_RVALID(gp_rvalid), .M_AXI_GP0_RREADY(gp_rready),

		.S_AXI_HP0_ACLK(clk100),
		.S_AXI_HP0_ARADDR(hp_araddr), .S_AXI_HP0_ARVALID(hp_arvalid), .S_AXI_HP0_ARREADY(hp_arready), .S_AXI_HP0_ARLEN(4'd15),
		.S_AXI_HP0_ARSIZE(3'd3), .S_AXI_HP0_ARBURST(2'b01), .S_AXI_HP0_ARID(6'd0), .S_AXI_HP0_ARLOCK(2'b00),
		.S_AXI_HP0_ARCACHE(4'b0011), .S_AXI_HP0_ARPROT(3'b000), .S_AXI_HP0_ARQOS(4'd0),
		.S_AXI_HP0_RDATA(hp_rdata), .S_AXI_HP0_RVALID(hp_rvalid), .S_AXI_HP0_RREADY(hp_rready), .S_AXI_HP0_RLAST(hp_rlast),
		.S_AXI_HP0_RID(), .S_AXI_HP0_RRESP(),
		.S_AXI_HP0_AWADDR(hp_awaddr), .S_AXI_HP0_AWVALID(hp_awvalid), .S_AXI_HP0_AWREADY(hp_awready), .S_AXI_HP0_AWLEN(4'd0),
		.S_AXI_HP0_AWSIZE(3'd3), .S_AXI_HP0_AWBURST(2'b01), .S_AXI_HP0_AWID(6'd0), .S_AXI_HP0_AWLOCK(2'b00),
		.S_AXI_HP0_AWCACHE(4'b0011), .S_AXI_HP0_AWPROT(3'b000), .S_AXI_HP0_AWQOS(4'd0),
		.S_AXI_HP0_WDATA(hp_wdata), .S_AXI_HP0_WVALID(hp_wvalid), .S_AXI_HP0_WREADY(hp_wready), .S_AXI_HP0_WLAST(1'b1),
		.S_AXI_HP0_WSTRB(8'hFF), .S_AXI_HP0_WID(6'd0),
		.S_AXI_HP0_BVALID(hp_bvalid), .S_AXI_HP0_BREADY(hp_bready), .S_AXI_HP0_BID(), .S_AXI_HP0_BRESP(),
		.S_AXI_HP0_RCOUNT(), .S_AXI_HP0_WCOUNT(), .S_AXI_HP0_RACOUNT(), .S_AXI_HP0_WACOUNT(),
		.S_AXI_HP0_RDISSUECAP1_EN(1'b0), .S_AXI_HP0_WRISSUECAP1_EN(1'b0),

		.FCLK_CLK0(clk100), .FCLK_RESET0_N(rst_n),
		.MIO(FIXED_IO_mio), .DDR_CAS_n(DDR_cas_n), .DDR_CKE(DDR_cke), .DDR_Clk_n(DDR_ck_n), .DDR_Clk(DDR_ck_p),
		.DDR_CS_n(DDR_cs_n), .DDR_DRSTB(DDR_reset_n), .DDR_ODT(DDR_odt), .DDR_RAS_n(DDR_ras_n), .DDR_WEB(DDR_we_n),
		.DDR_BankAddr(DDR_ba), .DDR_Addr(DDR_addr), .DDR_VRN(FIXED_IO_ddr_vrn), .DDR_VRP(FIXED_IO_ddr_vrp),
		.DDR_DM(DDR_dm), .DDR_DQ(DDR_dq), .DDR_DQS_n(DDR_dqs_n), .DDR_DQS(DDR_dqs_p),
		.PS_SRSTB(FIXED_IO_ps_srstb), .PS_CLK(FIXED_IO_ps_clk), .PS_PORB(FIXED_IO_ps_porb)
	);

	// ------------------------------------------------------------ clocks from the PS 100 MHz
	wire nes_u, nes_clk, nes_fb, nes_lock, pix_u, pclk, pix5_u, pclk5, pix_fb, pix_lock;
	// 100 / 2 * 23.625 / 55 = 21.477273 MHz (945/44, the NTSC master clock)
	MMCME2_BASE #(.CLKIN1_PERIOD(10.0), .DIVCLK_DIVIDE(2), .CLKFBOUT_MULT_F(23.625), .CLKOUT1_DIVIDE(55)) mmcm_nes (
		.CLKIN1(clk100), .CLKFBIN(nes_fb), .CLKFBOUT(nes_fb), .CLKOUT1(nes_u), .LOCKED(nes_lock), .RST(~rst_n), .PWRDWN(1'b0),
		.CLKOUT0(), .CLKOUT0B(), .CLKOUT1B(), .CLKOUT2(), .CLKOUT2B(), .CLKOUT3(), .CLKOUT3B(), .CLKOUT4(), .CLKOUT5(),
		.CLKOUT6(), .CLKFBOUTB());
	// 100 / 5 * 37.125 = 742.5 MHz: / 10 = 74.25, / 2 = 371.25
	MMCME2_BASE #(.CLKIN1_PERIOD(10.0), .DIVCLK_DIVIDE(5), .CLKFBOUT_MULT_F(37.125), .CLKOUT1_DIVIDE(10), .CLKOUT2_DIVIDE(2)) mmcm_pix (
		.CLKIN1(clk100), .CLKFBIN(pix_fb), .CLKFBOUT(pix_fb), .CLKOUT1(pix_u), .CLKOUT2(pix5_u), .LOCKED(pix_lock), .RST(~rst_n),
		.PWRDWN(1'b0), .CLKOUT0(), .CLKOUT0B(), .CLKOUT1B(), .CLKOUT2B(), .CLKOUT3(), .CLKOUT3B(), .CLKOUT4(), .CLKOUT5(),
		.CLKOUT6(), .CLKFBOUTB());
	BUFG b0 (.I(nes_u), .O(nes_clk));
	BUFG b1 (.I(pix_u), .O(pclk));
	BUFG b2 (.I(pix5_u), .O(pclk5));

	// ------------------------------------------------------------ registers
	logic [31:0] ctl [16], sts [16];
	logic [12:0] mem_addr;
	logic [31:0] mem_wdata, ram_q;
	logic [3:0]  prg_we, chr_we;
	axi_regs regs (.clk(clk100), .rst_n, .awaddr(gp_awaddr), .araddr(gp_araddr), .wdata(gp_wdata), .awid(gp_awid), .arid(gp_arid),
		.arlen(gp_arlen), .wstrb(gp_wstrb), .awvalid(gp_awvalid), .arvalid(gp_arvalid), .wvalid(gp_wvalid), .wlast(gp_wlast),
		.bready(gp_bready), .rready(gp_rready), .awready(gp_awready), .arready(gp_arready), .wready(gp_wready), .bvalid(gp_bvalid),
		.rvalid(gp_rvalid), .rlast(gp_rlast), .bid(gp_bid), .rid(gp_rid), .rdata(gp_rdata),
		.ctl, .sts, .mem_addr, .mem_wdata, .prg_we, .chr_we, .ram_q);

	logic go, expired;
	watchdog wdog (.clk(clk100), .run(ctl[0][0]), .limit(ctl[11]), .beat(ctl[12]), .go, .expired);

	// ------------------------------------------------------------ NES
	// `run` starts the reader at once and the console 8192 clocks later, when the FIFO is full and the RAM clear.
	(* ASYNC_REG = "TRUE" *) logic [2:0] run_s = '0;
	logic [13:0] boot = '0;
	logic        cold = 1'b1;
	(* ASYNC_REG = "TRUE" *) logic [5:0] b_s1 = '0, b_s2 = '0;
	always_ff @(posedge nes_clk) begin
		run_s <= {run_s[1:0], go};
		if (!run_s[2])      boot <= '0;
		else if (!boot[13]) boot <= boot + 14'd1;
		cold <= ~boot[13];
		b_s1 <= {sw, btn};
		b_s2 <= b_s1;
	end

	logic        px_we, frame_end, rec_valid, rec_pop, starved, paused, rec_over;
	logic [7:0]  px_x, px_y;
	logic [8:0]  px;
	logic [15:0] rec_data;
	logic [31:0] frame, strobes, abytes;
	logic signed [15:0] audio;
	// Board buttons play the game when no recording runs: BTN3 left, BTN2 right, BTN1 B, BTN0 A, SW0 Start, SW1 down.
	wire [7:0] board_pad = {b_s2[0], b_s2[1], 1'b0, b_s2[4], 1'b0, b_s2[5], b_s2[3], b_s2[2]};

	nes_system nes (.clk(nes_clk), .cold, .nes_wiring(ctl[0][2]), .align(ctl[0][10:8]), .res_point(ctl[0][15:12]),
		.oam_corrupt(ctl[0][4]), .vmirror(ctl[0][5]), .ram_fill(ctl[0][23:16]), .pause_frame(ctl[3]), .replay(ctl[0][1]),
		.live1(board_pad | ctl[8][7:0]), .live2(ctl[8][15:8]), .rec_data, .rec_valid, .rec_pop,
		.host_clk(clk100), .host_addr(mem_addr), .host_wdata(mem_wdata), .host_prg_we(prg_we), .host_chr_we(chr_we), .host_ram_q(ram_q),
		.px_we, .px_x, .px_y, .px, .frame_end, .frame, .audio, .strobes, .starved, .paused);

	ddr_reader reader (.clk(clk100), .run(go & ctl[0][1]), .base(ctl[1]), .len(ctl[2]), .araddr(hp_araddr), .arvalid(hp_arvalid),
		.arready(hp_arready), .rdata(hp_rdata), .rvalid(hp_rvalid), .rlast(hp_rlast), .rready(hp_rready),
		.nes_clk, .rec_data, .rec_valid, .rec_pop);

	ddr_recorder recorder (.nes_clk, .reset(cold), .enable(ctl[0][3]), .first(ctl[4]), .count(ctl[5]), .video_base(ctl[6]),
		.audio_base(ctl[7]), .video_mask(ctl[9]), .audio_mask(ctl[10]), .frame, .px_we, .px_x, .px_y, .px, .audio, .audio_bytes(abytes), .overflow(rec_over),
		.clk(clk100), .rst_n, .awaddr(hp_awaddr), .awvalid(hp_awvalid), .awready(hp_awready), .wdata(hp_wdata), .wvalid(hp_wvalid),
		.wready(hp_wready), .bvalid(hp_bvalid), .bready(hp_bready));

	logic [98:0] st;
	bus_sync #(99) st_sync (.src_clk(nes_clk), .src({starved, rec_over, paused, abytes, strobes, frame}), .dst_clk(clk100), .dst(st));
	(* ASYNC_REG = "TRUE" *) logic [1:0] lk1 = '0, lk2 = '0;
	always_ff @(posedge clk100) {lk2, lk1} <= {lk1, pix_lock, nes_lock};
	always_comb begin
		for (int i = 0; i < 16; i++) sts[i] = 32'd0;
		sts[0] = 32'h4E455331;
		sts[1] = st[31:0];
		sts[2] = st[63:32];
		sts[3] = {27'd0, expired, st[96], st[97], st[98], &lk2};
		sts[4] = st[95:64];
	end

	// ------------------------------------------------------------ HDMI
	logic [10:0] cx;
	logic [9:0]  cy;
	logic [23:0] rgb;
	logic        clk_audio, tmds_clk;
	logic [2:0]  tmds;
	logic signed [15:0] aud48;
	logic [15:0] aud_lr [1:0];
	assign aud_lr[0] = aud48;
	assign aud_lr[1] = aud48;
	(* ASYNC_REG = "TRUE" *) logic [3:0] prst = '1;
	always_ff @(posedge pclk or negedge pix_lock)
		if (!pix_lock) prst <= '1;
		else           prst <= {prst[2:0], 1'b0};

	video_out video (.nes_clk, .px_we, .px_x, .px_y, .px, .frame_end, .clk(pclk), .cx, .cy, .rgb);
	hdmi_audio_src asrc (.pclk, .nes_clk, .nes_audio(audio), .clk_audio, .audio(aud48));
	hdmi #(.VIDEO_ID_CODE(4), .VIDEO_REFRESH_RATE(60.0), .AUDIO_RATE(48000), .AUDIO_BIT_WIDTH(16),
		.VENDOR_NAME({"NES", 40'd0}), .PRODUCT_DESCRIPTION({"NES on PYNQ-Z2", 16'd0}), .SOURCE_DEVICE_INFORMATION(8'h08)) enc (
		.clk_pixel_x5(pclk5), .clk_pixel(pclk), .clk_audio, .reset(prst[3]), .rgb, .audio_sample_word(aud_lr),
		.tmds, .tmds_clock(tmds_clk), .cx, .cy, .frame_width(), .frame_height(), .screen_width(), .screen_height());
	OBUFDS ob0 (.I(tmds[0]), .O(hdmi_out_data_p[0]), .OB(hdmi_out_data_n[0]));
	OBUFDS ob1 (.I(tmds[1]), .O(hdmi_out_data_p[1]), .OB(hdmi_out_data_n[1]));
	OBUFDS ob2 (.I(tmds[2]), .O(hdmi_out_data_p[2]), .OB(hdmi_out_data_n[2]));
	OBUFDS obc (.I(tmds_clk), .O(hdmi_out_clk_p), .OB(hdmi_out_clk_n));

	// LED0 clocks locked, LED1 console running, LED2 blinks once a second with the frames, LED3 trouble
	assign led = {st[98] | st[97], st[5], ~cold, &lk2};
endmodule
