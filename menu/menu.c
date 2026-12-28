// menu.c : file browser of the SD cartridge loader, on the Atari 7800's own 6502 (cc65).
// Screen: MARIA 320A in character mode, 32 x 24 characters at $1A00; one display list per
// row. The row's palette gives its colour (the selected line is another one).
// Adapted from the ColecoVision menu of the same board.
#include "fat.h"
#define IO(a)    (*(volatile u8 *)(a))
#define SPI      IO(0x4000)
#define SPI_ST   IO(0x4001)
#define ADR0     IO(0x4002)
#define ADR1     IO(0x4003)
#define ADR2     IO(0x4004)
#define DMA      IO(0x4005)
#define MAPPER   IO(0x4008)
#define BMASK    IO(0x4009)
#define LAUNCH   IO(0x400A)
#define REGION   IO(0x400B)
#define POKEYCFG IO(0x400C)
#define RAMCFG   IO(0x400D)
// console
#define INPTCTRL IO(0x01)
#define INPT0    IO(0x08)
#define INPT1    IO(0x09)
#define SWCHA    IO(0x0280)
#define BACKGRND IO(0x20)
#define MSTAT    IO(0x28)
#define DPPH     IO(0x2C)
#define DPPL     IO(0x30)
#define CHBASE   IO(0x34)
#define OFFSET   IO(0x38)
#define CTRL     IO(0x3C)

#define SCREEN ((u8 *)0x1A00)
#define DLS    ((u8 *)0x2200)       // 24 display lists of 7 bytes, then an empty one
#define EMPTY  (DLS + 24 * 7)
#define DLL    (EMPTY + 2)

void read512(u8 *p);            // crt0.s: 512 bytes from the SD card
static u8 sdhc;

// --- SD card ------------------------------------------------------------------
static u8 xfer(u8 b) {
  SPI = b;
  while (SPI_ST & 0x80) ;
  return SPI;
}
static u8 speed;          // 0 slow, 2 fast
static void deselect(void) { SPI_ST = speed | 1; xfer(0xFF); }
static u8 command(u8 c, u32 arg, u8 crc) {
  u8 i, r;
  deselect();
  SPI_ST = speed;
  xfer(0xFF);
  xfer(c | 0x40);
  xfer((u8)(arg >> 24)); xfer((u8)(arg >> 16)); xfer((u8)(arg >> 8)); xfer((u8)arg);
  xfer(crc);
  for (i = 0; i < 10; ++i) {
    r = xfer(0xFF);
    if (!(r & 0x80)) break;
  }
  return r;
}
static u8 sd_init(void) {
  u8 i, r, v2;
  u16 n;
  speed = 0;
  SPI_ST = 1;
  for (i = 0; i < 12; ++i) xfer(0xFF);
  for (n = 0; n < 50; ++n) if (command(0, 0, 0x95) == 1) break;
  if (n == 50) return 0;
  v2 = 0;
  if (command(8, 0x1AA, 0x87) == 1) {
    xfer(0xFF); xfer(0xFF); xfer(0xFF);
    if (xfer(0xFF) != 0xAA) return 0;
    v2 = 1;
  }
  r = 1;
  for (n = 0; n < 2000; ++n) {
    command(55, 0, 0xFF);
    r = command(41, v2 ? 0x40000000UL : 0, 0xFF);
    if (r == 0) break;
  }
  if (r) return 0;
  sdhc = 0;
  if (v2) {
    if (command(58, 0, 0xFF)) return 0;
    if (xfer(0xFF) & 0x40) sdhc = 1;
    xfer(0xFF); xfer(0xFF); xfer(0xFF);
  }
  if (!sdhc && command(16, 512, 0xFF)) return 0;
  speed = 2;
  deselect();
  return 1;
}
static u8 start_read(u32 lba) {
  u16 n;
  u8 r;
  if (!sdhc) lba <<= 9;
  if (command(17, lba, 0xFF)) return 0;
  for (n = 0; n < 20000; ++n) {
    r = xfer(0xFF);
    if (r == 0xFE) return 1;
    if (r != 0xFF) return 0;
  }
  return 0;
}
u8 sd_dma(u32 lba, u32 addr) {
  if (!start_read(lba)) { deselect(); return 0; }
  ADR0 = (u8)addr;
  ADR1 = (u8)(addr >> 8);
  ADR2 = (u8)(addr >> 16);
  DMA = 0;
  while (SPI_ST & 0x80) ;
  xfer(0xFF); xfer(0xFF);
  deselect();
  return 1;
}
u8 sd_read(u32 lba) {
  if (!start_read(lba)) { deselect(); return 0; }
  read512(buf);
  xfer(0xFF); xfer(0xFF);       // CRC
  deselect();
  return 1;
}

// --- screen -------------------------------------------------------------------
static void vblank(void) {
  while (MSTAT & 0x80) ;
  while (!(MSTAT & 0x80)) ;
}
static void palette(u8 row, u8 pal) { DLS[row * 7 + 3] = (u8)(pal << 5); }     // 32 bytes wide
static u8 *cur;
static void cell(u8 x, u8 y) { cur = SCREEN + ((u16)y << 5) + x; }
static void put(u8 c) { *cur++ = c; }
static void at(u8 x, u8 y, const char *s) {
  cell(x, y);
  while (*s) put(*s++);
}
static void cls(void) {
  u16 i;
  u8 j;
  for (i = 0; i < 768; ++i) SCREEN[i] = ' ';
  for (j = 0; j < 24; ++j) palette(j, 0);
  palette(1, 1);                              // title
}
static void mark(u8 row, u8 sel) {            // a line of the list
  u8 i;
  const char *s = list[row].name;
  cell(1, row + 4);
  put(sel ? '>' : ' ');
  put(list[row].isdir ? '/' : ' ');
  for (i = 0; i < 28; ++i) {
    put(*s ? *s : ' ');
    if (*s) ++s;
  }
  palette(row + 4, sel ? 2 : 0);
}
void progress(u16 k, u16 total) {
  static u8 done;
  u8 n = (u8)(((u32)k * 24) / total);
  if (k == 0) {
    done = 0;
    if (rom_pal) at(4, 16, "PAL GAME - 50 HZ");
  }
  while (done < n) { cell(4 + done, 14); put('='); ++done; }
}
static const char *const msgs[] = {"", "NO SD CARD", "SD READ ERROR", "NOT FAT32", "BAD SIZE", "MAPPER NOT SUPPORTED"};

static u8 pad_now, pad_new;
static void readpad(void) {                 // bits: U D L R 1 2 = 0x01 0x02 0x04 0x08 0x10 0x20
  u8 old = pad_now, v, n = 0;
  v = ~SWCHA;
  if (v & 0x10) n |= 0x01;
  if (v & 0x20) n |= 0x02;
  if (v & 0x40) n |= 0x04;
  if (v & 0x80) n |= 0x08;
  if (INPT1 & 0x80) n |= 0x10;
  if (INPT0 & 0x80) n |= 0x20;
  pad_now = n;
  pad_new = pad_now & ~old;
}
static void launch(void) {
  vblank();
  CTRL = 0x60;                // display off
  MAPPER = rom_mapper;
  BMASK = rom_mask;
  REGION = rom_pal;
  POKEYCFG = rom_pokey;
  RAMCFG = rom_ram;
  LAUNCH = 0;
  for (;;) ;
}
static u32 dir_stack[6];
static u16 page_stack[6];
static u8 depth, sel;
static u32 dir;
static u16 page;

// Subirla en cada release (releases/README.md y la etiqueta de git).
#define VERSION "1.0.0"

static void title(void) {
  at(2, 1, "  TANG NANO 9K  ATARI 7800");
  at(4, 2, "VERSION " VERSION);
}

static void fail(void) {
  cls();
  title();
  at(4, 10, msgs[fat_err]);
  at(4, 13, "PRESS B");
  do { vblank(); readpad(); } while (!(pad_new & 0x10));
}

static void draw(void) {
  u8 i;
  cls();
  title();
  if (!list_len) at(4, 10, "NO A78 FILES HERE");
  for (i = 0; i < list_len; ++i) mark(i, i == sel ? 8 : 0);
  if (page) at(2, 21, "< LEFT");
  if (list_more) at(23, 21, "RIGHT >");
  // ayuda del mando Genesis (src/board/a7800_pad.v)
  at(2, 20, "B OPEN   C BACK");
  at(2, 22, "A=UP START=RESET Y=SEL Z=PAUSE");
  at(2, 23, "X=MENU   Y+Z 2S=EXIT");
}
static void move(u8 n) {
  mark(sel, 0);
  sel = n;
  mark(sel, 8);
}

static u8 rep;
static void browse(void) {
  u8 redraw;
  entry_t *e;
  depth = 0; dir = 0; page = 0; sel = 0;
  for (;;) {
    if (!fat_list(dir, page)) return;
    page = list_page;
    if (sel >= list_len) sel = list_len ? list_len - 1 : 0;
    draw();
    redraw = 0;
    while (!redraw) {
      vblank();
      readpad();
      if (pad_now & 0x0F) {                    // auto repeat
        if (++rep >= 14) { rep = 11; pad_new |= pad_now & 0x0F; }
      } else rep = 0;
      if ((pad_new & 0x02) && list_len) {
        if (sel + 1 < list_len) move(sel + 1);
        else if (list_more) { ++page; sel = 0; redraw = 1; }
        else if (page) { page = 0; sel = 0; redraw = 1; }
        else move(0);
      } else if ((pad_new & 0x01) && list_len) {
        if (sel) move(sel - 1);
        else if (page) { --page; sel = LIST_N - 1; redraw = 1; }
        else move(list_len - 1);
      } else if ((pad_new & 0x08) && list_more) { ++page; sel = 0; redraw = 1; }
      else if ((pad_new & 0x04) && page) { --page; sel = 0; redraw = 1; }
      else if ((pad_new & 0x20) && depth) {
        --depth; dir = dir_stack[depth]; page = page_stack[depth]; sel = 0; redraw = 1;
      } else if ((pad_new & 0x10) && list_len) {
        e = &list[sel];
        redraw = 1;
        if (e->isdir) {
          if (e->name[0] == '.' && e->name[1] == '.') {
            if (depth) { --depth; dir = dir_stack[depth]; page = page_stack[depth]; }
          } else if (depth < 6) {
            dir_stack[depth] = dir; page_stack[depth] = page; ++depth;
            dir = e->cl; page = 0;
          }
          sel = 0;
        } else {
          cls();
          title();
          at(4, 10, e->name);
          at(4, 12, "LOADING");
          if (fat_load(e->cl, e->size)) launch();
          fail();
          fat_err = 0;
        }
      }
    }
  }
}

static void video(void) {
  u8 i;
  u8 *d;
  u16 a;
  for (i = 0, d = DLS; i < 24; ++i, d += 7) {
    a = (u16)(SCREEN + ((u16)i << 5));
    d[0] = (u8)a;
    d[1] = 0x60;                // 5 byte header, indirect
    d[2] = (u8)(a >> 8);
    d[3] = 0;                   // palette 0, 32 bytes
    d[4] = 16;                  // x
    d[5] = 0; d[6] = 0;
  }
  EMPTY[0] = 0; EMPTY[1] = 0;
  d = DLL;                      // 3 blank zones, 24 text rows, 3 blank and 3 lines = 243
  for (i = 0; i < 31; ++i) {
    a = (u16)((i >= 3 && i < 27) ? DLS + (i - 3) * 7 : EMPTY);
    *d++ = i == 30 ? 0x02 : 0x07;
    *d++ = (u8)(a >> 8);
    *d++ = (u8)a;
  }
  BACKGRND = 0x92;
  IO(0x22) = 0x0F;              // palette 0: white
  IO(0x26) = 0xCA;              // palette 1: green (title)
  IO(0x2A) = 0x1E;              // palette 2: yellow (selection)
  OFFSET = 0;
  CHBASE = 0xC0;                // font
  a = (u16)DLL;
  DPPH = (u8)(a >> 8);
  DPPL = (u8)a;
}

void main(void) {
  video();
  cls();
  title();
  vblank();
  CTRL = 0x43;                  // DMA on, 320A
  for (;;) {
    fat_err = E_SD;
    if (sd_init() && fat_mount()) browse();
    fail();
  }
}
