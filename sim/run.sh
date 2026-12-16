#!/usr/bin/env bash
# sim/run.sh [cart.bin] [frames] : Verilator simulation of a7800_sys. Without a cart it
# assembles rom/test1.s (cc65). Pictures (PPM) go to build/sim. SKIP_BUILD=1 reuses the binary.
set -euo pipefail
export PATH=/c/msys64/ucrt64/bin:$PATH
ROOT=$(cd "$(dirname "$0")/.." && pwd); W=$(cd "$ROOT" && pwd -W); O=$ROOT/build/sim; mkdir -p "$O"
CC65=${CC65:-/d/cc65/bin}
CART=${1:-}; FRAMES=${2:-6}
if [ -z "$CART" ]; then
  "$CC65/ca65" -o "$O/test1.o" "$W/rom/test1.s"
  "$CC65/ld65" -C "$W/rom/cart16.cfg" -o "$O/test1.bin" "$O/test1.o"
  CART=$O/test1.bin
fi
if [ "${SKIP_BUILD:-0}" = 0 ]; then
  export VERILATOR_ROOT=C:/msys64/ucrt64/share/verilator
  V=$VERILATOR_ROOT/include
  M=$W/src/mister
  verilator_bin --cc --exe -Wno-fatal --top-module a7800_sys -Mdir "$W/build/sim/obj" \
    $M/6502/mos6502_pkg.sv $M/6502/mos6502_alu.sv $M/6502/mos6502_decode.sv $M/6502/mos6502_dp.sv \
    $M/6502/mos6502_ctl.sv $M/6502/mos6502.sv $M/6502/sally.sv $M/Maria/DMA.sv $M/Maria/control.sv \
    $M/Maria/line_ram.sv $M/Maria/video_sync.sv $M/Maria/maria.sv $M/TIA.sv $M/RIOT/M6532.sv $M/cache_ram.v \
    "$W/src/a7800/a7800_glue.sv" "$W/src/a7800/a7800_sys.sv" "$W/sim/tb.cpp" > "$O/verilator.log" 2>&1 \
    || { grep -E "%Error" "$O/verilator.log" | head -15; exit 1; }
  (cd "$O/obj" && g++ -O2 -I. -I$V -I$V/vltstd -DVERILATOR=1 -DVM_COVERAGE=0 -DVM_SC=0 -DVM_TIMING=0 -DVM_TRACE=0 \
    -DVM_TRACE_FST=0 -DVM_TRACE_VCD=0 -DVM_VPI=0 -faligned-new -w -o ../tb.exe "$W/sim/tb.cpp" \
    ./*.cpp $V/verilated.cpp $V/verilated_threads.cpp)
fi
rm -f "$O"/*.ppm
"$O/tb.exe" "$CART" "$FRAMES" "$W/build/sim"
for f in "$O"/*.ppm; do [ -f "$f" ] && py -I -c "
import sys,zlib,struct
d=open(sys.argv[1],'rb').read(); w,h=map(int,d.split(b'\n')[1].split()); px=d[d.index(b'255\n')+4:]
raw=b''.join(b'\0'+px[y*w*3:(y+1)*w*3] for y in range(h))
def ch(t,b): return struct.pack('>I',len(b))+t+b+struct.pack('>I',zlib.crc32(t+b))
open(sys.argv[2],'wb').write(b'\x89PNG\r\n\x1a\n'+ch(b'IHDR',struct.pack('>IIBBBBB',w,h,8,2,0,0,0))+ch(b'IDAT',zlib.compress(raw))+ch(b'IEND',b''))
" "$(cygpath -w "$f")" "$(cygpath -w "${f%.ppm}.png")"; done
