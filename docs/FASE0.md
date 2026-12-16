# Fase 0: ¿cabe el Atari 7800 en la Tang Nano 9K?

Base: [Atari7800_MiSTer](https://github.com/MiSTer-devel/Atari7800_MiSTer) (MIT, commit 7bd1fde), en
`ref/Atari7800_MiSTer`. Copia de trabajo en `src/mister/`.

## Síntesis de cada bloque por separado (Gowin 1.9.12.03, GW1NR-9C, sin E/S)

| Bloque | LUT | ALU | Registros | Otros |
|---|---|---|---|---|
| MARIA | 1847 | 39 | 1019 | 64 SSRAM |
| Sally (6502C) | 964 | 24 | 247 | |
| TIA | 891 | 96 | 579 | |
| RIOT (6532) | 258 | 6 | 74 | 1 BSRAM |
| POKEY | 626 | 51 | 430 | 1 multiplicador |

Se repite con `bash tools/measure.sh`.

## Estimación del sistema completo

HDMI, PSRAM, SD, UART y lógica de unión se toman del core de ColecoVision de la misma placa (unas 1550 LUT,
390 ALU y 1040 registros), más unas 250 LUT para el mapa de memoria y los cambios de banco.

| Configuración | Lógica (de 8640) |
|---|---|
| sin POKEY | unas 6800 (79 %) |
| con POKEY | unas 7500 (87 %) |

La BSRAM sobra (unos 14 de 26 bloques). Es una estimación: no se ha hecho place and route ni análisis de
tiempos, y con esta ocupación el cierre de tiempos puede costar.

## Cambios a los fuentes de MiSTer

- `TIA.sv`: `i_out`, `paddle_read`, `col` y `lum` declarados `output reg` (Gowin lo exige).
- MARIA y RIOT necesitan `cache_ram.v` (usa su rama portable, sin primitivas de Altera).

## Pendiente antes de dar la viabilidad por cerrada

- Relojes: ver qué frecuencias exige el diseño de MiSTer y si salen de los dos PLL de la placa.
- Ancho de banda: MARIA lee los gráficos del cartucho por DMA; hay que comprobar la latencia de la PSRAM.
