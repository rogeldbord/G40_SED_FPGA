library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use work.fb_pkg.ALL;
use work.img_pkg.ALL;

-- Autoverificable (fase 3b): con USE_IMG = true el framebuffer arranca con tu foto.
-- Recorre las 76800 direcciones y comprueba que cada pixel coincide con IMG_ROM,
-- que las ganancias de img_pkg son coherentes con el color base medido
-- (GAIN = round(256*255/BASE)) y que se puede escribir un pixel sin alterar a los vecinos.
entity tb_framebuffer_img is
end tb_framebuffer_img;

architecture sim of tb_framebuffer_img is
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
        generic map (INIT_PATTERN => true, USE_IMG => true)
        port map (clk => clk, wr_en => wr_en, wr_addr => wr_addr, wr_data => wr_data,
                  rd_addr => rd_addr, rd_data => rd_data);

    clk <= not clk after T/2 when not done;

    estimulo: process
        procedure leer(a : integer; esperado : STD_LOGIC_VECTOR(23 downto 0)) is
        begin
            rd_addr <= to_unsigned(a, ADDR_BITS);
            wait until rising_edge(clk);
            wait for 1 ns;
            assert rd_data = esperado
                report "Direccion " & integer'image(a) & " = " &
                       integer'image(to_integer(unsigned(rd_data))) & ", esperado " &
                       integer'image(to_integer(unsigned(esperado)))
                severity failure;
        end procedure;
    begin
        -- ganancias coherentes con el color base
        assert IMG_GAIN_R = (256 * 255 + IMG_BASE_R / 2) / IMG_BASE_R
            report "IMG_GAIN_R no coincide con round(256*255/IMG_BASE_R)" severity failure;
        assert IMG_GAIN_G = (256 * 255 + IMG_BASE_G / 2) / IMG_BASE_G
            report "IMG_GAIN_G no coincide con round(256*255/IMG_BASE_G)" severity failure;
        assert IMG_GAIN_B = (256 * 255 + IMG_BASE_B / 2) / IMG_BASE_B
            report "IMG_GAIN_B no coincide con round(256*255/IMG_BASE_B)" severity failure;
        assert IMG_GAIN_R < 4096 and IMG_GAIN_G < 4096 and IMG_GAIN_B < 4096
            report "ganancia fuera de rango (12 bits)" severity failure;

        wait until rising_edge(clk);

        for a in 0 to DEPTH-1 loop
            leer(a, IMG_ROM(a));
        end loop;
        report "tb_framebuffer_img: barrido de 76800 pixeles OK";

        -- escritura de un pixel y comprobacion de vecinos
        wr_addr <= to_unsigned(100 * IMG_W + 160, ADDR_BITS);
        wr_data <= x"ABCDEF";
        wr_en   <= '1';
        wait until rising_edge(clk);
        wr_en   <= '0';
        leer(100 * IMG_W + 160, x"ABCDEF");
        leer(100 * IMG_W + 161, IMG_ROM(100 * IMG_W + 161));
        leer(100 * IMG_W + 159, IMG_ROM(100 * IMG_W + 159));

        report "tb_framebuffer_img: OK (imagen cargada, ganancias coherentes, escritura correcta)";
        done <= true;
        wait;
    end process;

end sim;