library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use work.fb_pkg.ALL;

-- Autoverificable: recorre las 76800 direcciones y comprueba que cada pixel
-- coincide con scene_neg(x, y); despues escribe un pixel y comprueba que
-- se lee bien y que los vecinos no se alteran.
entity tb_framebuffer is
end tb_framebuffer;

architecture sim of tb_framebuffer is
    constant T : time := 10 ns;
    signal clk     : STD_LOGIC := '0';
    signal wr_en   : STD_LOGIC := '0';
    signal wr_addr : unsigned(ADDR_BITS-1 downto 0) := (others => '0');
    signal wr_data : STD_LOGIC_VECTOR(PIXEL_BITS-1 downto 0) := (others => '0');
    signal rd_addr : unsigned(ADDR_BITS-1 downto 0) := (others => '0');
    signal rd_data : STD_LOGIC_VECTOR(PIXEL_BITS-1 downto 0);
    signal done    : boolean := false;
begin

    dut: entity work.framebuffer
        generic map (INIT_PATTERN => true)
        port map (clk => clk, wr_en => wr_en, wr_addr => wr_addr, wr_data => wr_data,
                  rd_addr => rd_addr, rd_data => rd_data);

    clk <= not clk after T/2 when not done;

    estimulo: process

        -- Pone la direccion, espera 1 ciclo (lectura sincrona) y compara
        procedure leer(px, py : integer; esperado : STD_LOGIC_VECTOR(23 downto 0)) is
        begin
            rd_addr <= to_unsigned(py * IMG_W + px, ADDR_BITS);
            wait until rising_edge(clk);
            wait for 1 ns;
            assert rd_data = esperado
                report "Pixel (" & integer'image(px) & "," & integer'image(py) & ") = " &
                       integer'image(to_integer(unsigned(rd_data))) & ", esperado " &
                       integer'image(to_integer(unsigned(esperado)))
                severity failure;
        end procedure;

    begin
        wait until rising_edge(clk);

        -- Barrido completo del contenido inicial
        for yy in 0 to IMG_H-1 loop
            for xx in 0 to IMG_W-1 loop
                leer(xx, yy, scene_neg(xx, yy));
            end loop;
        end loop;
        report "tb_framebuffer: barrido de 76800 pixeles OK";

        -- Algunos valores conocidos (el negativo de blanco es negro, el negativo
        -- de negro es el color de la base de la pelicula)
        leer(0,   0,   x"000000");                                     -- borde blanco -> negro
        leer(300, 50,  rgb(BASE_R, BASE_G, BASE_B));                   -- barra negra  -> base naranja
        leer(45,  10,  rgb(0, 0, BASE_B));                             -- amarillo (255,255,0) -> (0,0,85)

        -- Escritura de un pixel y comprobacion de vecinos
        wr_addr <= to_unsigned(200 * IMG_W + 50, ADDR_BITS);
        wr_data <= x"ABCDEF";
        wr_en   <= '1';
        wait until rising_edge(clk);
        wr_en   <= '0';
        leer(50, 200, x"ABCDEF");              -- el pixel escrito
        leer(51, 200, scene_neg(51, 200));     -- vecino sin cambios
        leer(49, 200, scene_neg(49, 200));     -- vecino sin cambios

        report "tb_framebuffer: OK (contenido inicial y escritura/lectura correctos)";
        done <= true;
        wait;
    end process;

end sim;