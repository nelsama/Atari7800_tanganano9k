# Atari 7800 para la Tang Nano 9K

Núcleo de Atari 7800 para la Sipeed Tang Nano 9K (Gowin GW1NR-LV9QN88PC6/I5). Reutiliza los bloques probados de
[Atari7800_MiSTer](https://github.com/MiSTer-devel/Atari7800_MiSTer) (MARIA, Sally 6502C, TIA, RIOT 6532, POKEY) y añade
lo específico de la placa: HDMI con audio (NTSC 480p y PAL 576p), cartuchos desde una SD FAT32 con menú de carpetas,
cartucho en la PSRAM con caché, mandos por pines y teclado por UART.

## Estado

| Fase | Contenido | Estado |
|---|---|---|
| 0 | Análisis y reutilización del core MiSTer | hecho |
| 1 | Consola completa, HDMI sincronizado al raster, cartucho de prueba | simulado |
| 2 | Cartucho en PSRAM con caché, audio TIA, mando | probado en placa |
| 3 | Menú SD con carpetas, PAL automático, POKEY, RAM de cartucho, SuperGame, Activision y Absolute | simulado; Jinks e Impossible Mission probados en placa |

Pendiente de probar en placa: menú SD, cambio PAL, POKEY, Double Dragon, Rampage y F-18 Hornet.
Detalle en [docs/FASE3.md](docs/FASE3.md).

## Cartuchos soportados

Formato `.a78` (cabecera de 128 bytes), detectado por la cabecera:

- Planos de 16, 32 y 48 KB; SuperGame (hasta 144 KB); RAM de cartucho en `$4000`; POKEY en `$4000` o `$0450`;
  Activision (128 KB) y Absolute (64 KB).
- NTSC o PAL según la cabecera; la salida HDMI cambia de modo sola.

No soportados: ACE, Souper, RAM con bancos o espejo, segundo POKEY o YM2151, modo 2600, pistola de luz
(carga pero no es jugable), interrupción del POKEY.

## Compilar

```
bash tools/build.sh pnr    # menú + bitstream: build/pnr/impl/pnr/a7800_top.fs
```

Requisitos: Gowin EDA 1.9.12.03, cc65 2.19 (`/d/cc65/bin`), Python (`py`), y para simular Verilator y g++.
También hay un proyecto del IDE: `ATARI7800_TN9K.gprj`.

### BIOS (opcional)

La BIOS **no se incluye** en el repositorio. Sin ella los juegos arrancan igual. Para incluirla en el bitstream:

```
BIOS=/ruta/a/7800.u7 bash tools/build.sh pnr
```

Mantén pulsado el botón 2 (C) del mando al soltar S1 para arrancar con ella (solo juegos NTSC). El bitstream resultante
contiene la BIOS: no lo publiques.

## Uso

Copia los `.a78` a una SD FAT32 (con carpetas si quieres). Al encender aparece el menú.

Mando Sega Genesis de 6 botones en un DB9 (SELECT en el pin 41), o joystick Atari.

| Genesis | En el menú | En el juego |
|---|---|---|
| Cruceta | mover el cursor y cambiar de página | joystick |
| B | abrir carpeta o juego | botón 1 |
| C | carpeta anterior | botón 2 |
| A | — | saltar (igual que arriba) |
| Start | abrir | Reset de la consola (o pin 86) |
| Y | — | Select (o pin 85) |
| Z | — | Pause |
| X (0,4 s) | — | volver al menú |
| Y + Z (2 s) | salir del core | salir del core |
| S2 | — | menú; 2 s: salir del core |
| S1 | reinicio | reinicio |

Salir del core: la FPGA arranca de nuevo desde la flash interna.

UART 115200 8N1 (USB de la placa): `wasd`/flechas, espacio/`z`/Enter = botón 1, `x`/Backspace = botón 2,
`o` Select, `r` Reset, `p` Pausa, `m` menú, `?` ayuda. Dificultad fija B/B, TV en color, un solo jugador.

LEDs: 0 PLL, 1 latido, 2 botón, 4 copia SD, 5 menú.

## Simulación

`sim/run_core.sh` ejecuta el core completo con Verilator, con modelo de HDMI (NTSC/PAL) y de SD. Variables de
entorno: `SDIMG`, `SHOT`, `BIOS`, y secuencias de mando por rango de cuadros (`DOWN`, `FIRE`, …). Detalle en
[docs/FASE3.md](docs/FASE3.md).

## Estructura

```
src/a7800/    consola (envoltorio del top de MiSTer)
src/mister/   MARIA, Sally, TIA, RIOT, POKEY (Atari7800_MiSTer, MIT)
src/board/    top, PSRAM + caché, mappers, HDMI, SPI, UART, pines
menu/         menú de la SD en C (cc65), corre en el 6502 de la consola
sim/          simulación Verilator
tools/        scripts de compilación
docs/         notas por fase
```

## Licencias

Ver [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). MARIA/TIA/RIOT/POKEY/6502: MIT (MiSTer); HDMI y PSRAM:
Apache 2.0. Las BIOS y las ROMs de juegos no se distribuyen ni se incluyen en el repositorio.
