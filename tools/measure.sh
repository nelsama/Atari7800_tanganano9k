#!/usr/bin/env bash
# tools/measure.sh : synthesizes each MiSTer Atari7800 block alone (no I/O) to size it.
GW_SH=${GW_SH:-/c/Gowin/Gowin_V1.9.12.03_x64/IDE/bin/gw_sh.exe}
ROOT=$(cd "$(dirname "$0")/.." && pwd -W); R=$ROOT/src/mister
run() {  # name top files...
  local n=$1 top=$2; shift 2; local d=$ROOT/build/measure/$n; mkdir -p "$d"
  { echo "set_device GW1NR-LV9QN88PC6/I5 -device_version C"
    for f in "$@"; do case $f in *.vhd) t=vhdl;; *) t=verilog;; esac; echo "add_file -type $t {$R/$f}"; done
    echo "set_option -verilog_std sysv2017"
    echo "set_option -top_module $top"
    echo "set_option -output_base_name $n"
    echo "set_option -disable_io_insertion 1"
    echo "run syn"; } > "$d/b.tcl"
  ( cd "$d" && "$GW_SH" b.tcl > out.log 2>&1 )
  echo "== $n"; grep -E "^ERROR" "$d/out.log" | head -5
}
S="6502/mos6502_pkg.sv 6502/mos6502_alu.sv 6502/mos6502_decode.sv 6502/mos6502_dp.sv 6502/mos6502_ctl.sv 6502/mos6502.sv 6502/sally.sv"
run maria maria Maria/DMA.sv Maria/control.sv Maria/line_ram.sv Maria/video_sync.sv Maria/maria.sv cache_ram.v
run sally sally $S
run tia TIA TIA.sv
run riot M6532 RIOT/M6532.sv cache_ram.v
run pokey pokey Pokey/pokey_cells.sv Pokey/pokey_clkdiv.sv Pokey/pokey_clkgen.sv Pokey/pokey_poly.sv Pokey/pokey_chan.sv Pokey/pokey_audio.sv Pokey/pokey_mixer.sv Pokey/pokey_irq.sv Pokey/pokey_kbd.sv Pokey/pokey_pots.sv Pokey/pokey_serial.sv Pokey/pokey_bus.sv Pokey/pokey.sv cache_ram.v
