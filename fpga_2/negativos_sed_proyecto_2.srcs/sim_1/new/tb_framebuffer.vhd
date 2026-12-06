library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use work.fb_pkg.ALL;

-- Autoverificable: comprueba el contenido inicial (patron) en puntos clave,
-- la escritura de un pixel y que los vecinos no se alteran.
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
        procedure leer(px, py : integer; esperado : STD_LOGIC_VECTOR(11 downto 0)) is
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

        -- Bordes (blanco)
        leer(0,   0,   x"FFF");
        leer(319, 5,   x"FFF");
        leer(0,   150, x"FFF");
        leer(319, 239, x"FFF");
        -- Barras de color (y < 120)
        leer(1,   1,   x"FFF");   -- barra 0: blanco
        leer(45,  10,  x"FF0");   -- barra 1: amarillo
        leer(85,  10,  x"0FF");   -- barra 2: cian
        leer(125, 10,  x"0F0");   -- barra 3: verde
        leer(165, 10,  x"F0F");   -- barra 4: magenta
        leer(205, 10,  x"F00");   -- barra 5: rojo
        leer(245, 10,  x"00F");   -- barra 6: azul
        leer(300, 50,  x"000");   -- barra 7: negro
        -- Rampa de grises (120 <= y < 180)
        leer(100, 150, x"555");   -- nivel 5
        leer(310, 170, x"FFF");   -- nivel 15
        -- Tablero (y >= 180)
        leer(4,   185, x"FFF");
        leer(12,  185, x"000");

        -- Escritura de un pixel y comprobacion de vecinos
        wr_addr <= to_unsigned(200 * IMG_W + 50, ADDR_BITS);
        wr_data <= x"ABC";
        wr_en   <= '1';
        wait until rising_edge(clk);
        wr_en   <= '0';
        leer(50, 200, x"ABC");    -- el pixel escrito
        leer(51, 200, x"FFF");    -- vecino sin cambios
        leer(49, 200, x"FFF");    -- vecino sin cambios

        report "tb_framebuffer: OK (contenido inicial y escritura/lectura correctos)";
        done <= true;
        wait;
    end process;

end sim;