// a7800_top.v : Atari 7800 on the Sipeed Tang Nano 9K (GW1NR-LV9QN88PC6/I5).
//   PLL sys : 27 / 5 x 16 = 86.4 MHz, + 90 degrees (PSRAM), CLKOUTD /4 = 21.6 MHz
//   hdmi_phy: 27 x 5 = 135 MHz, CLKDIV /5 = 27 MHz pixel clock
// Sega Genesis pad or Atari stick: B = button 1, C = button 2 (a7800_pad.v).
// Pin 85 = Select, pin 86 = Reset (console switches), S2 = SD menu (2 s: leave the core), S1 = system reset.
// UART (USB of the board, 115200 8N1): see a7800_uart.v.
// Holding C (button 2) while releasing reset boots through the BIOS (LED 3 lit while held).
// LEDs: 0 locked to the HDMI raster, 1 heartbeat, 2 any button, 4 SD copy;
// 5 lit in the menu. PAL games (header) switch the HDMI to 720x576p50.
module a7800_top(
  input        clk27,
  input        btn_s1_n, btn_s2_n, btn_start1, btn_credit,
  output [5:0] led_n,
  output       tmds_ck_p, tmds_ck_n,
  output [2:0] tmds_d_p, tmds_d_n,
  input        joy_up, joy_down, joy_left, joy_right, joy_fire, joy_btn2,  // btn2 = DB9 6, fire = DB9 9
  output       joy_sel,
  output       reconfig_n,             // low: load the internal flash again
  output       audio_l, audio_r,
  input        uart_rx,
  output       uart_tx,
  output       sd_sck, sd_cmd, sd_cs,
  input        sd_dat0,
  output [1:0]  O_psram_ck,
  output [1:0]  O_psram_ck_n,
  inout  [1:0]  IO_psram_rwds,
  inout  [15:0] IO_psram_dq,
  output [1:0]  O_psram_reset_n,
  output [1:0]  O_psram_cs_n
);
  wire clk, memclk, memclk_p, clk_pix, lock_s;

  rPLL u_pll_sys(.CLKIN(clk27), .CLKOUT(memclk), .CLKOUTD(clk), .LOCK(lock_s),
    .CLKOUTP(memclk_p), .CLKOUTD3(), .RESET(1'b0), .RESET_P(1'b0), .CLKFB(1'b0),
    .FBDSEL(6'b0), .IDSEL(6'b0), .ODSEL(6'b0), .PSDA(4'b0), .DUTYDA(4'b0), .FDLY(4'b1111));
  defparam u_pll_sys.FCLKIN = "27";
  defparam u_pll_sys.DEVICE = "GW1NR-9C";
  defparam u_pll_sys.IDIV_SEL = 4;
  defparam u_pll_sys.FBDIV_SEL = 15;
  defparam u_pll_sys.ODIV_SEL = 8;
  defparam u_pll_sys.DYN_SDIV_SEL = 4;
  defparam u_pll_sys.PSDA_SEL = "0100";

  // reset: power-on, S1, ~12 ms
  reg [1:0]  rs = 0;
  reg [18:0] por = 0;
  wire reset = !por[18];
  always @(posedge clk) begin
    rs <= {rs[0], btn_s1_n};
    if (!lock_s || !rs[1]) por <= 0;
    else if (reset) por <= por + 1'b1;
  end

  // board buttons are active low; two stages of synchronisation
  reg [2:0] s0 = 3'b111, s1 = 3'b111;
  always @(posedge clk) begin
    s0 <= {btn_s2_n, btn_credit, btn_start1};
    s1 <= s0;
  end
  // Sega Genesis pad (SELECT on pin 41) or Atari stick, see a7800_pad.v
  wire g_up, g_down, g_left, g_right, g_b, g_c, g_a, g_start, g_x, g_y, g_z;
  genesis_pad u_gen(.clk(clk), .pin_up(joy_up), .pin_down(joy_down), .pin_left(joy_left),
    .pin_right(joy_right), .pin_6(joy_btn2), .pin_9(joy_fire), .sel(joy_sel),
    .up(g_up), .down(g_down), .left(g_left), .right(g_right), .b(g_b), .c(g_c),
    .a(g_a), .start(g_start), .x(g_x), .y(g_y), .z(g_z));
  wire pu, pd, pl, pr, p1, p2, psel, pres, ppau, pad_menu, leave, menu;
  a7800_pad u_pad(.clk(clk), .menu(menu), .up(g_up), .down(g_down), .left(g_left), .right(g_right),
    .b(g_b), .c(g_c), .a(g_a), .start(g_start), .x(g_x), .y(g_y), .z(g_z), .s2(!s1[2]),
    .u(pu), .d(pd), .l(pl), .r(pr), .fire1(p1), .fire2(p2), .sw_select(psel), .sw_reset(pres),
    .sw_pause(ppau), .to_menu(pad_menu), .leave(leave));
  assign reconfig_n = leave ? 1'b0 : 1'bz;
  // terminal keyboard
  wire [5:0] upad;
  wire [2:0] usw;
  wire       umenu;
  a7800_uart u_uart(.clk(clk), .uart_rx(uart_rx), .uart_tx(uart_tx), .pad(upad), .sw(usw), .menu_req(umenu));
  // joystick: pad or terminal
  wire up = pu | upad[0], down = pd | upad[1], left = pl | upad[2], right = pr | upad[3];
  wire fire1 = p1 | upad[4], fire2 = p2 | upad[5];
  // RIOT port A: player 1 R L D U in the high nibble (active low, opposites cancel)
  wire [7:0] PAin = {!(right & !left), !(left & !right), !(down & !up), !(up & !down), 4'hF};
  // port B: difficulty B/B, pause, select (Y, pin 85), reset (Start, pin 86)
  wire [7:0] PBin = {2'b11, 2'b11, !(usw[2] | ppau), 1'b1, s1[0] & !(usw[0] | psel), s1[1] & !(usw[1] | pres)};
  wire [3:0] idump = {2'b00, fire1, fire2};
  wire [1:0] ilatch = {1'b1, !(fire1 || fire2)};
  // S2, debounced (~3 ms)
  reg [15:0] s2d = 0;
  reg        s2_menu = 0;
  always @(posedge clk) begin
    if (s1[2]) s2d <= 0; else if (!(&s2d)) s2d <= s2d + 1'b1;
    s2_menu <= &s2d;
  end

  wire        lb_we, line_t, line_f, locked, sd_busy, pal, pal_tx;
  wire [9:0]  lb_addr;
  wire [7:0]  lb_data;
  wire [15:0] sample;
  wire        t0, we0;
  wire [21:0] a0;
  wire [7:0]  d0;
  wire [15:0] w0;

  a7800_core u_core(.clk(clk), .reset(reset), .line_t(line_t), .line_f(line_f),
    .PAin(PAin), .PBin(PBin), .idump(idump), .ilatch(ilatch), .bios_req(fire2),
    .lb_we(lb_we), .lb_addr(lb_addr), .lb_data(lb_data), .sample(sample),
    .locked(locked), .pal(pal), .to_menu(s2_menu | umenu | pad_menu), .menu(menu), .sd_busy(sd_busy),
    .sd_sck(sd_sck), .sd_cmd(sd_cmd), .sd_cs(sd_cs), .sd_dat0(sd_dat0), .t0(t0), .we0(we0), .a0(a0), .d0(d0), .w0(w0));

  a7800_psport u_p0(.memclk(memclk), .memclk_p(memclk_p), .resetn(lock_s), .t(t0), .we(we0),
    .addr(a0), .din(d0), .dout(w0), .ck(O_psram_ck[0]), .cs_n(O_psram_cs_n[0]),
    .rwds(IO_psram_rwds[0]), .dq(IO_psram_dq[7:0]));
  a7800_psport u_p1(.memclk(memclk), .memclk_p(memclk_p), .resetn(lock_s), .t(1'b0), .we(1'b0),
    .addr(22'd0), .din(8'd0), .dout(), .ck(O_psram_ck[1]), .cs_n(O_psram_cs_n[1]),
    .rwds(IO_psram_rwds[1]), .dq(IO_psram_dq[15:8]));
  assign O_psram_ck_n = 2'b00;
  assign O_psram_reset_n = {2{lock_s}};

  wire [7:0] r, g, b;
  wire hs, vs, de;
  wire [9:0] h_tx, v_tx;
  a7800_hdmi u_v2h(.clk(clk), .we(lb_we), .waddr(lb_addr), .wdata(lb_data), .pal(pal),
    .clk_pix(clk_pix), .line_t(line_t), .line_f(line_f), .pal_tx(pal_tx), .h_tx(h_tx), .v_tx(v_tx),
    .r(r), .g(g), .b(b), .hs(hs), .vs(vs), .de(de));

  // HDMI with 48 kHz audio
  wire        audio_req;
  wire [15:0] haudio;
  wire [9:0]  q0, q1, q2;
  hdmi_audio u_haud(.clk(clk), .sample(sample), .audio_req(audio_req), .audio(haudio));
  hdmi_tx u_tx(.clk(clk_pix), .h_cnt(h_tx), .v_cnt(v_tx), .pal(pal_tx), .hs(hs), .vs(vs), .de(de),
    .rgb({r, g, b}), .audio_req(audio_req), .audio(haudio), .q0(q0), .q1(q1), .q2(q2));
  hdmi_phy u_phy(.clk_27(clk27), .clk_pixel(clk_pix), .q0(q0), .q1(q1), .q2(q2),
    .tmds_c0_p(tmds_d_p[0]), .tmds_c0_n(tmds_d_n[0]),
    .tmds_c1_p(tmds_d_p[1]), .tmds_c1_n(tmds_d_n[1]),
    .tmds_c2_p(tmds_d_p[2]), .tmds_c2_n(tmds_d_n[2]),
    .tmds_ck_p(tmds_ck_p), .tmds_ck_n(tmds_ck_n));

  // first-order sigma-delta DAC
  reg [15:0] smp = 0;
  reg [16:0] acc = 0;
  always @(posedge clk) begin
    smp <= sample;
    acc <= {1'b0, acc[15:0]} + {1'b0, smp};
  end
  assign audio_l = acc[16];
  assign audio_r = acc[16];

  reg [23:0] beat = 0;
  always @(posedge clk) beat <= beat + 1'b1;
  assign led_n = ~{menu, sd_busy, fire2, fire1 | fire2, beat[23], locked};
endmodule
