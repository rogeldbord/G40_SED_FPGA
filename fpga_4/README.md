# Negativos SED - Proyecto 4

Parte 4 de Vivado del trabajo G40 SED FPGA. Continuamos el desarrollo del Proyecto 3B incorporando el módulo de comunicación SPI Slave diseñado por Adrián, destinado a permitir la recepción de imágenes desde un dispositivo externo (STM32) para su posterior almacenamiento en el framebuffer.

## ¿Qué añade esta parte?

- **`spi_slave`**: módulo para recibir datos mediante comunicación SPI. Su integración con el diseño principal queda pendiente.
- **`tb_spi_slave`**: testbench para comprobar el funcionamiento de la recepción SPI.

Se mantienen los módulos de procesamiento de imagen, framebuffer y visualización VGA desarrollados en el Proyecto 3B.

## Archivos

`spi_slave.vhd`, `tb_spi_slave.vhd` y los módulos heredados del Proyecto 3B.
