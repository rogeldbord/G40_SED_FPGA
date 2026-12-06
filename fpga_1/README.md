# Negativos SED - Proyecto 1

Parte 1 de Vivado del trabajo G40 SED FPGA. Implementamos reloj único de 100MHz, reset limpio y un LED que demuestra que la placa funciona.


## ¿Qué hace cada módulo?
- **`reset_sync`**: convierte el botón CPU RESET (activo en bajo) en un reset `rst` activo en alto y sincronizado con el reloj. Se activa al instante (asíncrono) pero se libera alineado con el reloj, con dos biestables. Así todo el diseño sale del reset a la vez y se evita la metaestabilidad.
- **`clk_enable`**: genera un pulso de 1 ciclo cada 4 ciclos de reloj, es decir, 25 MHz a partir de 100 MHz. Todo el diseño sigue con un único reloj y usa este pulso como *enable*.
- **`led_blink`**: un contador que avanza con cada pulso de `enable` y cuyo bit más alto hace parpadear un LED .
- **`top`**: une los tres. `led(0)` parpadea y `led(1)` se enciende mientras el reset está activo.

## Testbench
- `tb_clk_enable`: tras el reset, `en` debe ser un pulso de 1 ciclo cada 4 ciclos.
- `tb_top`: con parámetros pequeños, `led(0)` parpadea y `led(1)` indica el reset mientras se pulsa el botón.
- Ambos son autoverificables: terminan con un mensaje de OK o paran con un error.

## Archivos
`reset_sync.vhd`, `clk_enable.vhd`, `led_blink.vhd`, `top.vhd`, `tb_clk_enable.vhd`, `tb_top.vhd` y el archivo de restricciones `nexys4ddr.xdc` (reloj, botón y LED).

