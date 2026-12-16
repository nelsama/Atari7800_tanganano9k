#!/usr/bin/env bash
# menu/build.sh : menu.c -> src/board/menu.hex (16 KB, cc65)
set -euo pipefail
cd "$(dirname "$0")"; CC65=${CC65:-/d/cc65/bin}; O=../build/menu; mkdir -p $O
py -I make_font.py $O/font.s
for f in menu fat; do "$CC65/cc65" -t none -Oirs --static-locals -I . -o $O/$f.s $f.c; "$CC65/ca65" -o $O/$f.o $O/$f.s; done
"$CC65/ca65" -o $O/crt0.o crt0.s
"$CC65/ca65" -o $O/font.o $O/font.s
"$CC65/ld65" -C menu.cfg -m $O/menu.map -o $O/menu.bin $O/crt0.o $O/menu.o $O/fat.o $O/font.o none.lib
py -I -c "import sys; d=open(sys.argv[1],'rb').read(); assert len(d)==16384; open(sys.argv[2],'w').write(''.join('%02x\n' % b for b in d))" $O/menu.bin ../src/board/menu.hex
grep -E "^(CODE|RODATA|DATA|BSS) " $O/menu.map
