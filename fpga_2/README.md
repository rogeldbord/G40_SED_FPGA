# Negativos SED - Proyecto 2

Parte 2 de Vivado del trabajo G40 SED FPGA. Añadimos la salida de vídeo VGA a 640×480 @ 60 Hz y la comprobamos con un patrón de barras de colores.


## ¿Qué hace cada módulo?
- **`vga_timing`**: genera los sincronismos del estándar VGA 640×480 a 60 Hz. Cada línea tiene 800 píxeles (640 visibles + 16 de pórtico delantero + 96 de sincronismo + 48 de pórtico trasero) y cada imagen 525 líneas (480 + 10 + 2 + 33). Avanza un píxel por cada pulso de *enable* de 25 MHz. Entrega `hs` y `vs` (activos en bajo), una señal `active` (1 dentro de la zona visible) y los contadores `x` e `y`.
- **`vga_bars`**: patrón de prueba con 8 barras verticales de 80 píxeles (blanco, amarillo, cian, verde, magenta, rojo, azul y negro). Fuera de la zona visible la salida es negra, algo obligatorio en VGA.
- **`top`**: añade la salida VGA de 4 bits por canal (12 bits de color) a los módulos del proyecto 1. La placa convierte esos bits en una señal analógica con una red de resistencias (un conversor D/A).

## Testbench
- `tb_vga_timing`: mide el ancho y el periodo de HSYNC y VSYNC y cuenta los píxeles visibles por imagen, que deben ser 640 × 480 = 307 200.
- Es autoverificable: termina con un mensaje de OK o para con un error.

## Archivos
`vga_timing.vhd`, `vga_bars.vhd`, los del proyecto 1 (`reset_sync.vhd`, `clk_enable.vhd`, `led_blink.vhd`), `top.vhd`, `tb_vga_timing.vhd` y `nexys4ddr.xdc` (con los pines VGA).
