#!/bin/sh
# Compila y ejecuta todos los testbenches con GHDL (VHDL-2008).
# Uso: ./run_sims.sh [foto_negativo.png]   (con foto, compara tambien Python y VHDL)
set -e
FOTO=""
[ -n "$1" ] && FOTO=$(realpath "$1")
cd "$(dirname "$0")"
mkdir -p work
G="ghdl -a --std=08 --workdir=work"
$G src/fb_pkg.vhd src/img_pkg.vhd src/crc16_pkg.vhd src/reset_sync.vhd src/clk_enable.vhd \
   src/led_blink.vhd src/vga_timing.vhd src/framebuffer.vhd src/vga_fb_reader.vhd \
   src/pixel_pipeline.vhd src/hdr_params.vhd src/spi_slave.vhd src/rx_datapath.vhd \
   src/rx_fsm.vhd src/top.vhd
for tb in tb_spi_slave tb_rx tb_hdr_params tb_pixel_pipeline tb_framebuffer tb_framebuffer_img \
          tb_fb_vga tb_fb_vga_img tb_top tb_top_spi; do
    [ -f sim/$tb.vhd ] || continue
    $G sim/$tb.vhd
    echo "== $tb"
    ghdl --elab-run --std=08 --workdir=work $tb 2>&1 | grep -E "OK|FALLO|failure|error" | tail -12
done
PY=python/negativo_sd.py
if [ -n "$FOTO" ] && [ -f "$PY" ]; then
    python3 $PY convertir "$FOTO" -o work/prueba.bin --niveles 20,200 --dither --brillo 2 > /dev/null
    python3 $PY vectores work/prueba.bin -o work/vectores.txt > /dev/null
    $G sim/tb_vectores_python.vhd
    echo "== tb_vectores_python ($FOTO)"
    ghdl --elab-run --std=08 --workdir=work tb_vectores_python -gFICHERO=work/vectores.txt 2>&1 | grep -E "OK|FALLO|failure" | tail -2
fi
