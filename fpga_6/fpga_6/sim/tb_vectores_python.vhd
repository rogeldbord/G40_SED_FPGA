library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use STD.TEXTIO.ALL;
use IEEE.STD_LOGIC_TEXTIO.ALL;
use work.fb_pkg.ALL;

-- Autoverificable: Python y VHDL dan el mismo resultado bit a bit.
-- Lee el fichero que genera  "python negativo_sd.py vectores foto.bin -o vectores.txt":
--   linea 1:  base_r base_g base_b modo lo hi        (la cabecera del .bin)
--   resto:    NNNNNN QQQ   (pixel del negativo y salida RGB444 esperada, en hex)
-- Mete la cabecera en hdr_params (como lo hara rx_fsm), conecta sus salidas al
-- pixel_pipeline y compara los 76800 pixeles con lo que calcula el script.
entity tb_vectores_python is
    Generic (FICHERO : string := "vectores.txt");
end tb_vectores_python;

architecture sim of tb_vectores_python is
    constant T : time := 10 ns;

    signal clk        : STD_LOGIC := '0';
    signal rst        : STD_LOGIC := '1';
    signal hdr_valid  : STD_LOGIC := '0';
    signal hb_r, hb_g, hb_b, h_mode, h_lo, h_hi : STD_LOGIC_VECTOR(7 downto 0) := (others => '0');

    signal p_gr, p_gg, p_gb : unsigned(11 downto 0);
    signal p_lo     : unsigned(7 downto 0);
    signal p_k      : unsigned(15 downto 0);
    signal p_bypass, p_bw, p_dither, p_loaded : STD_LOGIC;
    signal p_bright : unsigned(2 downto 0);

    signal pix_in   : STD_LOGIC_VECTOR(23 downto 0) := (others => '0');
    signal act_in   : STD_LOGIC := '0';
    signal xl_in, yl_in : unsigned(1 downto 0) := (others => '0');
    signal r_o, g_o, b_o : STD_LOGIC_VECTOR(3 downto 0);
    signal hs_o, vs_o : STD_LOGIC;

    signal done : boolean := false;
begin

    params: entity work.hdr_params
        port map (clk => clk, rst => rst, hdr_valid => hdr_valid,
                  hdr_base_r => hb_r, hdr_base_g => hb_g, hdr_base_b => hb_b,
                  hdr_mode => h_mode, hdr_lo => h_lo, hdr_hi => h_hi, sw_mode => "000000",
                  loaded => p_loaded, gain_r => p_gr, gain_g => p_gg, gain_b => p_gb,
                  lvl_lo => p_lo, lvl_k => p_k, bypass => p_bypass, bw => p_bw,
                  dither_en => p_dither, bright => p_bright);

    pipe: entity work.pixel_pipeline
        port map (clk => clk, bypass => p_bypass, bw => p_bw, dither_en => p_dither,
                  bright => p_bright, gain_r => p_gr, gain_g => p_gg, gain_b => p_gb,
                  lvl_lo => p_lo, lvl_k => p_k,
                  pix_in => pix_in, hs_in => '1', vs_in => '1', act_in => act_in,
                  xl_in => xl_in, yl_in => yl_in,
                  hs_out => hs_o, vs_out => vs_o, r_out => r_o, g_out => g_o, b_out => b_o);

    clk <= not clk after T/2 when not done;

    principal: process
        file f       : text;
        variable l   : line;
        variable v   : integer;
        variable px  : STD_LOGIC_VECTOR(23 downto 0);
        variable q   : STD_LOGIC_VECTOR(11 downto 0);
        type q_arr_t is array (0 to PIPE_LAT) of STD_LOGIC_VECTOR(11 downto 0);
        variable esperado : q_arr_t;
        variable n, errores, i, x, y : integer;
        variable got : STD_LOGIC_VECTOR(11 downto 0);
    begin
        file_open(f, FICHERO, read_mode);

        -- Cabecera
        readline(f, l);
        read(l, v);  hb_r   <= STD_LOGIC_VECTOR(to_unsigned(v, 8));
        read(l, v);  hb_g   <= STD_LOGIC_VECTOR(to_unsigned(v, 8));
        read(l, v);  hb_b   <= STD_LOGIC_VECTOR(to_unsigned(v, 8));
        read(l, v);  h_mode <= STD_LOGIC_VECTOR(to_unsigned(v, 8));
        read(l, v);  h_lo   <= STD_LOGIC_VECTOR(to_unsigned(v, 8));
        read(l, v);  h_hi   <= STD_LOGIC_VECTOR(to_unsigned(v, 8));

        wait until rising_edge(clk);
        rst <= '0';
        wait until rising_edge(clk);
        hdr_valid <= '1';
        wait until rising_edge(clk);
        hdr_valid <= '0';
        for k in 1 to 3 loop
            wait until rising_edge(clk);
        end loop;
        assert p_loaded = '1' report "hdr_params no ha cargado la cabecera" severity failure;
        report "Cabecera: ganancias " & integer'image(to_integer(p_gr)) & ", " &
               integer'image(to_integer(p_gg)) & ", " & integer'image(to_integer(p_gb)) &
               "  lo=" & integer'image(to_integer(p_lo)) & " K=" & integer'image(to_integer(p_k));

        -- Pixeles: se mete uno por ciclo y se compara PIPE_LAT ciclos despues
        n := 0;
        errores := 0;
        i := 0;
        while true loop
            if not endfile(f) then
                readline(f, l);
                hread(l, px);
                hread(l, q);
                x := n mod IMG_W;
                y := n / IMG_W;
                pix_in <= px;
                act_in <= '1';
                xl_in  <= to_unsigned((2 * x) mod 4, 2);
                yl_in  <= to_unsigned((2 * y) mod 4, 2);
                esperado(n mod (PIPE_LAT + 1)) := q;
                n := n + 1;
            else
                act_in <= '0';
            end if;

            wait until rising_edge(clk);
            wait for 1 ns;

            if i >= PIPE_LAT - 1 then
                if i - (PIPE_LAT - 1) >= n then
                    exit;
                end if;
                got := r_o & g_o & b_o;
                if got /= esperado((i - (PIPE_LAT - 1)) mod (PIPE_LAT + 1)) then
                    errores := errores + 1;
                    if errores <= 10 then
                        report "Pixel " & integer'image(i - (PIPE_LAT - 1)) & ": FPGA " &
                               integer'image(to_integer(unsigned(got))) & ", Python " &
                               integer'image(to_integer(unsigned(esperado((i - (PIPE_LAT - 1)) mod (PIPE_LAT + 1)))))
                               severity error;
                    end if;
                end if;
            end if;
            i := i + 1;
        end loop;

        assert errores = 0
            report "FALLO: " & integer'image(errores) & " pixeles distintos de Python" severity failure;
        report "tb_vectores_python: OK (" & integer'image(n) & " pixeles iguales a Python)";
        file_close(f);
        done <= true;
        wait;
    end process;

end sim;
