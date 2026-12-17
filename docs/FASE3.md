# Fase 3: menú de la SD, teclado por UART y bancos SuperGame

## Uso

1. Tarjeta SD en FAT32 con archivos `.a78` (o `.bin`), en la raíz o en carpetas.
2. Cargar el `.fs`. Aparece la lista: arriba/abajo para moverse, izquierda/derecha cambia de página.
3. **Botón 1** abre una carpeta o carga el juego; **botón 2** vuelve.
4. **S2** vuelve al menú desde un juego. **S1** reinicia todo.
5. Para que los juegos arranquen con la BIOS, mantener el botón 2 al soltar S1. El menú no la usa.

| Control | En el juego |
|---|---|
| Mando y botones | jugador 1 |
| Pin 85 / pin 86 | Select / Reset |
| S2 | menú |

Teclado por el USB de la placa (115200 8N1): `w a s d` o flechas, espacio/`z`/Enter = botón 1,
`x`/Backspace = botón 2, `o` Select, `r` Reset, `p` Pause, `m` menú, `?` ayuda.

LEDs: 0 enganchado al raster, 1 latido, 2 botón pulsado, 4 copiando desde la SD, 5 en el menú.

## Cartuchos admitidos

| Tipo | Estado |
|---|---|
| Planos hasta 48 KB | sí |
| SuperGame 128 KB y 144 KB (también 256 KB, sin probar) | sí |
| Con POKEY en `$4000` o `$0450` (Ballblazer, Commando Europe, Sentinel) | sí, con sonido (POKEY de Atari7800_MiSTer mezclado con el TIA); sin segundo POKEY ni interrupciones del POKEY |
| SuperGame con 16 KB de RAM en `$4000` (Impossible Mission, Jinks) | sí; la RAM está en la PSRAM, detrás de la caché |
| Activision (128 KB, bancos de 8 KB: Double Dragon, Rampage) | sí |
| Absolute (64 KB: F-18 Hornet) | sí |
| RAM por bancos o en espejo, ACE, Souper, bancos mayores de 128 KB | no: "MAPPER NOT SUPPORTED" |

El modo 2600 no existe.

## PAL

El byte de región de la cabecera `.a78` decide el modo al cargar el juego (sin cabecera: NTSC). En PAL:

| | NTSC | PAL |
|---|---|---|
| Líneas de la consola | 263 | 313 |
| HDMI | 720x480, 858 x 526, 59,83 Hz | 720x576, 864 x 626, 49,92 Hz |
| Líneas mostradas | 240 de 242 | 288 de 292 |
| Paleta | NWARM | PWARM (de Atari7800_MiSTer) |

La tele cambia de modo al arrancar un juego PAL y vuelve a 480p al volver al menú. Con BIOS solo se usa
la NTSC: los juegos PAL arrancan sin BIOS. En la simulación (`Centipede (Europe)`) llegan 313 líneas por
cuadro, sin líneas atrasadas.

## Cómo funciona

- El menú (`menu/`, C con cc65) lo ejecuta el propio 6502 de la consola desde BSRAM, en `$C000-$FFFF`, con
  MARIA en modo texto de 32 x 24. El lector FAT32 y el SPI vienen del core de ColecoVision.
- Registros del cargador en `$4000` (solo en el menú): ver la cabecera de `src/board/a7800_core.sv`.
- La SD se copia a la PSRAM por hardware, sector a sector. El mapper y el número de bancos salen de la
  cabecera `.a78`.
- `bash menu/build.sh` compila el menú; `bash tools/build.sh pnr` lo hace y compila el bitstream.

## Simulación

`SDIMG` apunta a una imagen creada con `py sim/mkimg.py`; `UP DOWN LEFT RIGHT FIRE BTN2 MENU` mantienen
entradas en rangos de cuadros:

```
SDIMG=build/sd.img FIRE=12-14 SHOT=120 bash sim/run_core.sh 130
```

La imagen con juegos no se publica.
