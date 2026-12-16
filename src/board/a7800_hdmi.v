// a7800_hdmi.v : MARIA pixels (colour numbers) -> 720x480p raster of 858 x 526 at 27 MHz
// (59.83 Hz, so that two HDMI lines are one console line and 263 of them one frame).
// The 320 pixels are doubled to 640; 240 of the 242 visible lines, doubled to 480.
// line_t toggles at the start of every even line and the console starts a line; line_f = 1
// marks line 524, where console visible line 1 starts. Visible line n is written during
// HDMI lines 2n-2 .. 2n-1 (mod 526) and shown in 2(n-1) .. 2(n-1)+1.
// r, g, b, hs, vs, de come 2 clk after h_tx, v_tx (as hdmi_tx needs).
`include "rom_cfg.vh"
module a7800_hdmi(
  input             clk,        // machine side
  input             we,
  input      [9:0]  waddr,
  input      [7:0]  wdata,
  input             clk_pix,
  output reg        line_t, line_f,
  output reg [9:0]  h_tx, v_tx,
  output reg [7:0]  r, g, b,
  output reg        hs, vs, de
);
  localparam H_TOT = 858, V_TOT = 526, X0 = 40;

  reg [7:0] lb[0:1023];
  always @(posedge clk) if (we) lb[waddr] <= wdata;

  reg [23:0] pal[0:255];
  initial $readmemh(`PAL_HEX, pal);

  reg [9:0] h, v, h_d, v_d;
  initial begin h = 0; v = 0; line_t = 0; line_f = 0; end

  always @(posedge clk_pix) begin
    if (h == H_TOT - 1) begin
      h <= 0;
      v <= (v == V_TOT - 1) ? 10'd0 : v + 1'b1;
    end else h <= h + 1'b1;
    if (h == 0 && !v[0]) begin
      line_t <= !line_t;
      line_f <= (v == 524);
    end
    h_d <= h;  h_tx <= h_d;
    v_d <= v;  v_tx <= v_d;
  end

  wire [9:0] px = h - X0;
  reg [9:0]  ra;
  reg [7:0]  c2;
  reg [23:0] rgb3;
  reg        vis1, vis2, vis3, de1, de2, de3, hs1, hs2, hs3, vs1, vs2, vs3;

  always @(posedge clk_pix) begin
    ra   <= {~v[1], px[9:1]};     // line n = v/2 + 1 is in bank n[0]
    vis1 <= h >= X0 && h < X0 + 640 && v < 480;
    de1  <= h < 720 && v < 480;
    hs1  <= !(h >= 736 && h < 798);
    vs1  <= !((v > 489 || (v == 489 && h >= 736)) && (v < 495 || (v == 495 && h < 736)));
    c2   <= lb[ra];
    {vis2, de2, hs2, vs2} <= {vis1, de1, hs1, vs1};
    rgb3 <= pal[c2];
    {vis3, de3, hs3, vs3} <= {vis2, de2, hs2, vs2};
    {de, hs, vs} <= {de3, hs3, vs3};
    r <= vis3 ? rgb3[23:16] : 8'd0;
    g <= vis3 ? rgb3[15:8]  : 8'd0;
    b <= vis3 ? rgb3[7:0]   : 8'd0;
  end
endmodule
