# Versiones compiladas

`A7800.COR` es el bitstream para la Tang Nano 9K, listo para copiar a `CORES` en
la SD (444430 bytes). Se compila **sin la BIOS** (`BIOS=none bash tools/build.sh
pnr`). Cada version lleva su etiqueta en git.

| Version | Cambios |
|---|---|
| v1.0.0 | Control Sega Genesis (A salta, Start/Y/Z = Reset/Select/Pause); ayuda en el menu; volver a la flash interna |
