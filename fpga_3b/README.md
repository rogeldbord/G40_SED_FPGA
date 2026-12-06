# Negativos SED - Proyecto 3b

Parte 3b de Vivado del trabajo G40 SED FPGA. Es el paso intermedio entre el framebuffer del proyecto 3 y el receptor SPI: la imagen que se lee de la memoria es ahora un **negativo** (24 bits por píxel), y entre la memoria y la pantalla hay un **pipeline de procesado** que lo convierte a positivo en hardware. Se prueba primero con un negativo sintético y después con la foto real de un negativo (Kodak GC 400).


## ¿Qué hace cada módulo?
- **`fb_pkg`**: constantes (tamaño 320×240, 24 bits por píxel, 17 bits de dirección), la escena de prueba y el **modelo de referencia** del procesado, compartidos por el diseño y los testbenches.
  - `scene_pos`: escena en positivo (borde blanco, 8 barras de color, rampa de grises y tablero).
  - `scene_neg`: la misma escena convertida en negativo sintético, con tinte naranja (`n = BASE · (255 − p) / 255`, con base R235 G150 B85).
  - `gain_apply` y `model_out`: calculan en VHDL, paso a paso, lo que debe salir del pipeline para un píxel dado. Los testbenches comparan contra esto.
- **`framebuffer`**: memoria de 320×240 píxeles con **24 bits por píxel** (8 por canal), en BRAM de doble puerto. Puerto de escritura (lo usará la recepción SPI) y puerto de lectura síncrona (el dato llega 1 ciclo después de cambiar la dirección). Arranca con una imagen según el parámetro `USE_IMG`:
  - `USE_IMG = false`: el negativo sintético (`scene_neg`).
  - `USE_IMG = true`: la foto real convertida (`IMG_ROM` de `img_pkg`).
  - Lleva el atributo `cascade_height = 1` para evitar que Vivado encadene bloques BRAM (el DRC DXSTAT-2 falla con esta memoria de 76 800 posiciones).
- **`img_pkg`**: **generado** por el script de Python, no se edita a mano. Contiene los 76 800 píxeles de 24 bits de la foto, ya en el dominio del negativo (tal como lo vería el escáner), el color base medido (R151, G72, B37) y las ganancias de la máscara naranja: 432, 907 y 1764 (formato U4.8).
- **`vga_fb_reader`**: recorre la memoria mientras `vga_timing` recorre la pantalla. Escala ×2 (cada píxel se repite en 2 columnas y 2 filas) con la dirección `(y/2)·320 + (x/2)`. Ya **no saca color**: el dato de la BRAM va directo al pipeline. Retrasa 1 ciclo `hs`, `vs`, `active` y `x mod 4`, `y mod 4` para que lleguen alineados con el píxel que sale de la BRAM.
- **`pixel_pipeline`**: procesa cada píxel en 5 etapas registradas, a un píxel por ciclo (5 ciclos de latencia):
  1. **Ganancia** por canal (distinta para R, G y B): se multiplica `n · ganancia`.
  2. **Redondeo, saturación a 255 e inversión**: `t = min(255, (n·ganancia + 128) / 256)`, `p = 255 − t`. Con el bypass activado se salta este paso.
  3. **Blanco y negro** opcional: `Y = (77R + 150G + 29B) / 256`.
  4. **Brillo**: suma `8 × brillo` con saturación en 255 (se salta con el bypass).
  5. **Cuantización a 4 bits por canal con dithering Bayer 4×4** opcional, y negro fuera de la zona visible.
  - Los controles (`bypass`, `bw`, `dither_en`, `bright`) son estáticos: vienen de los interruptores ya sincronizados.
- **`top`**: reloj, reset, temporización VGA, framebuffer, lector y pipeline. Con `USE_IMG` activo toma las ganancias de la foto (`img_pkg`); si no, las del negativo sintético (`fb_pkg`). El puerto de escritura del framebuffer queda sin usar hasta la recepción por SPI.
- Los de los proyectos anteriores (`reset_sync`, `clk_enable`, `led_blink`, `vga_timing`) no cambian.

## Testbench
- `tb_pixel_pipeline`: prueba el pipeline con distintas configuraciones de controles, comparando cada píxel con `model_out`.
- `tb_framebuffer` y `tb_framebuffer_img`: escritura y lectura de la memoria (con su latencia de un ciclo) y comprobación de que arranca con el negativo sintético o con la foto.
- `tb_fb_vga` y `tb_fb_vga_img`: simulan imágenes completas de extremo a extremo (con el negativo sintético y con la foto y sus ganancias) y comprueban cada píxel de pantalla y que los sincronismos van alineados.
- `tb_top`: prueba el diseño completo.
- Son autoverificables: terminan con un mensaje de OK o paran con un error. En el proyecto de Vivado el testbench activo es `tb_fb_vga_img`; el resto está desactivado (`AutoDisabled`) y se activa cambiando el *top* de simulación.

## Archivos
`fb_pkg.vhd`, `img_pkg.vhd`, `framebuffer.vhd`, `pixel_pipeline.vhd`, `vga_fb_reader.vhd`, `top.vhd`, los de los proyectos anteriores (`reset_sync.vhd`, `clk_enable.vhd`, `led_blink.vhd`, `vga_timing.vhd`), los testbenches (`tb_pixel_pipeline.vhd`, `tb_framebuffer.vhd`, `tb_framebuffer_img.vhd`, `tb_fb_vga.vhd`, `tb_fb_vga_img.vhd`, `tb_top.vhd`) y `Nexys4DDR_Master.xdc`.
