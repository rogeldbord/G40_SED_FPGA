# Crea el proyecto de Vivado de la fase 6 a partir de las fuentes de esta carpeta.
# En Vivado: Tools > Run Tcl Script... y elegir este archivo
# (o en la consola Tcl: source <ruta>/crear_proyecto.tcl)
# El proyecto se crea en la subcarpeta vivado/.

set dir [file dirname [file normalize [info script]]]
set proj negativos_sed_proyecto_6

create_project $proj $dir/vivado -part xc7a100tcsg324-1 -force
set_property target_language VHDL [current_project]

# Fuentes de diseno
add_files -fileset sources_1 [glob $dir/src/*.vhd]
set_property file_type {VHDL 2008} [get_files -of_objects [get_filesets sources_1]]
set_property top top [get_filesets sources_1]

# Restricciones
add_files -fileset constrs_1 $dir/constr/Nexys4DDR_Master.xdc

# Un conjunto de simulacion por testbench (como en los proyectos anteriores)
set tbs {tb_top_spi tb_rx tb_spi_slave tb_hdr_params tb_pixel_pipeline tb_framebuffer
         tb_framebuffer_img tb_fb_vga tb_fb_vga_img tb_top tb_vectores_python}

foreach tb $tbs {
    if {$tb eq "tb_top_spi"} {
        set fs sim_1
    } else {
        set fs sim_$tb
        create_fileset -simset $fs
    }
    add_files -fileset $fs $dir/sim/$tb.vhd
    set_property file_type {VHDL 2008} [get_files -of_objects [get_filesets $fs] $dir/sim/$tb.vhd]
    set_property top $tb [get_filesets $fs]
    set_property -name {xsim.simulate.runtime} -value {all} -objects [get_filesets $fs]
}

# tb_vectores_python lee el fichero que genera: python negativo_sd.py vectores X.BIN -o vectores.txt
set_property generic "FICHERO=$dir/sim/vectores.txt" [get_filesets sim_tb_vectores_python]

current_fileset -simset [get_filesets sim_1]
update_compile_order -fileset sources_1
puts "Proyecto creado en $dir/vivado/$proj.xpr"
