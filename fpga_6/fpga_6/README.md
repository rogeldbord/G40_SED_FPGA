# Negativos SED - Proyecto 6

Partes 5 y 6 de Vivado del trabajo G40 SED FPGA. Parte del Proyecto 4 (con el `spi_slave` de Adrián) y completa la recepción de la imagen desde la STM32 y el uso de los parámetros de la cabecera.

## Qué añade esta parte

**Parte 5: recepción**
- **`crc16_pkg`**: CRC16-CCITT (0x1021, inicial 0xFFFF), el mismo que en la STM32 y en Python.
- **`rx_datapath`**: guarda la cabecera, comprueba el CRC, el índice de cada bloque, junta los bytes en píxeles de 24 bits y los escribe en el framebuffer (bloque × 160 + n).
- **`rx_fsm`**: máquina de estados de 8 estados (IDLE, RX_HEADER, CHECK_HEADER, WAIT_BLOCK, RX_BLOCK, CHECK_BLOCK, DONE y ERROR). Genera `ready` y `err` hacia la STM32 y tiene un watchdog de 100 ms.

**Parte 6: parámetros de la cabecera**
- **`hdr_params`**: pasa el color base, el modo y los niveles de la cabecera al pipeline. Las ganancias se sacan de una ROM (65280 / base). Hasta que llega la primera cabecera se usan las ganancias fijas y los switches.
- **`pixel_pipeline`**: nueva etapa de niveles (lo, hi) entre la inversión y el B/N. La latencia pasa de 5 a 7 ciclos.

**`top` y XDC**
- SPI en el Pmod JA: JA1 `spi_cs_n`, JA2 `spi_sck`, JA3 `spi_mosi`, JA4 `spi_ready`, JA7 `spi_err`.
- LEDs: 0 parpadeo, 1 reset, 2 cabecera cargada, 3 error, 5..4 estado (00 espera, 01 recibir, 10 mostrar, 11 error).

## Protocolo

- Cabecera (un CS_n, 16 B): A5 5A, tipo 01, versión 01, ancho 320, alto 240, color base R G B, modo, nivel lo, nivel hi, CRC16 de los bytes 0-13.
- Modo: bits 2..0 brillo, 3 B/N, 4 dithering, 5 bypass.
- Bloque (un CS_n, 484 B): índice (2 B) + 160 píxeles RGB (480 B) + CRC16 de lo anterior. 480 bloques en orden.
- `ready` = 1 cuando se puede mandar la siguiente trama (baja mientras se recibe, su subida es el ACK). `err` = 1 si falla un CRC, el formato, el índice, un bloque llega cortado o pasan 100 ms sin datos. `err` se borra con la siguiente transferencia.
- Campos de 2 bytes en big endian.

## Simulación

Testbenches autoverificables (todos pasan en GHDL):

| Testbench | Qué comprueba |
|---|---|
| tb_rx | Imagen completa de 480 bloques (76 800 píxeles en su dirección) y errores: CRC de cabecera, magic, CRC de bloque, índice, bloque cortado, watchdog y recuperación |
| tb_top_spi | El top desde los pines: cabecera, bloque, error, LEDs y reset |
| tb_hdr_params | Ganancias, modo y niveles de la cabecera |
| tb_vectores_python | Pipeline frente a Python píxel a píxel |
| tb_spi_slave, tb_pixel_pipeline, tb_framebuffer(_img), tb_fb_vga(_img), tb_top | Los de las partes anteriores |

## Cómo abrirlo

En Vivado: *Tools > Run Tcl Script* y elegir `crear_proyecto.tcl`. Crea el proyecto en `vivado/` con todas las fuentes y un conjunto de simulación por testbench.

Para `tb_vectores_python` hay que generar antes `sim/vectores.txt`:

```
python python/negativo_sd.py convertir foto.png -o PRUEBA.BIN
python python/negativo_sd.py vectores PRUEBA.BIN -o sim/vectores.txt
```

Con GHDL: `./run_sims.sh foto.png`.

## Pendiente

- Sintetizar e implementar en Vivado y comprobar tiempos (WNS) y BRAM.
- Prueba en placa con la STM32.
