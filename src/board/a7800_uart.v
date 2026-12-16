// a7800_uart.v : terminal keyboard (115200 8N1 on the board's USB UART), after coleco_uart.v.
// Each character holds its key HOLD_MS (the terminal's key repeat keeps it held).
//   w a s d, arrows    up, left, down, right (arrows are ESC [ A/D/B/C)
//   space, z, Enter    button 1 (opens in the menu)
//   x, Backspace, Del  button 2 (back in the menu)
//   o r p              console Select, Reset, Pause
//   m                  back to the menu
//   ?                  help
module a7800_uart #(
  parameter CLK_HZ  = 21600000,
  parameter BAUD    = 115200,
  parameter HOLD_MS = 100
) (
  input            clk,
  input            uart_rx,
  output           uart_tx,
  output     [5:0] pad,            // active high: 0 U, 1 D, 2 L, 3 R, 4 button 1, 5 button 2
  output     [2:0] sw,             // active high: 0 Select, 1 Reset, 2 Pause
  output reg       menu_req        // one clk: go to the menu
);
  localparam DIV  = (CLK_HZ + BAUD / 2) / BAUD;
  localparam HOLD = CLK_HZ / 1000 * HOLD_MS;

  // --- receiver ---------------------------------------------------------------
  reg [2:0]  rx_s = 3'b111;
  reg        rx_busy = 0, rx_valid = 0;
  reg [15:0] rx_cnt = 0;
  reg [3:0]  rx_bit = 0;
  reg [7:0]  rx_sh = 0, rx_data = 0;
  always @(posedge clk) begin
    rx_s <= {rx_s[1:0], uart_rx};
    rx_valid <= 0;
    if (!rx_busy) begin
      if (!rx_s[2]) begin rx_busy <= 1; rx_cnt <= DIV / 2; rx_bit <= 0; end
    end else if (rx_cnt != 0) rx_cnt <= rx_cnt - 1'b1;
    else begin
      rx_cnt <= DIV - 1;
      rx_bit <= rx_bit + 1'b1;
      if (rx_bit == 0) begin
        if (rx_s[2]) rx_busy <= 0;                    // a glitch, not a start bit
      end else if (rx_bit <= 8) rx_sh <= {rx_s[2], rx_sh[7:1]};
      else begin
        rx_busy <= 0;
        if (rx_s[2]) begin rx_valid <= 1; rx_data <= rx_sh; end
      end
    end
  end

  // --- keys -------------------------------------------------------------------
  function [3:0] dcode(input [7:0] c);                // U D L R
    case (c)
      "w", "W": dcode = 4'b1000;  "s", "S": dcode = 4'b0100;
      "a", "A": dcode = 4'b0010;  "d", "D": dcode = 4'b0001;
      default:  dcode = 4'b0000;
    endcase
  endfunction
  function [1:0] bcode(input [7:0] c);                // button 2, button 1
    case (c)
      " ", "z", "Z", 8'h0D, 8'h0A: bcode = 2'b01;
      "x", "X", 8'h08, 8'h7F:      bcode = 2'b10;
      default: bcode = 2'b00;
    endcase
  endfunction
  function [2:0] scode(input [7:0] c);                // Pause, Reset, Select
    case (c)
      "o", "O": scode = 3'b001;  "r", "R": scode = 3'b010;  "p", "P": scode = 3'b100;
      default:  scode = 3'b000;
    endcase
  endfunction

  reg [1:0]  esc = 0;
  reg [3:0]  t_dir = 0;
  reg [1:0]  t_btn = 0;
  reg [2:0]  t_sw = 0;
  reg [22:0] d_tm = 0, b_tm = 0, s_tm = 0;
  reg        help_ev = 0;
  initial menu_req = 0;
  always @(posedge clk) begin
    menu_req <= 0;
    help_ev <= 0;
    if (d_tm != 0) d_tm <= d_tm - 1'b1; else t_dir <= 0;
    if (b_tm != 0) b_tm <= b_tm - 1'b1; else t_btn <= 0;
    if (s_tm != 0) s_tm <= s_tm - 1'b1; else t_sw <= 0;
    if (rx_valid) begin
      if (esc == 2) begin                             // ESC [ x: cursor keys
        esc <= 0;
        case (rx_data)
          "A": begin t_dir <= 4'b1000; d_tm <= HOLD; end
          "B": begin t_dir <= 4'b0100; d_tm <= HOLD; end
          "D": begin t_dir <= 4'b0010; d_tm <= HOLD; end
          "C": begin t_dir <= 4'b0001; d_tm <= HOLD; end
          default: ;
        endcase
      end else if (esc == 1 && rx_data == "[") esc <= 2;
      else if (rx_data == 8'h1B) esc <= 1;
      else begin
        esc <= 0;
        if (dcode(rx_data) != 0) begin t_dir <= dcode(rx_data); d_tm <= HOLD; end
        if (bcode(rx_data) != 0) begin t_btn <= bcode(rx_data); b_tm <= HOLD; end
        if (scode(rx_data) != 0) begin t_sw <= scode(rx_data); s_tm <= HOLD; end
        if (rx_data == "m" || rx_data == "M") menu_req <= 1;
        if (rx_data == "?") help_ev <= 1;
      end
    end
  end

  // pad bits: 0 U, 1 D, 2 L, 3 R, 4 button 1, 5 button 2; opposite directions cancel
  assign pad = {t_btn[1], t_btn[0], t_dir[0] & !t_dir[1], t_dir[1] & !t_dir[0], t_dir[2] & !t_dir[3], t_dir[3] & !t_dir[2]};
  assign sw = t_sw;

  // --- transmitter: the help text ----------------------------------------------
  function integer slen(input [8*256-1:0] t);         // text length (the text is right aligned)
    integer i;
    begin slen = 0; for (i = 0; i < 256; i = i + 1) if (t[8*i +: 8] != 0) slen = i + 1; end
  endfunction
  localparam [8*256-1:0] HELP =
    "ATARI 7800 TN9K - terminal keys\015\nw a s d or arrows   move\015\nspace z Enter   button 1\015\nx Backspace   button 2\015\no Select   r Reset   p Pause\015\nm   menu     ?   this help\015\n";
  localparam HN = slen(HELP);
  reg [9:0]  tx_sh = 10'h3FF;                         // {stop, data, start}, sent from bit 0
  reg [3:0]  tx_n = 0;
  reg [15:0] tx_cnt = 0;
  reg        tx_busy = 0, msg = 0, req_help = 0, sent = 0;
  reg [7:0]  idx = 0;
  reg [24:0] boot = 0;                                // the help goes out once, ~0.8 s after power-up
  assign uart_tx = tx_busy ? tx_sh[0] : 1'b1;
  wire [7:0] hch = HELP[8*(HN - 1 - idx) +: 8];
  always @(posedge clk) begin
    if (help_ev) req_help <= 1;
    if (!sent) begin
      boot <= boot + 1'b1;
      if (boot[24]) begin sent <= 1; req_help <= 1; end
    end
    if (tx_busy) begin
      if (tx_cnt != 0) tx_cnt <= tx_cnt - 1'b1;
      else begin
        tx_cnt <= DIV - 1;
        tx_sh <= {1'b1, tx_sh[9:1]};
        tx_n <= tx_n + 1'b1;
        if (tx_n == 9) tx_busy <= 0;
      end
    end else if (!msg) begin
      if (req_help) begin req_help <= 0; msg <= 1; idx <= 0; end
    end else if (idx == HN) msg <= 0;
    else begin
      tx_sh <= {1'b1, hch, 1'b0};
      tx_busy <= 1; tx_cnt <= DIV - 1; tx_n <= 0;
      idx <= idx + 1'b1;
    end
  end
endmodule
