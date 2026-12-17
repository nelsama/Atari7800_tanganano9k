#!/usr/bin/env bash
# sim/run_core.sh [frames] : Verilator simulation of a7800_core (the board's 21.6 MHz domain).
# Needs the generated files of tools/build.sh (src/board/rom_cfg.vh, test_rom.hex).
set -euo pipefail
export PATH=/c/msys64/ucrt64/bin:$PATH
ROOT=$(cd "$(dirname "$0")/.." && pwd); W=$(cd "$ROOT" && pwd -W); O=$ROOT/build/core; mkdir -p "$O"
export VERILATOR_ROOT=C:/msys64/ucrt64/share/verilator
V=$VERILATOR_ROOT/include; M=$W/src/mister
if [ "${SKIP_BUILD:-0}" = 0 ]; then
  verilator_bin --cc --exe -Wno-fatal --public-flat-rw --top-module a7800_core "+incdir+$W/src/board" -Mdir "$W/build/core/obj" \
    $M/6502/mos6502_pkg.sv $M/6502/mos6502_alu.sv $M/6502/mos6502_decode.sv $M/6502/mos6502_dp.sv \
    $M/6502/mos6502_ctl.sv $M/6502/mos6502.sv $M/6502/sally.sv $M/Maria/DMA.sv $M/Maria/control.sv \
    $M/Maria/line_ram.sv $M/Maria/video_sync.sv $M/Maria/maria.sv $M/TIA.sv $M/RIOT/M6532.sv $M/cache_ram.v $M/Pokey/pokey_cells.sv $M/Pokey/pokey_clkdiv.sv $M/Pokey/pokey_clkgen.sv $M/Pokey/pokey_poly.sv $M/Pokey/pokey_chan.sv $M/Pokey/pokey_audio.sv $M/Pokey/pokey_mixer.sv $M/Pokey/pokey_irq.sv $M/Pokey/pokey_kbd.sv $M/Pokey/pokey_pots.sv $M/Pokey/pokey_serial.sv $M/Pokey/pokey_bus.sv $M/Pokey/pokey.sv $M/Pokey/pokey_adapter.sv \
    "$W/src/a7800/a7800_glue.sv" "$W/src/a7800/a7800_sys.sv" "$W/src/board/a7800_core.sv" "$W/src/board/a7800_spi.v" "$W/sim/tb_core.cpp" \
    > "$O/verilator.log" 2>&1 || { grep -E "%Error" "$O/verilator.log" | head -15; exit 1; }
  (cd "$O/obj" && g++ -O2 -I. -I$V -I$V/vltstd -DVERILATOR=1 -DVM_COVERAGE=0 -DVM_SC=0 -DVM_TIMING=0 -DVM_TRACE=0 \
    -DVM_TRACE_FST=0 -DVM_TRACE_VCD=0 -DVM_VPI=0 -faligned-new -w -o ../tb.exe "$W/sim/tb_core.cpp" \
    ./*.cpp $V/verilated.cpp $V/verilated_threads.cpp)
fi
rm -f "$O"/*.ppm
"$O/tb.exe" "${1:-12}" "$W/build/core" "$W/src/board/palette.hex" "$W/src/board/palette_pal.hex"
for f in "$O"/*.ppm; do py -I "$W/sim/topng.py" "$(cygpath -w "$f")" "$(cygpath -w "${f%.ppm}.png")"; done
