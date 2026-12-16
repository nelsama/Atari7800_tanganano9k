// SPI mode 0 byte: slow = clk/64 (337 kHz), fast = clk/4 (5.4 MHz)
module a7800_spi(
  input            clk, go, fast,
  input      [7:0] tx,
  output     [7:0] rx,
  output reg       busy, done, sck,
  output           mosi,
  input            miso
);
  reg [7:0] sr;
  reg [5:0] div;
  reg [2:0] n;
  initial begin busy = 0; done = 0; sck = 0; sr = 8'hFF; end
  assign mosi = busy ? sr[7] : 1'b1;
  assign rx = sr;
  reg bitin;
  wire tick = fast ? div[0] : (div[4:0] == 31);
  always @(posedge clk) begin
    done <= 0;
    if (!busy) begin
      sck <= 0; div <= 0; n <= 0;
      if (go) begin busy <= 1; sr <= tx; end
    end else begin
      div <= tick ? 6'd0 : div + 1'b1;
      if (tick) begin
        sck <= !sck;
        if (!sck) bitin <= miso;             // rising edge
        else begin                           // falling edge
          sr <= {sr[6:0], bitin};
          n <= n + 1'b1;
          if (n == 7) begin busy <= 0; done <= 1; end
        end
      end
    end
  end
endmodule
