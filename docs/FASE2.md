# Fase 2: en la placa (HDMI, PSRAM, mandos)

## Estado

**Probado en la placa y funcionando** (imagen, mando, sonido y arranque con BIOS).

Bitstream: `build/pnr/impl/pnr/a7800_top.fs`

| Recurso | Usado |
|---|---|
| Lógica | 5444 / 8640 (63 %) |
| Registros | 2541 / 6771 (38 %) |
| CLS | 3705 / 4320 (86 %) |
| BSRAM | 20 / 26 |
| Tiempos | sin violaciones de setup ni hold |

## Cómo funciona

| Archivo | Qué es |
|---|---|
| `src/board/a7800_top.v` | PLL, reset, pines, PSRAM, HDMI y DAC sigma-delta |
| `src/board/a7800_core.sv` | enganche al raster, caché del cartucho, copia del cartucho de prueba, audio |
| `src/board/a7800_hdmi.v` | buffer de línea, paleta NWARM, HDMI 858 x 526 (59,83 Hz) |

- **Sincronía.** Manda el HDMI. La consola avanza a 21,6 MHz cuando puede y se detiene al empezar cada
  línea visible hasta que llega su turno. La media es de una línea de consola por cada dos líneas HDMI.
- **Cartucho.** Está en la PSRAM, con una caché de 8 KB en BSRAM delante. La PSRAM sola no llega a tiempo
  para la CPU: ante un fallo de caché la consola se congela hasta que llega el dato.

## BIOS

El arranque normal no usa BIOS. Manteniendo el **botón 2** al soltar el reinicio (S1) se arranca con la
BIOS NTSC de 4 KB (MD5 `0763f1ffb006ddbe32e52d497ee848ae`), que `tools/build.sh` mete en el bitstream
(variable `BIOS` para otra ruta). En simulación muestra el logo de Atari y, como el cartucho de prueba no
está firmado, apaga MARIA y pasa a modo 2600, que no existe aquí: la pantalla queda sin actualizar.
`BIOS=1 bash sim/run_core.sh 90` lo reproduce.

No publicar `src/board/bios.hex` ni el `.fs`: contienen la BIOS.

## Comprobado en simulación (`bash sim/run_core.sh`)

- Imagen de 320 x 242 estable en todos los cuadros, sin líneas atrasadas ni pérdida de enganche.
- Sprite que se mueve, más rápido con el mando a la derecha.
- Tono al pulsar fuego: 1197 Hz (teórico 1207).
- Margen con este cartucho: unos 98 000 ciclos por cuadro esperando al raster (de unos 361 000).

El cartucho de prueba es diminuto y cabe entero en la caché. Un juego real fallará más en caché;
cada fallo cuesta unos 8 ciclos, así que hay margen para miles por cuadro, pero no está medido.

## Prueba en la placa

Cargar el `.fs`. Debe verse fondo azul con un pequeño sprite que se mueve hacia la derecha.

| Control | Efecto |
|---|---|
| Botón 2 mantenido al soltar S1 | arranca con la BIOS (LED 3 mientras se pulsa) |
| Mando derecha | el sprite va más rápido |
| Botón de fuego | suena un tono |
| S1 (pin 4) | reinicio del sistema |
| S2 (pin 3) | Pause |
| Pin 85 / pin 86 | Select / Reset de la consola |

LEDs: 0 enganchado al raster, 1 latido, 2 algún botón pulsado, 4 copiando el cartucho.

## Pendiente

- Menú en SD y UART.
- Probar juegos reales (hacen falta archivos `.a78`).
- Cartuchos con bancos, POKEY, segundo mando, modo 2600.
