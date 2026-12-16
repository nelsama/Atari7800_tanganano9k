// tb.cpp : runs a7800_sys with a flat cartridge and writes frames as PPM.
//   tb.exe cart.bin frames outdir      (cart mapped at the top of the 64 KB space)
// SHOT=10,20 selects the frames to save (default: the last one).
#include "Va7800_sys.h"
#include "verilated.h"
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

double sc_time_stamp() { return 0; }

static void rgb(int yc, uint8_t *o) {   // approximate NTSC palette, for pictures only
  int h = yc >> 4, l = yc & 15;
  double y = l / 15.0, i = 0, q = 0;
  if (h) { double a = ((h - 1) * 25.7 - 58.0) * 3.14159265 / 180.0; i = 0.22 * cos(a); q = 0.22 * sin(a); }
  double c[3] = { y + 0.956 * i + 0.621 * q, y - 0.272 * i - 0.647 * q, y - 1.106 * i + 1.703 * q };
  for (int k = 0; k < 3; k++) o[k] = (uint8_t)(c[k] < 0 ? 0 : c[k] > 1 ? 255 : c[k] * 255);
}

int main(int argc, char **argv) {
  if (argc < 4) { fprintf(stderr, "usage: tb cart.bin frames outdir\n"); return 2; }
  static uint8_t rom[65536];
  FILE *f = fopen(argv[1], "rb");
  if (!f) { perror(argv[1]); return 1; }
  std::vector<uint8_t> d;
  for (int ch; (ch = fgetc(f)) != EOF;) d.push_back((uint8_t)ch);
  fclose(f);
  if (d.size() > 49152) { fprintf(stderr, "flat carts only (48 KB max)\n"); return 1; }
  memset(rom, 0xFF, sizeof rom);
  memcpy(rom + 65536 - d.size(), d.data(), d.size());
  int frames = atoi(argv[2]);
  std::string out = argv[3], shots = getenv("SHOT") ? std::string(",") + getenv("SHOT") + "," : "";

  Va7800_sys *t = new Va7800_sys;
  t->reset = 1; t->ce = 1; t->PAin = 0xFF; t->PBin = 0xFF; t->idump = 0; t->ilatch = 3; t->cart_data = 0xFF;
  static uint8_t img[263][320];
  int x = 0, y = 0, frame = 0; bool phb = false, pvb = false;
  long cyc = 0, pixels = 0;
  while (frame < frames && cyc < 300000L * (frames + 4)) {
    if (cyc == 20) t->reset = 0;
    t->clk_sys = 0; t->eval();
    t->cart_data = rom[t->cart_ab];
    t->eval();
    bool pix = t->ce_pix, hb = t->hblank, vb = t->vblank; int yc = t->yc;
    t->clk_sys = 1; t->eval();
    cyc++;
    if (pix) {
      if (!hb && !vb) { if (x < 320 && y < 263) img[y][x] = yc; x++; pixels++; }
      if (hb && !phb) { if (x) y++; x = 0; }
      if (vb && !pvb) {
        frame++;
        bool save = shots.empty() ? frame == frames : shots.find("," + std::to_string(frame) + ",") != std::string::npos;
        if (save) {
          char n[512]; snprintf(n, sizeof n, "%s/f%03d.ppm", out.c_str(), frame);
          FILE *o = fopen(n, "wb"); fprintf(o, "P6\n320 243\n255\n");
          for (int r = 0; r < 243; r++) for (int c = 0; c < 320; c++) { uint8_t p[3]; rgb(img[r][c], p); fwrite(p, 1, 3, o); }
          fclose(o);
        }
        printf("frame %d: %d lines, %ld pixels, clk %ld\n", frame, y, pixels, cyc);
        y = 0; pixels = 0; memset(img, 0, sizeof img);
      }
      phb = hb; pvb = vb;
    }
  }
  delete t;
  return 0;
}
