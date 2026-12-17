// tb_core.cpp : a7800_core as on the board: HDMI ticks (858 x 526 at 27 MHz against a
// 21.6 MHz clk), PSRAM die 0 with the real read delay, boot copy of the test cartridge.
// The picture is rebuilt from the line buffer writes.
//   tb_core.exe frames outdir        SHOT=10,20 ; UP DOWN LEFT RIGHT FIRE BTN2 MENU = frame ranges, SDIMG = card image, BIOS=1 boots the BIOS
#include "Va7800_core.h"
#include "Va7800_core___024root.h"
#include "verilated.h"
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

double sc_time_stamp() { return 0; }

static uint8_t PALS[2][256][3];

// SD card (SPI mode 0, SDHC) on the image file $SDIMG
struct Sd {
  FILE *f = nullptr; unsigned sck = 0, in = 0, out = 0xFF; int n = 0;
  std::vector<uint8_t> cmd, q; size_t qi = 0; bool idle = true, app = false; long reads = 0;
  int wst = 0; unsigned wa = 0, wn = 0; uint8_t wb[514]; long writes = 0;
  void byte(unsigned b) {
    if (wst == 1) { if (b == 0xFE) { wst = 2; wn = 0; } return; }
    if (wst == 2) {
      wb[wn++] = b;
      if (wn == 514) {
        fseek(f, (long)wa * 512, SEEK_SET); fwrite(wb, 1, 512, f); fflush(f); writes++; wst = 0;
        q.clear(); qi = 0; for (int x : {0xE5, 0, 0, 0, 0xFF}) q.push_back(x);
      }
      return;
    }
    if (cmd.empty() && (b & 0xC0) != 0x40) return;
    cmd.push_back(b);
    if (cmd.size() < 6) return;
    unsigned c = cmd[0] & 63, a = cmd[1] << 24 | cmd[2] << 16 | cmd[3] << 8 | cmd[4];
    cmd.clear(); q.clear(); qi = 0; q.push_back(0xFF);
    bool ap = app; app = false;
    if (c == 0) { idle = true; q.push_back(1); }
    else if (c == 8) { for (int x : {1, 0, 0, 1, 0xAA}) q.push_back(x); }
    else if (c == 55) { app = true; q.push_back(idle); }
    else if (c == 41 && ap) { idle = false; q.push_back(0); }
    else if (c == 58) { for (int x : {0, 0xC0, 0xFF, 0x80, 0}) q.push_back(x); }
    else if (c == 17) {
      uint8_t t[512] = {0}; fseek(f, (long)a * 512, SEEK_SET); (void)!fread(t, 1, 512, f); reads++;
      for (int x : {0, 0xFF, 0xFF, 0xFE}) q.push_back(x);
      q.insert(q.end(), t, t + 512); q.push_back(0x12); q.push_back(0x34);
    } else if (c == 24) { q.push_back(0); wst = 1; wa = a; }
    else q.push_back(4);
  }
  unsigned step(unsigned cs, unsigned ck, unsigned mosi) {
    if (cs || !f) { n = 0; out = 0xFF; cmd.clear(); q.clear(); qi = 0; wst = 0; sck = ck; return 1; }
    if (ck && !sck) { in = in << 1 | mosi; n++; }
    if (!ck && sck) {
      if (n == 8) { n = 0; byte(in & 255); out = qi < q.size() ? q[qi++] : 0xFF; }
      else out = out << 1 | 1;
    }
    sck = ck;
    return out >> 7 & 1;
  }
} sd;

// inputs held in ranges of frames: "10-12,30-31"
static bool in_range(const char *env, int f) {
  for (const char *e = getenv(env); e; e = strchr(e, ','), e = e ? e + 1 : e) {
    int a, b;
    if (sscanf(e, "%d-%d", &a, &b) == 2 && f >= a && f <= b) return true;
  }
  return false;
}

int main(int argc, char **argv) {
  if (argc < 5) { fprintf(stderr, "usage: tb_core frames outdir palette.hex palette_pal.hex\n"); return 2; }
  int frames = atoi(argv[1]);
  std::string out = argv[2], shots = std::string(",") + (getenv("SHOT") ? getenv("SHOT") : "") + ",";
  for (int m = 0; m < 2; m++) {
    FILE *p = fopen(argv[3 + m], "r"); if (!p) { perror(argv[3 + m]); return 1; }
    for (int i = 0; i < 256; i++) { unsigned v = 0; if (fscanf(p, "%x", &v) != 1) return 1; PALS[m][i][0] = v >> 16; PALS[m][i][1] = v >> 8; PALS[m][i][2] = v; }
    fclose(p);
  }

  static uint8_t ram[1 << 22];
  static uint8_t img[288][320];
  if (getenv("SDIMG")) { sd.f = fopen(getenv("SDIMG"), "rb"); if (!sd.f) { perror("SDIMG"); return 1; } }
  Va7800_core *t = new Va7800_core;
  t->reset = 1; t->PAin = 0xFF; t->PBin = 0xFF; t->idump = 0; t->ilatch = 3; t->bios_req = getenv("BIOS") != nullptr; t->w0 = 0; t->line_t = 0; t->line_f = 0; t->to_menu = 0; t->sd_dat0 = 1;

  long cyc = 0, frame_start = 0, writes = 0, reads = 0, overlap = 0, smin = 65535, smax = 0;
  long hline = -1; int frame = 0, last_t0 = 0, pend = 0; bool pend_we = false; uint32_t pend_a = 0; uint8_t pend_d = 0;
  int was_locked = 0, lost_lock = 0;
  long late = 0, idle = 0, stall = 0, edges = 0;
  while (frame < frames && cyc < 400000L * (frames + 6)) {
    if (cyc == 20) t->reset = 0;
    // HDMI side: 27 MHz pixel clock = 1.25 per clk; 858 x 526 (NTSC) or 864 x 626 (PAL),
    // the region is taken at the start of a frame
    static long accp = 0; static int hh = 0, vv = 0, mode = 0;
    bool newline = false;
    accp += 5;
    for (long st = accp / 4; st > 0; st--) {
      if (++hh == (mode ? 864 : 858)) {
        hh = 0; newline = true;
        if (vv == (mode ? 626 : 526) - 1) { vv = 0; mode = t->pal; } else vv++;
      }
    }
    accp %= 4;
    long v = vv, vtot = mode ? 626 : 526;
    if (newline) {
      if (!(v & 1)) { t->line_t = !t->line_t; t->line_f = v == vtot - 2; }
      if (v == vtot - 2) {
        if (cyc > 0 && t->locked) {
          frame++;
          bool save = shots.find("," + std::to_string(frame) + ",") != std::string::npos || frame == frames;
          if (save) {
            char n[512]; snprintf(n, sizeof n, "%s/c%03d.ppm", out.c_str(), frame);
            FILE *o = fopen(n, "wb"); int rows = mode ? 288 : 240; fprintf(o, "P6\n320 %d\n255\n", rows);
            for (int r = 0; r < rows; r++) for (int c = 0; c < 320; c++) fwrite(PALS[mode][img[r][c]], 1, 3, o);
            fclose(o);
          }
          printf("frame %d: %ld line buffer writes, PSRAM reads %ld, overlaps %ld, audio %ld..%ld\n",
                 frame, writes, reads, overlap, smin, smax);
          printf("         late lines %ld, waiting for the raster %ld clk, waiting for memory %ld clk\n", late, idle, stall);
          printf("         tone rising edges %ld (%.0f Hz)\n", edges, edges * 59.83);
          late = idle = stall = 0; edges = 0;
          was_locked = 1;
        } else if (was_locked) lost_lock++;
        writes = 0; reads = 0; smin = 65535; smax = 0;
        int f = frame + 1;
        bool b1 = in_range("FIRE", f), b2 = in_range("BTN2", f);
        t->PAin = 0xFF ^ (in_range("RIGHT", f) ? 0x80 : 0) ^ (in_range("LEFT", f) ? 0x40 : 0) ^
                  (in_range("DOWN", f) ? 0x20 : 0) ^ (in_range("UP", f) ? 0x10 : 0);
        t->idump = (b1 ? 2 : 0) | (b2 ? 1 : 0);
        t->ilatch = (b1 || b2) ? 2 : 3;
        t->to_menu = in_range("MENU", f);
      }
    }
    t->clk = 0; t->eval();
    { auto *r = t->rootp;   // a tick that finds the previous one still pending = the console is late
      static int lt0 = 0; int tick = ((r->a7800_core__DOT__lt >> 3) ^ (r->a7800_core__DOT__lt >> 2)) & 1;
      if (tick && r->a7800_core__DOT__pending && !r->a7800_core__DOT__wait_line && t->locked) late++;
      if (r->a7800_core__DOT__wait_line) idle++;
      if (!r->a7800_core__DOT__mem_ready) stall++; }
    t->clk = 1; t->eval();
    t->sd_dat0 = sd.step(t->sd_cs, t->sd_sck, t->sd_cmd);
    cyc++;
    // PSRAM: a toggle of t0 starts an access; the word is there 5 clk later
    if (t->t0 != last_t0) {
      last_t0 = t->t0;
      if (pend) overlap++;
      pend = 5; pend_we = t->we0; pend_a = t->a0; pend_d = t->d0;
    } else if (pend && --pend == 0) {
      if (pend_we) ram[pend_a] = pend_d;
      else { uint32_t a = pend_a & ~1u; t->w0 = ram[a] | (ram[a + 1] << 8); reads++; }
    }
    if (t->lb_we) {
      int x = t->lb_addr & 511; writes++;
      // the display shows buffer bank ~d[0] on HDMI line pair d: rebuild by the raster position
      long wpair = v / 2;               // pair being displayed while this is written
      long d = (wpair + 1) % (vtot / 2);   // shown in the next pair
      if (d < (mode ? 288 : 240) && x < 320) img[d][x] = t->lb_data;
    }
    { static unsigned prev = 0; if (t->sample > 1000 && prev <= 1000) edges++; prev = t->sample; }
    unsigned s = t->sample; if (s < (unsigned)smin) smin = s; if (s > (unsigned)smax) smax = s;
  }
  printf("lost lock: %d, SD sectors read %ld, menu %d\n", lost_lock, sd.reads, t->menu);
  delete t;
  return 0;
}
