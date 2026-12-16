# Fase 1: consola mínima en simulación

## Qué hay

| Archivo | Qué es |
|---|---|
| `src/a7800/a7800_sys.sv` | MARIA + Sally + TIA + RIOT + 4 KB de RAM, cableado como `top.sv` de MiSTer |
| `src/a7800/a7800_glue.sv` | `cpu_phase_controller`, `ctrl_reg` y `M6502C`, copiados sin cambios de MiSTer |
| `src/mister/` | módulos de MiSTer (MIT, ver `LICENSE-MiSTer`) |
| `rom/test1.s`, `cart16.cfg` | cartucho de prueba de 16 KB (cc65) |
| `sim/tb.cpp`, `sim/run.sh` | simulación con Verilator; `bash sim/run.sh [cart.bin] [cuadros]`, `SHOT=4,8` |

## Comprobado en simulación

- Arranque sin BIOS desde el vector de reset del cartucho.
- CPU con RAM; lista de pantalla en RAM y gráficos leídos por DMA desde el cartucho.
- MARIA modo 160A: fondo, un sprite de 16x16 en su zona, con los tres colores, que avanza 1 `hpos` por cuadro.
- Cuadro de 908 x 263 ciclos del reloj de 14,318 MHz; 320 x 242 píxeles visibles.

## Sin probar

- RIOT (mandos) y TIA (sonido, botones): instanciados pero no ejercitados.
- Otros modos de MARIA, modo indirecto, DLI/NMI, WSYNC.
- Mappers de cartucho (solo cartuchos planos de hasta 48 KB). Juegos reales.
- Latencia de la PSRAM: en la simulación el cartucho responde en un ciclo.

## Notas para la placa

- El cuadro son 263 líneas y el HDMI actual trabaja con 262,5: habrá que hacer el cuadro HDMI de 526 líneas
  para enganchar línea a línea, como en el ColecoVision (`ce` detiene toda la consola).
- Reloj: 14,4 MHz saldría del mismo PLL (86,4 / 6) o con `ce` 2 de 3 sobre los 21,6 MHz.
