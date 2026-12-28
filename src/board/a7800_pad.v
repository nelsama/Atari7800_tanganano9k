// a7800_pad.v : the Atari 7800 controls from a Sega Genesis pad (genesis_pad.v)
// or an Atari stick. All active high.
//   B button 1, C button 2, A jump (same as up)
//   Start: console Reset, Y: Select, Z: Pause
//   X held 0.4 s: menu;  Y + Z or S2 held 2 s: leave the core
// In the menu Start is button 1 and A, Y, Z do nothing.
module a7800_pad #(
  parameter MENU_HOLD = 8640000,       // 0.4 s at 21.6 MHz
  parameter EXIT_HOLD = 43200000       // 2 s
)(
  input        clk, menu,
  input        up, down, left, right, b, c, a, start, x, y, z, s2,
  output       u, d, l, r, fire1, fire2,
  output       sw_select, sw_reset, sw_pause,
  output       to_menu,
  output reg   leave = 0
);
  wire uu = up | (a & !menu);
  // opposite directions together are ignored
  assign u = uu & !down;
  assign d = down & !uu;
  assign l = left & !right;
  assign r = right & !left;
  assign fire1 = b | (start & menu);
  assign fire2 = c;

  // a Start that opened the game does not press Reset
  reg sm = 0;
  assign sw_reset  = start & !menu & !sm;
  assign sw_select = y & !z & !menu;
  assign sw_pause  = z & !y & !menu;

  reg [25:0] mc = 0, ec = 0, sc = 0;
  assign to_menu = mc == MENU_HOLD;

  always @(posedge clk) begin
    if (!start) sm <= 0; else if (menu) sm <= 1;
    if (!x || menu) mc <= 0; else if (mc != MENU_HOLD) mc <= mc + 1'b1;
    if (!(y && z)) ec <= 0; else if (ec != EXIT_HOLD) ec <= ec + 1'b1;
    if (!s2) sc <= 0; else if (sc != EXIT_HOLD) sc <= sc + 1'b1;
    if (ec == EXIT_HOLD || sc == EXIT_HOLD) leave <= 1;
  end
endmodule
