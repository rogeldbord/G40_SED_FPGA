library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use work.fb_pkg.ALL;
use work.img_pkg.ALL;

-- FASE 3b (tu foto). Autoverificable de extremo a extremo: vga_timing + vga_fb_reader + framebuffer
-- + pixel_pipeline. Comprueba 3 frames completos (640x480 pixeles visibles cada uno)
-- con 3 configuraciones de switches:
--   cfg 0: todo apagado   (positivo, sin dithering)
--   cfg 1: bypass         (negativo crudo)
--   cfg 2: B/N + dithering + brillo 5
-- El color de salida debe ser exactamente model_out(IMG_ROM(y/2*320 + x/2), ...) con las ganancias de img_pkg,
-- fuera de la zona visible debe ser negro y hs/vs deben salir retrasados 6 ciclos
-- (1 de BRAM/lector + 5 del pipeline) respecto a vga_timing.
-- Se usa en='1' (1 pixel por ciclo de clk), que es el caso mas exigente.
entity tb_fb_vga_img is
end tb_fb_vga_img;

architecture sim of tb_fb_vga_img is
    constant T   : time    := 10 ns;
    constant LAT : integer := PIPE_LAT + 1;

    signal clk : STD_LOGIC := '0';
    signal rst : STD_LOGIC := '1';
    signal en  : STD_LOGIC := '1';

    signal hs_t, vs_t, act_t : STD_LOGIC;
    signal x, y              : unsigned(9 downto 0);

    signal rd_addr : unsigned(ADDR_BITS-1 downto 0);
    signal rd_data : STD_LOGIC_VECTOR(PIXEL_BITS-1 downto 0);

    signal zero_addr : unsigned(ADDR_BITS-1 downto 0) := (others => '0');
    signal zero_data : STD_LOGIC_VECTOR(PIXEL_BITS-1 downto 0) := (others => '0');
    signal zero_en   : STD_LOGIC := '0';

    -- salida del lector (alineada con rd_data)
    signal hs_r, vs_r, act_r : STD_LOGIC;
    signal xl, yl            : unsigned(1 downto 0);

    -- controles segun la configuracion
    signal cfg       : integer := 0;
    signal bypass    : STD_LOGIC;
    signal bw, dith  : STD_LOGIC;
    signal bright    : unsigned(2 downto 0);

    signal hs_o, vs_o : STD_LOGIC;
    signal r, g, b    : STD_LOGIC_VECTOR(3 downto 0);

    -- copias retrasadas LAT ciclos (alineadas con la salida del pipeline)
    type x_arr is array (1 to LAT) of unsigned(9 downto 0);
    type b_arr is array (1 to LAT) of STD_LOGIC;
    signal sx, sy       : x_arr;
    signal s_act, s_hs, s_vs : b_arr;

    signal done : boolean := false;
begin

    bypass <= '1' when cfg = 1 else '0';
    bw     <= '1' when cfg = 2 else '0';
    dith   <= '1' when cfg = 2 else '0';
    bright <= to_unsigned(5, 3) when cfg = 2 else to_unsigned(0, 3);

    timing: entity work.vga_timing
        port map (clk => clk, rst => rst, en => en,
                  hs => hs_t, vs => vs_t, active => act_t, x => x, y => y);

    fb: entity work.framebuffer
        generic map (INIT_PATTERN => true, USE_IMG => true)
        port map (clk => clk, wr_en => zero_en, wr_addr => zero_addr, wr_data => zero_data,
                  rd_addr => rd_addr, rd_data => rd_data);

    reader: entity work.vga_fb_reader
        port map (clk => clk, hs_in => hs_t, vs_in => vs_t, active_in => act_t,
                  x => x, y => y, rd_addr => rd_addr,
                  hs => hs_r, vs => vs_r, act => act_r, xl => xl, yl => yl);

    pipe: entity work.pixel_pipeline
        port map (clk => clk, bypass => bypass, bw => bw, dither_en => dith, bright => bright,
                  gain_r => to_unsigned(IMG_GAIN_R, 12), gain_g => to_unsigned(IMG_GAIN_G, 12),
                  gain_b => to_unsigned(IMG_GAIN_B, 12),
                  pix_in => rd_data, hs_in => hs_r, vs_in => vs_r, act_in => act_r,
                  xl_in => xl, yl_in => yl,
                  hs_out => hs_o, vs_out => vs_o, r_out => r, g_out => g, b_out => b);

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
            sx(1)    <= x;
            sy(1)   <= y;
            s_act(1) <= act_t;
            s_hs(1)  <= hs_t;
            s_vs(1)  <= vs_t;
            for i in 2 to LAT loop
                sx(i)    <= sx(i-1);
                sy(i)   <= sy(i-1);
                s_act(i) <= s_act(i-1);
                s_hs(i)  <= s_hs(i-1);
                s_vs(i)  <= s_vs(i-1);
            end loop;
        end if;
    end process;

    comprobador: process(clk)
        variable n_vis : integer := 0;
        variable esperado, obtenido : pix12_t;
        variable xs, ys : integer;
        variable br : integer;
    begin
        if rising_edge(clk) then
            obtenido := r & g & b;

            if s_act(LAT) = '1' then
                xs := to_integer(sx(LAT));
                ys := to_integer(sy(LAT));
                if cfg = 2 then br := 5; else br := 0; end if;
                esperado := model_out(IMG_ROM((ys / 2) * IMG_W + (xs / 2)),
                                      cfg = 1, cfg = 2, cfg = 2, br,
                                      xs mod 4, ys mod 4, IMG_GAIN_R, IMG_GAIN_G, IMG_GAIN_B);
                assert obtenido = esperado
                    report "cfg " & integer'image(cfg) & ": pixel de pantalla (" &
                           integer'image(xs) & "," & integer'image(ys) & ") = " &
                           integer'image(to_integer(unsigned(obtenido))) & ", esperado " &
                           integer'image(to_integer(unsigned(esperado)))
                    severity failure;
                n_vis := n_vis + 1;
            elsif s_act(LAT) = '0' then
                assert obtenido = x"000"
                    report "Fuera de la zona visible la salida debe ser negra"
                    severity failure;
            end if;

            -- Sincronismos alineados (LAT ciclos de retraso respecto a vga_timing)
            if s_hs(LAT) = '0' or s_hs(LAT) = '1' then
                assert hs_o = s_hs(LAT) report "HSYNC desalineado" severity failure;
                assert vs_o = s_vs(LAT) report "VSYNC desalineado" severity failure;
            end if;

            if n_vis = 640 * 480 then
                report "tb_fb_vga_img: cfg " & integer'image(cfg) &
                       " OK (307200 pixeles comprobados)";
                n_vis := 0;
                if cfg = 2 then
                    report "tb_fb_vga_img: OK (3 frames completos: positivo, bypass y B/N+dither+brillo)";
                    done <= true;
                else
                    cfg <= cfg + 1;
                end if;
            end if;
        end if;
    end process;

end sim;