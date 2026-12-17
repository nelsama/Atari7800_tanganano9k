# Código de terceros

| Parte | Origen | Licencia |
|---|---|---|
| `src/mister/` (incluido el POKEY), y el código de `src/a7800/` copiado de `top.sv` | Atari7800_MiSTer (MiSTer-devel). Cambio: en `TIA.sv`, `i_out`, `paddle_read`, `col` y `lum` son `output reg` | MIT (`src/mister/LICENSE-MiSTer`) |
| `src/board/palette.hex` | paleta NWARM de Atari7800_MiSTer | MIT |
| `src/board/hdmi/`, `src/memory/psram_chan.vhd` | fpga-6502-16k / SMS_tanganano9k. Cambio: `hdmi_tx.vhd` con cuadro de 526 líneas | Apache 2.0 (`LICENSE-APACHE-2.0.txt`) |
| `menu/fat.c`, `menu/menu.c`, `menu/font8x8.s`, SPI, UART | core ColecoVision de la misma placa | propio |

Las BIOS y las ROMs de juegos no se distribuyen.
