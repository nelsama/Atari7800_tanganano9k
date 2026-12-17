// a7800_sys.sv : slim Atari 7800 console: MARIA, SALLY, TIA, RIOT and 4 KB RAM.
// The bus wiring follows Atari7800_MiSTer rtl/top.sv (MIT License, Copyright (c)
// 2019-2026 Jamie Blanks), without the BIOS, the 2600 cartridge mappers, the ARM,
// and the other sound chips (POKEY is in). 7800 mode only; the BIOS ROM is outside (use_bios, bios_sel, bios_data).
//
// clk_sys is the 14.318 MHz master (NTSC). "ce" stops the whole console (raster lock).
module a7800_sys (
	input  logic        clk_sys,
	input  logic        reset,
	input  logic        ce,

	// cartridge: address is valid while cart_rd; data must follow the address
	input  logic        pal,        // 313 lines, PAL palette (stable during reset)
	input  logic  [2:0] pokey_cfg,  // 0: POKEY at $4000-$7FFF, 1: at $0450, 2: $4000 also holds ROM (writes only)
	output logic [15:0] pokey_aud,
	input  logic        use_bios,   // boot through the BIOS; stable during reset
	output logic        bios_sel,
	output logic        cart_wr,     // one clk: the CPU writes cart_dout to cart_ab
	output logic  [7:0] cart_dout,
	input  logic  [7:0] bios_data,
	output logic [15:0] cart_ab,
	output logic        cart_rd,
	output logic        cart_cs,
	input  logic  [7:0] cart_data,

	// video (one pixel per ce_pix; YC = {chroma, luma})
	output logic  [7:0] yc,
	output logic        ce_pix,
	output logic        hblank,
	output logic        vblank,
	output logic        hsync,
	output logic        vsync,

	// audio: the two TIA channels, 4 bits each
	output logic  [3:0] audv0,
	output logic  [3:0] audv1,

	// inputs: RIOT ports and the TIA input pins (active low)
	input  logic  [7:0] PAin,
	input  logic  [7:0] PBin,
	input  logic  [3:0] idump,
	input  logic  [1:0] ilatch
);

	logic        NMI_n, maria_RDY, halt_n, maria_drive_AB, tia_RDY;
	logic [15:0] maria_AB_out, cpu_AB, AB, last_address;
	logic        cpu_released, maria_en, lock_ctrl, bios_en_b, tia_en, RW;
	logic  [1:0] ctrl_writes;
	logic  [7:0] read_DB, write_DB, open_bus, DB;
	logic  [7:0] tia_DB_out, riot_DB_out, maria_DB_out, ram0_DB_out, ram1_DB_out;
	logic  [7:0] tia_DB_oe, riot_DB_oe, maria_DB_oe;
	logic        cpu_DB_oe, cpu_AB_oe, cpu_RW_oe, cpu_rwn;
	logic        mclk0, mclk1, tia_clk_x2;
	logic        cs_ram0, cs_ram1, cs_tia, cs_riot, cs_maria;
	logic        pclk1, pclk0, pclk1_m, pclk0_m, pclk1_t, pclk0_t, pclk1_raw, pclk0_raw;
	logic        phase_source_tia, phase_edge_source_tia, phase_source_stable, phase_valid;

	// Reset: held long enough for the memory clears, released on a phase edge.
	localparam [18:0] RESET_MIN_CYCLES = 19'd286364;
	logic        reset_hold = 1'b1;
	logic [18:0] reset_count = RESET_MIN_CYCLES;
	wire         effective_reset = reset | reset_hold;
	always_ff @(posedge clk_sys) begin
		if (reset) begin
			reset_hold <= 1'b1;
			reset_count <= RESET_MIN_CYCLES;
		end else if (|reset_count) begin
			if (ce) reset_count <= reset_count - 19'd1;
		end else if (reset_hold && phase_source_stable && phase_valid && !phase_source_tia && pclk1) begin
			reset_hold <= 1'b0;
		end
	end

	logic tia_RDY_seen_high;
	always_ff @(posedge clk_sys) begin
		if (effective_reset)     tia_RDY_seen_high <= 1'b1;
		else if (!tia_RDY)       tia_RDY_seen_high <= 1'b0;
		else if (pclk1)          tia_RDY_seen_high <= 1'b1;
	end

	wire RDY = maria_RDY && tia_RDY && (~tia_en || tia_RDY_seen_high);
	wire cpu_halt_n = (ctrl_writes == 2'd2) ? halt_n : 1'b1;

	cpu_phase_controller phase_controller (
		.clk_sys, .request_tia(1'b0),
		.maria_phi1(pclk1_m), .maria_phi2(pclk0_m), .tia_phi1(pclk1_t), .tia_phi2(pclk0_t),
		.phi1(pclk1_raw), .phi2(pclk0_raw),
		.active_tia(phase_source_tia), .edge_source_tia(phase_edge_source_tia),
		.source_stable(phase_source_stable), .phase_valid(phase_valid)
	);

	// --- bus --------------------------------------------------------------
	wire cs_none = ~|{cs_ram0, cs_ram1, cs_tia, cs_riot, cs_maria};
	assign DB = cpu_DB_oe ? write_DB : read_DB;
	assign cart_ab = AB;
	assign bios_sel = !bios_en_b && AB[15];
	assign cart_wr = cs_none && !RW && pclk0;
	assign cart_dout = write_DB;
	// POKEY in the cartridge: a window at $4000-$7FFF and/or at $0450-$045F
	wire pk_4000 = pokey_cfg[0] && AB[15:14] == 2'b01;
	wire pk_450  = pokey_cfg[1] && AB[15:4] == 12'h045;
	wire pokey_cs = cs_none && !bios_sel && (pk_4000 || pk_450);
	wire pokey_rd = pokey_cs && !(pk_4000 && pokey_cfg[2]);      // ROM and POKEY share $4000: POKEY only takes writes
	assign cart_cs = cs_none && !bios_sel && !(pokey_cs && pokey_rd);
	assign cart_rd = cart_cs && RW && mclk1;

	always_ff @(posedge clk_sys) begin
		open_bus <= DB;
		last_address <= AB;
	end

	always_comb begin
		case ({cpu_AB_oe, maria_drive_AB})
			2'b00 : AB = last_address;
			2'b01 : AB = maria_AB_out;
			2'b10 : AB = cpu_AB;
			2'b11 : AB = cpu_AB & maria_AB_out;
		endcase
		RW = cpu_RW_oe ? cpu_rwn : 1'b1;

		read_DB = open_bus;
		if (RW) begin
			if (cs_ram0)  read_DB = ram0_DB_out;
			if (cs_ram1)  read_DB = ram1_DB_out;
			if (cs_tia)   read_DB = (tia_DB_out   & tia_DB_oe)   | (open_bus & ~tia_DB_oe);
			if (cs_riot)  read_DB = (riot_DB_out  & riot_DB_oe)  | (open_bus & ~riot_DB_oe);
			if (cs_maria) read_DB = (maria_DB_out & maria_DB_oe) | (open_bus & ~maria_DB_oe);
			if (cs_none && AB >= 16'h4000) read_DB = bios_sel ? bios_data : cart_data;
			if (pokey_rd) read_DB = pokey_dout;
		end
	end

	// --- RAM: two 2 KB chips -----------------------------------------------
	logic [7:0] ram0 [0:2047], ram1 [0:2047];
	always_ff @(posedge clk_sys) begin
		if (~RW & cs_ram0 & pclk0) ram0[AB[10:0]] <= write_DB;
		ram0_DB_out <= ram0[AB[10:0]];
		if (~RW & cs_ram1 & pclk0) ram1[AB[10:0]] <= write_DB;
		ram1_DB_out <= ram1[AB[10:0]];
	end

	// --- chips ------------------------------------------------------------
	logic maria_vblank_ex;

	maria maria_inst (
		.ce(ce || effective_reset), .mclk0, .mclk1, .tia_clk_x2,
		.AB_in(AB), .AB_out(maria_AB_out), .drive_AB(maria_drive_AB),
		.hide_border(1'b1), .bypass_bios(!use_bios), .PAL(pal),
		.d_in(DB), .DB_out(maria_DB_out), .DB_out_oe(maria_DB_oe),
		.reset(effective_reset), .clk_sys,
		.pclk0(pclk0_m), .pclk1(pclk1_m), .pclk2(pclk0),
		.RW, .maria_en, .YC(yc),
		.cs_ram0, .cs_ram1, .cs_riot, .cs_tia, .cs_maria,
		.NMI_n, .halt_n, .ready(maria_RDY),
		.vsync, .vblank, .vblank_ex(maria_vblank_ex), .hsync, .hblank
	);
	assign ce_pix = mclk1;

	M6502C cpu_inst (
		.pclk1(pclk1_raw), .pclk0(pclk0_raw), .phi1_ce(pclk1), .phi2_ce(pclk0),
		.clk_sys, .reset(effective_reset),
		.AB(cpu_AB), .DB_IN(read_DB), .DB_OUT(write_DB), .DB_OE(cpu_DB_oe),
		.AB_OE(cpu_AB_oe), .RW_OE(cpu_RW_oe), .RD(cpu_rwn),
		.IRQ_n(1'b1), .NMI_n, .RDY, .halt_n(cpu_halt_n), .is_halted(cpu_released)
	);

	ctrl_reg ctrl (
		.clk(clk_sys), .pclk0, .d_in(write_DB[3:0]), .cs(cs_tia), .latch_b(RW | lock_ctrl),
		.rst(effective_reset), .lock_out(lock_ctrl), .bypass_bios(!use_bios),
		.maria_en_out(maria_en), .bios_en_out(bios_en_b), .tia_en_out(tia_en),
		.writes(ctrl_writes), .tia_mode(1'b0)
	);

	logic [3:0] tia_i_out, tia_col, i_read;
	logic [2:0] tia_lum;

	TIA tia_inst (
		.clk(clk_sys), .ce(tia_clk_x2),
		.is_7800(~(phase_source_tia || phase_edge_source_tia)),
		.phi0(), .phi1(), .phi0_gen(pclk0_t), .phi1_gen(pclk1_t), .phi2(pclk0),
		.RW_n(RW), .rdy(tia_RDY),
		.addr({(AB[5] & tia_en), AB[4:0]}),
		.d_in(write_DB), .d_out(tia_DB_out), .d_out_oe(tia_DB_oe),
		.i(idump), .i_out(tia_i_out), .i4(ilatch[0]), .i5(ilatch[1]),
		.aud0(audv0), .aud1(audv1),
		.col(tia_col), .lum(tia_lum), .BLK_n(), .sync(),
		.cs0_n(~cs_tia), .cs2_n(~cs_tia), .rst(effective_reset),
		.video_ce(), .vblank(), .hblank(), .hgap(), .vsync(), .hsync(), .row(), .column(),
		.phi1_in(pclk1), .cart_ce(), .decomb(1'b0), .is_pal(), .stabilize(1'b0), .is_f1(),
		.paddle_read(i_read)
	);

	logic [7:0] pokey_dout;
	pokey_adapter pokey_inst (
		.CLK(clk_sys), .PHI1_EN(pclk1), .PHI2_EN(pclk0),
		.ADDR(AB[3:0]), .DATA_IN(write_DB), .WR_EN(!RW && pokey_cs), .RESET_N(!effective_reset),
		.keyboard_scan_enable(1'b0), .keyboard_scan(), .keyboard_response(2'b11),
		.POT_IN(8'h00), .SIO_IN1(1'b1), .SIO_IN2(1'b1), .SIO_IN3(1'b1),
		.DATA_OUT(pokey_dout), .CHANNEL_0_OUT(), .CHANNEL_1_OUT(), .CHANNEL_2_OUT(), .CHANNEL_3_OUT(),
		.AUD(pokey_aud), .IRQ_N_OUT(), .SIO_OUT1(), .SIO_OUT2(), .SIO_OUT3(),
		.SIO_CLOCKIN_IN(1'b1), .SIO_CLOCKIN_OUT(), .SIO_CLOCKIN_OE(), .SIO_CLOCKOUT(), .POT_RESET()
	);

	logic [7:0] PAout, PBout;
	M6532 riot_inst (
		.clk(clk_sys), .ce(pclk0), .res_n(~effective_reset),
		.ram_init(effective_reset), .ram_init_7800(1'b1),
		.addr(AB[6:0]), .RW_n(RW), .d_in(write_DB), .d_out(riot_DB_out),
		.RS_n(AB[9]), .IRQ_n(), .IRQ_n_oe(), .CS1(AB[7]), .CS2_n(~cs_riot),
		.PA_in(PAin), .PA_out(PAout), .PB_in(PBin), .PB_out(PBout), .oe(riot_DB_oe), .PA_read()
	);
endmodule
