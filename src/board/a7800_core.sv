// a7800_core.sv : 21.6 MHz domain: console, raster lock, cartridge in PSRAM and, for now,
// a 16 KB test cartridge copied from block RAM to PSRAM at power on.
//
// The HDMI raster is the master: line_t toggles every two HDMI lines (1372.8 clk) and
// the console needs 908 enabled cycles per line. It runs on every clk in which its data
// is ready (21.6 MHz bursts) and stops at the start of each visible part until the tick
// has arrived, so the average is one console line per tick (14.3 MHz; real 14.318).
// line_f marks the tick that starts visible line 1.
//
// Menu mode (power on, S2, UART "m"): the SD loader menu (menu/) runs from block RAM at
// $C000-$FFFF and sees these registers at $4000:
//   0 W send SPI byte            R last byte received
//   1 W bit 0 CS (1 = high), bit 1 fast clock     R bit 7 SPI / copy busy
//   2 3 4 W PSRAM byte address, low / mid / high
//   5 W copy 512 SPI bytes to PSRAM; the address increments
//   8 W mapper: 0 flat, 1 SuperGame, 2 SuperGame with a fixed bank at $4000 (144 KB),
//             3 Activision (128 KB, 8 KB banks), 4 Absolute (64 KB)
//   9 W bank mask
//   A W leave the menu: reset and run the game
//   C W POKEY: bit 0 at $4000, bit 1 at $0450, bit 2 ROM at $4000 too
//   D W bit 0 = 1: 16 KB of cartridge RAM at $4000 (SuperGame RAM)
//   B W bit 0 = 1: the game is PAL (313 lines, 50 Hz; the HDMI mode follows)
//
// The cartridge is in PSRAM behind an 8 KB direct-mapped cache of 16-bit words. SALLY
// samples the bus half a CPU cycle after the address, which the PSRAM alone cannot
// meet, so the console is frozen (ce = 0) until the word is there.
`include "rom_cfg.vh"

module a7800_core (
	input  logic        clk,
	input  logic        reset,

	input  logic        line_t,        // from the pixel clock domain
	input  logic        line_f,

	input  logic  [7:0] PAin,
	input  logic  [7:0] PBin,
	input  logic  [3:0] idump,
	input  logic  [1:0] ilatch,
	input  logic        bios_req,      // held during reset: games start through the BIOS
	input  logic        to_menu,
	output logic        menu,
	output logic        sd_busy,
	output logic        sd_sck, sd_cmd, sd_cs,
	input  logic        sd_dat0,

	output logic        lb_we,         // line buffer: {line[0], x}
	output logic  [9:0] lb_addr,
	output logic  [7:0] lb_data,

	output logic [15:0] sample,        // unsigned audio
	output logic        locked,
	output logic        pal,           // the game's region (NTSC in the menu)

	// PSRAM die 0: a change of t0 starts an access
	output logic        t0,
	output logic        we0,
	output logic [21:0] a0,
	output logic  [7:0] d0,
	input  logic [15:0] w0
);

	// --- raster lock ---------------------------------------------------------
	logic [3:0] lt = 0;
	logic [1:0] lf = 0;
	always_ff @(posedge clk) begin
		lt <= {lt[2:0], line_t};
		lf <= {lf[0], line_f};
	end
	wire tick = lt[3] != lt[2];

	logic       ce_pix, hblank, vblank, hb_d = 0;
	logic [7:0] yc;
	logic       wait_line = 0, pending = 0, pending_f = 0, lock_ok = 0;
	logic [8:0] line = 0;                // visible line of the console, 0 = first
	wire        line_start = hb_d && !hblank;
	wire        need_frame = !vblank && line == (pal ? 9'd2 : 9'd1);   // first line shown (see a7800_hdmi)

	logic       con_reset = 1'b1;
	wire        run = !wait_line;
	logic       mem_ready;
	wire        ce  = run && mem_ready;

	always_ff @(posedge clk) begin
		hb_d <= hblank;
		if (tick) begin
			pending <= 1'b1;
			pending_f <= lf[1];
		end
		if (line_start) begin
			if (pending && (!need_frame || pending_f)) begin
				pending <= tick;
				if (need_frame) lock_ok <= 1'b1;
			end else begin
				wait_line <= 1'b1;
				if (need_frame && pending) begin
					pending <= tick;       // not the frame tick: drop it
					lock_ok <= 1'b0;
				end
			end
		end
		if (wait_line && pending) begin
			pending <= tick;
			if (!need_frame || pending_f) begin
				wait_line <= 1'b0;
				if (need_frame) lock_ok <= 1'b1;
			end
		end
		if (con_reset) begin
			wait_line <= 1'b0;
			lock_ok <= 1'b0;
		end
	end
	assign locked = lock_ok;

	// --- line buffer ---------------------------------------------------------
	logic [8:0] x = 0;
	logic       had_pix = 0;
	always_ff @(posedge clk) begin
		lb_we <= 1'b0;
		if (ce_pix && !hblank && !vblank) begin
			lb_we <= x < 9'd320;
			lb_addr <= {line[0], x};
			lb_data <= yc;
			if (x < 9'd320) x <= x + 9'd1;
			had_pix <= 1'b1;
		end
		if (ce_pix && hblank) begin
			x <= 0;
			if (had_pix) line <= line + 9'd1;
			had_pix <= 1'b0;
		end
		if (vblank) line <= 0;
	end

	// --- menu / game -------------------------------------------------------------
	logic launch = 0;
	logic [7:0] rcnt = 0;
	initial menu = 1'b1;
	always_ff @(posedge clk) begin
		if (reset || to_menu) menu <= 1'b1;
		else if (launch) menu <= 1'b0;
		if (reset || to_menu || launch) rcnt <= 0;
		else if (!rcnt[7]) rcnt <= rcnt + 8'd1;
		con_reset <= !rcnt[7];
	end

	logic [15:0] cart_ab;
	logic        cart_rd, cart_cs, cart_wr;
	logic  [7:0] cart_dout;

	// menu program (and its font), 16 KB at $C000
	logic [7:0] menu_rom [0:16383];
	initial $readmemh(`MENU_HEX, menu_rom);
	logic [7:0] menu_q;
	always_ff @(posedge clk) menu_q <= menu_rom[cart_ab[13:0]];

	// --- BIOS (NTSC, 4 KB, mirrored over $8000-$FFFF while INPTCTRL enables it) ---
	// It only starts cartridges with a valid signature.
	logic [7:0] bios_rom [0:4095];
	initial $readmemh(`BIOS_HEX, bios_rom);
	logic [7:0] bios_q;
	logic       bios_sel;
	logic       bios_on = 0;
	always_ff @(posedge clk) begin
		bios_q <= bios_rom[cart_ab[11:0]];
		if (reset) bios_on <= bios_req && `HAS_BIOS;
	end
	logic [2:0] pokey_game = 0;
	logic ram_game = 0;
	logic pal_game = 0;
	assign pal = pal_game && !menu;
	wire use_bios = bios_on && !menu && !pal_game;     // the PAL BIOS is not included

	// --- loader registers and SD ---------------------------------------------------
	wire         reg_w = cart_wr && menu && cart_ab[15:14] == 2'b01;
	logic        fast = 0, spi_go = 0, dma = 0, dma_wr = 0;
	logic  [7:0] spi_tx = 8'hFF, dma_d;
	logic  [9:0] dcnt;
	logic [21:0] dma_a;
	logic  [2:0] mapper = 0;
	logic  [3:0] bmask = 0, bank = 0;
	logic        spi_busy, spi_done;
	logic  [7:0] spi_rx;
	logic        cs = 1;
	assign sd_cs = cs;
	assign sd_busy = dma;
	always_ff @(posedge clk) begin
		spi_go <= 0; launch <= 0; dma_wr <= 0;
		if (dma_wr) dma_a <= dma_a + 22'd1;
		if (con_reset) begin
			cs <= 1; fast <= 0; dma <= 0; bank <= 0;
		end else begin
			if (reg_w) case (cart_ab[3:0])
				4'h0: begin spi_tx <= cart_dout; spi_go <= 1; end
				4'h1: {fast, cs} <= cart_dout[1:0];
				4'h2: dma_a[7:0] <= cart_dout;
				4'h3: dma_a[15:8] <= cart_dout;
				4'h4: dma_a[21:16] <= cart_dout[5:0];
				4'h5: begin dma <= 1; dcnt <= 0; spi_tx <= 8'hFF; spi_go <= 1; end
				4'h8: mapper <= cart_dout[2:0];
				4'h9: bmask <= cart_dout[3:0];
				4'hA: launch <= 1;
				4'hB: pal_game <= cart_dout[0];
				4'hC: pokey_game <= cart_dout[2:0];
				4'hD: ram_game <= cart_dout[0];
				default: ;
			endcase
			// SuperGame: a write to $8000-$BFFF selects the 16 KB bank seen there
			if (cart_wr && !menu) begin
				if (mapper == 3'd1 || mapper == 3'd2) begin
					if (cart_ab[15:14] == 2'b10) bank <= cart_dout[3:0] & bmask;     // SuperGame: write to $8000-$BFFF
				end else if (mapper == 3'd3) begin
					if (cart_ab[15:4] == 12'hFF8) bank <= {1'b0, cart_ab[2:0]};      // Activision: write to $FF80-$FF8F
				end else if (mapper == 3'd4) begin
					if (cart_ab[15]) bank <= {2'b00, cart_dout[1:0]};                // Absolute: write to $8000-$FFFF
				end
			end
			if (dma && spi_done) begin
				dma_wr <= 1; dma_d <= spi_rx;
				dcnt <= dcnt + 10'd1;
				if (dcnt == 10'd511) dma <= 0;
				else spi_go <= 1;
			end
		end
	end
	a7800_spi u_spi(.clk(clk), .go(spi_go), .fast(fast), .tx(spi_tx), .rx(spi_rx),
		.busy(spi_busy), .done(spi_done), .sck(sd_sck), .mosi(sd_cmd), .miso(sd_dat0));
	logic [7:0] reg_q;
	always_ff @(posedge clk)
		reg_q <= cart_ab[0] ? {spi_busy | spi_go | dma, 7'd0} : spi_rx;

	// --- cartridge cache and PSRAM port ---------------------------------------------
	logic [15:0] ab_q = 0;
	logic  [7:0] cdata_lo [0:4095];       // index ab[12:1]
	logic  [7:0] cdata_hi [0:4095];
	logic  [5:0] ctag  [0:4095];          // {valid, PSRAM address 17:13}
	logic  [7:0] lo_q, hi_q;
	wire  [15:0] word_q = {hi_q, lo_q};
	logic  [5:0] tag_q;
	logic  [2:0] busy = 0;
	logic [17:0] req_a;
	wire         fill = busy == 3'd1 && !we0 && !menu;
	// the whole cache is invalidated while in the menu
	logic [11:0] clr = 0;
	always_ff @(posedge clk) clr <= clr + 12'd1;

	// CPU address -> PSRAM address. Flat cartridges are stored at their CPU address.
	function automatic [17:0] map(input [15:0] a);
		logic [3:0] b;
		case (a[15:14])
			2'b01:   b = mapper == 3'd2 ? 4'd0 : bmask - 4'd1;
			2'b10:   b = mapper == 3'd2 ? bank + 4'd1 : bank;
			default: b = mapper == 3'd2 ? bmask + 4'd1 : bmask;
		endcase
		if (ram_game && a[15:14] == 2'b01) map = {4'b1111, a[13:0]};      // cartridge RAM: top 16 KB of the 256 KB
		else if (mapper == 3'd3) begin                               // Activision: 8 KB windows
			case (a[15:13])
				3'b010:  map = {1'b0, 4'd13, a[12:0]};
				3'b011:  map = {1'b0, 4'd12, a[12:0]};
				3'b100:  map = {1'b0, 4'd15, a[12:0]};
				3'b101:  map = {1'b0, bank[2:0], 1'b0, a[12:0]};
				3'b110:  map = {1'b0, bank[2:0], 1'b1, a[12:0]};
				default: map = {1'b0, 4'd14, a[12:0]};
			endcase
		end else if (mapper == 3'd4)                                 // Absolute: bit 1 of the register picks the bank at $4000
			map = {a[15:14] == 2'b01 ? {3'b000, bank[1]} : {2'b00, a[15:14] == 2'b10 ? 2'd2 : 2'd3}, a[13:0]};
		else map = mapper == 3'd0 ? {2'b00, a} : {b, a[13:0]};
	endfunction
	wire [17:0] phys = map(ab_q);

	always_ff @(posedge clk) begin
		if (fill) begin
			cdata_lo[req_a[12:1]] <= w0[7:0];
			cdata_hi[req_a[12:1]] <= w0[15:8];
		end else if (ram_wr && hit) begin        // write hit: the cache takes the byte too
			if (cart_ab[0]) cdata_hi[cart_ab[12:1]] <= cart_dout;
			else            cdata_lo[cart_ab[12:1]] <= cart_dout;
		end
		if (menu)      ctag[clr] <= 6'd0;
		else if (fill) ctag[req_a[12:1]] <= {1'b1, req_a[17:13]};
		lo_q   <= cdata_lo[cart_ab[12:1]];
		hi_q   <= cdata_hi[cart_ab[12:1]];
		tag_q  <= ctag[cart_ab[12:1]];
		ab_q   <= cart_ab;
	end

	// cartridge space, the console reading
	wire want = !menu && cart_cs && cart_ab[15:14] != 2'b00 && !con_reset;
	wire hit  = cart_ab == ab_q && tag_q == {1'b1, phys[17:13]};
	// a write to the cartridge RAM goes through the cache (it is hit, mem_ready sees to that) and
	// is queued for the PSRAM
	wire ram_wr = cart_wr && !menu && ram_game && cart_ab[15:14] == 2'b01;
	logic        pw_valid = 0;
	logic [17:0] pw_a;
	logic  [7:0] pw_d;
	assign mem_ready = (!want || hit) && !pw_valid;
	wire [7:0] cart_data = !menu ? (cart_ab[0] ? word_q[15:8] : word_q[7:0])
		: cart_ab[15:14] == 2'b11 ? menu_q : reg_q;

	initial begin t0 = 0; we0 = 0; a0 = 0; d0 = 0; end
	logic refill = 0;                     // one cycle for the filled word to be read back
	always_ff @(posedge clk) begin
		refill <= busy == 3'd1;
		if (busy != 0) busy <= busy - 3'd1;
		if (ram_wr && hit) begin pw_valid <= 1'b1; pw_a <= phys; pw_d <= cart_dout; end
		if (dma_wr) begin
			t0 <= !t0; we0 <= 1'b1; a0 <= dma_a; d0 <= dma_d;
		end else if (pw_valid && busy == 0 && !refill && !(ram_wr && hit)) begin
			t0 <= !t0; we0 <= 1'b1; a0 <= {4'd0, pw_a}; d0 <= pw_d;
			busy <= 3'd6;
			pw_valid <= 1'b0;
		end else if (busy == 0 && !refill && want && cart_ab == ab_q && !hit) begin
			t0 <= !t0; we0 <= 1'b0;
			a0 <= {4'd0, phys[17:1], 1'b0};
			req_a <= phys;
			busy <= 3'd6;
		end
	end

	// --- console ---------------------------------------------------------------
	logic [3:0] audv0, audv1;
	logic [15:0] pokey_aud;
	a7800_sys sys (
		.clk_sys(clk), .reset(con_reset), .ce(ce),
		.cart_ab, .cart_rd, .cart_cs, .cart_data,
		.pal, .pokey_cfg(menu ? 3'd0 : pokey_game), .pokey_aud, .use_bios, .bios_sel, .bios_data(bios_q), .cart_wr, .cart_dout,
		.yc, .ce_pix, .hblank, .vblank, .hsync(), .vsync(),
		.audv0, .audv1,
		.PAin, .PBin, .idump, .ilatch
	);

	// TIA volume ladder: the two channels add on the same resistors (table from
	// Atari7800_MiSTer top.sv).
	logic [15:0] lut [0:31];
	initial begin
		lut[0]  = 16'h0000; lut[1]  = 16'h0842; lut[2]  = 16'h0FFF; lut[3]  = 16'h1745;
		lut[4]  = 16'h1E1D; lut[5]  = 16'h2492; lut[6]  = 16'h2AAA; lut[7]  = 16'h306E;
		lut[8]  = 16'h35E4; lut[9]  = 16'h3B13; lut[10] = 16'h3FFF; lut[11] = 16'h44AE;
		lut[12] = 16'h4924; lut[13] = 16'h4D64; lut[14] = 16'h5173; lut[15] = 16'h5554;
		lut[16] = 16'h590A; lut[17] = 16'h5C97; lut[18] = 16'h5FFF; lut[19] = 16'h6343;
		lut[20] = 16'h6665; lut[21] = 16'h6968; lut[22] = 16'h6C4D; lut[23] = 16'h6F17;
		lut[24] = 16'h71C6; lut[25] = 16'h745C; lut[26] = 16'h76DA; lut[27] = 16'h7942;
		lut[28] = 16'h7B95; lut[29] = 16'h7DD3; lut[30] = 16'h7FFF; lut[31] = 16'h7FFF;
	end
	wire [4:0] aud_index = {1'b0, audv0} + {1'b0, audv1};
	logic [15:0] tia_s;
	logic [16:0] mix;
	always_ff @(posedge clk) begin
		tia_s <= lut[aud_index];
		mix <= {1'b0, tia_s} + {1'b0, pokey_aud};
		sample <= mix[16] ? 16'hFFFF : mix[15:0];
	end
endmodule
