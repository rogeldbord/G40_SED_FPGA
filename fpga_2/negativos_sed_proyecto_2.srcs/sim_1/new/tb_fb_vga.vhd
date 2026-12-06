library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use work.fb_pkg.ALL;

-- Autoverificable: vga_timing + vga_fb_reader + framebuffer.
-- En un frame completo (640x480 pixeles visibles) comprueba que el color de salida
-- es exactamente pixel_pattern(x/2, y/2), es decir: direccion, latencia de la BRAM
-- y escalado x2 correctos. Fuera de la zona visible la salida debe ser negra, y
-- los sincronismos deben salir retrasados 1 ciclo respecto a vga_timing.
-- Se usa en='1' (1 pixel por ciclo de clk), que es el caso mas exigente.
entity tb_fb_vga is
end tb_fb_vga;

architecture sim of tb_fb_vga is
    constant T : time := 10 ns;
    signal clk      : STD_LOGIC := '0';
    signal rst      : STD_LOGIC := '1';
    signal en       : STD_LOGIC := '1';

    signal hs_t, vs_t, act_t : STD_LOGIC;
    signal x, y             : unsigned(9 downto 0);

    signal rd_addr : unsigned(ADDR_BITS-1 downto 0);
    signal rd_data : STD_LOGIC_VECTOR(PIXEL_BITS-1 downto 0);

    signal zero_addr : unsigned(ADDR_BITS-1 downto 0) := (others => '0');
    signal zero_data : STD_LOGIC_VECTOR(PIXEL_BITS-1 downto 0) := (others => '0');
    signal zero_en   : STD_LOGIC := '0';

    signal hs_o, vs_o : STD_LOGIC;
    signal r, g, b    : STD_LOGIC_VECTOR(3 downto 0);

    -- copias retrasadas 1 ciclo (alineadas con la salida del lector)
    signal x_d, y_d             : unsigned(9 downto 0);
    signal act_d, hs_d, vs_d    : STD_LOGIC;

    signal done : boolean := false;
begin

    timing: entity work.vga_timing
        port map (clk => clk, rst => rst, en => en,
                  hs => hs_t, vs => vs_t, active => act_t, x => x, y => y);

    fb: entity work.framebuffer
        generic map (INIT_PATTERN => true)
        port map (clk => clk, wr_en => zero_en, wr_addr => zero_addr, wr_data => zero_data,
                  rd_addr => rd_addr, rd_data => rd_data);

    reader: entity work.vga_fb_reader
        port map (clk => clk, hs_in => hs_t, vs_in => vs_t, active_in => act_t,
                  x => x, y => y, rd_addr => rd_addr, rd_data => rd_data,
                  hs => hs_o, vs => vs_o, r => r, g => g, b => b);

    clk <= not clk after T/2 when not done;

    reset_gen: process
    begin
        wait for 3*T;
        rst <= '0';
        wait;
    end process;

    retraso: process(clk)
    begin
        if rising_edge(clk) then
            x_d   <= x;
            y_d   <= y;
            act_d <= act_t;
            hs_d  <= hs_t;
            vs_d  <= vs_t;
        end if;
    end process;

    comprobador: process(clk)
        variable n_vis : integer := 0;
        variable esperado, obtenido : STD_LOGIC_VECTOR(11 downto 0);
    begin
        if rising_edge(clk) then
            obtenido := r & g & b;

            if act_d = '1' then
                esperado := pixel_pattern(to_integer(x_d) / 2, to_integer(y_d) / 2);
                assert obtenido = esperado
                    report "Pixel de pantalla (" & integer'image(to_integer(x_d)) & "," &
                           integer'image(to_integer(y_d)) & ") = " &
                           integer'image(to_integer(unsigned(obtenido))) & ", esperado " &
                           integer'image(to_integer(unsigned(esperado)))
                    severity failure;
                n_vis := n_vis + 1;
            else
                assert obtenido = x"000"
                    report "Fuera de la zona visible la salida debe ser negra"
                    severity failure;
            end if;

            -- Sincronismos alineados (1 ciclo de retraso respecto a vga_timing)
            if hs_d = '0' or hs_d = '1' then
                assert hs_o = hs_d report "HSYNC desalineado" severity failure;
                assert vs_o = vs_d report "VSYNC desalineado" severity failure;
            end if;

            if n_vis = 640 * 480 then
                report "tb_fb_vga: OK (307200 pixeles comprobados, escalado x2 y alineacion correctos)";
                n_vis := n_vis + 1;   -- evitar repetir el mensaje
                done <= true;
            end if;
        end if;
    end process;

end sim;