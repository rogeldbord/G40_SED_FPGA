# Negativos SED - Proyecto 3

Parte 3 de Vivado del trabajo G40 SED FPGA. La imagen deja de ser un patrón calculado y pasa a leerse de una memoria de imagen (framebuffer) en BRAM, escalada ×2 hasta 640×480.


## ¿Qué hace cada módulo?
- **`framebuffer`**: memoria de 320×240 píxeles con 12 bits por píxel (RGB444, 4 bits por canal), en BRAM de doble puerto. Tiene un puerto de escritura (que usará la recepción SPI) y otro de lectura síncrona: el dato llega 1 ciclo de reloj después de cambiar la dirección. Arranca con un patrón de prueba (barras, rampa de grises y tablero).
- **`vga_fb_reader`**: recorre la memoria mientras `vga_timing` recorre la pantalla. Escala la imagen ×2 (cada píxel se repite en 2 columnas y 2 filas) con la dirección `(y/2)·320 + (x/2)`. Como la BRAM tarda un ciclo, retrasa un ciclo `hs`, `vs` y `active` para que lleguen alineados con el color.
- **`fb_pkg`**: constantes (tamaño y bits) y la función del patrón de prueba, compartidas por el diseño y los testbenches.
- **`top`**: proyecto 1 + temporización VGA + framebuffer + lector. El puerto de escritura queda sin usar hasta la recepción por SPI.

## Testbench
- `tb_framebuffer`: escritura y lectura de la memoria, con su latencia de un ciclo.
- `tb_fb_vga`: simula imágenes completas de extremo a extremo y comprueba cada píxel de pantalla y que los sincronismos van alineados.
- Ambos son autoverificables: terminan con un mensaje de OK o paran con un error.

## Archivos
`fb_pkg.vhd`, `framebuffer.vhd`, `vga_fb_reader.vhd`, `top.vhd`, los de los proyectos anteriores, `tb_framebuffer.vhd`, `tb_fb_vga.vhd` y `nexys4ddr.xdc`.
