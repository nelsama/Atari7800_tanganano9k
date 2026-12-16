#!/usr/bin/env python3
"""make_font.py font.s : the 8x8 font in MARIA character-mode layout (8 pages of 256
characters; page 7 holds the top row). Glyphs from font8x8.s (index = ASCII)."""
import os, re, sys
here = os.path.dirname(os.path.abspath(__file__))
glyphs = [int(x, 16) for l in open(os.path.join(here, 'font8x8.s')) if '.byte' in l
          for x in re.findall(r'\$([0-9a-fA-F]{2})', l)]
assert len(glyphs) == 128 * 8, len(glyphs)
with open(sys.argv[1], 'w') as f:
    f.write('.segment "FONT"\n')
    for page in range(8):
        row = [0] * 256
        for c in range(32, 128):
            row[c] = glyphs[c * 8 + 7 - page]
        for i in range(0, 256, 16):
            f.write('  .byte ' + ','.join('$%02x' % b for b in row[i:i + 16]) + '\n')
