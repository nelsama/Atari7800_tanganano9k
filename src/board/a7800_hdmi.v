// a7800_hdmi.v : MARIA pixels (colour numbers) -> HDMI raster at 27 MHz, chosen by the region:
//   NTSC  720x480p, 858 x 526 (59.83 Hz): 263 machine lines, two HDMI lines each
//   PAL   720x576p, 864 x 626 (49.92 Hz): 313 machine lines, two HDMI lines each
// The 320 pixels are doubled to 640; 240 (NTSC) or 288 (PAL) visible lines, doubled.
// line_t toggles at the start of every even line and the console starts a line; line_f = 1
// marks line V_TOT-2, where machine visible line K starts (K = 1 NTSC, 2 PAL; the first
// K lines are not shown). Visible line n is written during HDMI lines 2(n-K)-2 .. 2(n-K)-1 and
// shown in the pair after. The region changes only at the start of a frame.
// r, g, b, hs, vs, de come 2 clk after h_tx, v_tx (as hdmi_tx needs); pal_tx goes with them.
`include "rom_cfg.vh"
module a7800_hdmi(
  input             clk,        // machine side
  input             we,
  input      [9:0]  waddr,
  input      [7:0]  wdata,
  input             pal,        // region, from the machine side (changes only in reset)
  input             clk_pix,
  output reg        line_t, line_f,
  output reg        pal_tx,
  output reg [9:0]  h_tx, v_tx,
  output reg [7:0]  r, g, b,
  output reg        hs, vs, de
);
  localparam X0 = 40;

  reg [7:0] lb[0:1023];
  always @(posedge clk) if (we) lb[waddr] <= wdata;

  reg [23:0] pal_rom[0:511];                      // NTSC palette, then PAL
  initial begin
    $readmemh(`PAL_HEX, pal_rom, 0, 255);
    $readmemh(`PALP_HEX, pal_rom, 256, 511);
  end

  reg [1:0] pal_s = 0;
  reg       mode = 0;                             // region of the frame being sent
  wire [9:0] h_tot  = mode ? 10'd864 : 10'd858;
  wire [9:0] v_tot  = mode ? 10'd626 : 10'd526;
  wire [9:0] v_act  = mode ? 10'd576 : 10'd480;
  wire [9:0] vs_a   = mode ? 10'd581 : 10'd489;   // vertical sync: from line vs_a, h 736, ...
  wire [9:0] vs_b   = mode ? 10'd586 : 10'd495;   // ... to line vs_b, h 736

  reg [9:0] h, v, h_d, v_d;
  initial begin h = 0; v = 0; line_t = 0; line_f = 0; pal_tx = 0; end

  always @(posedge clk_pix) begin
    pal_s <= {pal_s[0], pal};
    if (h == h_tot - 1) begin
      h <= 0;
      if (v == v_tot - 1) begin v <= 10'd0; mode <= pal_s[1]; end
      else v <= v + 1'b1;
    end else h <= h + 1'b1;
    if (h == 0 && !v[0]) begin
      line_t <= !line_t;
      line_f <= (v == v_tot - 2);
    end
    h_d <= h;  h_tx <= h_d;
    v_d <= v;  v_tx <= v_d;
  end

  wire [9:0] px = h - X0;
  reg [9:0]  ra;
  reg [7:0]  c2;
  reg [23:0] rgb3;
  reg        vis1, vis2, vis3, de1, de2, de3, hs1, hs2, hs3, vs1, vs2, vs3, m1, m2, m3;

  always @(posedge clk_pix) begin
    // the line shown in pair p is in bank p[0] (PAL) or ~p[0] (NTSC)
    ra   <= {v[1] ^ !mode, px[9:1]};
    vis1 <= h >= X0 && h < X0 + 640 && v < v_act;
    de1  <= h < 720 && v < v_act;
    hs1  <= !(h >= 736 && h < 798);
    vs1  <= !((v > vs_a || (v == vs_a && h >= 736)) && (v < vs_b || (v == vs_b && h < 736)));
    c2   <= lb[ra];
    {vis2, de2, hs2, vs2, m2} <= {vis1, de1, hs1, vs1, mode};
    rgb3 <= pal_rom[{m2, c2}];
    {vis3, de3, hs3, vs3, m3} <= {vis2, de2, hs2, vs2, m2};
    {de, hs, vs, pal_tx} <= {de3, hs3, vs3, m3};
    r <= vis3 ? rgb3[23:16] : 8'd0;
    g <= vis3 ? rgb3[15:8]  : 8'd0;
    b <= vis3 ? rgb3[7:0]   : 8'd0;
  end
endmodule
