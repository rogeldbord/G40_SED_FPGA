library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use work.fb_pkg.ALL;

-- Autoverificable: prueba el pixel_pipeline con 72 configuraciones de controles
-- (bypass x B/N x dithering x 3 brillos x 3 niveles) y 512 pixeles pseudoaleatorios cada una.
-- Niveles: identidad (0..255), 10..240 y 50..150 (este ultimo satura mucho).
-- El resultado se compara con model_out (modelo de referencia de fb_pkg),
-- teniendo en cuenta la latencia de PIPE_LAT ciclos. Tambien comprueba que
-- hs/vs viajan alineados y que fuera de la zona visible (act=0) sale negro.
-- Al final comprueba que ganancia + inversion RECUPERA la escena positiva
-- original (+-2 niveles de 255) en los 76800 pixeles.
entity tb_pixel_pipeline is
end tb_pixel_pipeline;

architecture sim of tb_pixel_pipeline is
    constant T : time := 10 ns;
    constant N : integer := 512;

    signal clk       : STD_LOGIC := '0';
    signal bypass    : STD_LOGIC := '0';
    signal bw        : STD_LOGIC := '0';
    signal dither_en : STD_LOGIC := '0';
    signal bright    : unsigned(2 downto 0) := (others => '0');
    signal sg_r      : unsigned(11 downto 0) := to_unsigned(GAIN_R, 12);
    signal sg_g      : unsigned(11 downto 0) := to_unsigned(GAIN_G, 12);
    signal sg_b      : unsigned(11 downto 0) := to_unsigned(GAIN_B, 12);
    signal lvl_lo    : unsigned(7 downto 0)  := to_unsigned(LVL_LO_DEF, 8);
    signal lvl_k     : unsigned(15 downto 0) := to_unsigned(LVL_K_DEF, 16);
    signal pix_in    : STD_LOGIC_VECTOR(23 downto 0) := (others => '0');
    signal hs_in, vs_in, act_in : STD_LOGIC := '0';
    signal xl_in, yl_in : unsigned(1 downto 0) := (others => '0');
    signal hs_o, vs_o : STD_LOGIC;
    signal r_o, g_o, b_o : STD_LOGIC_VECTOR(3 downto 0);
    signal done : boolean := false;
begin

    dut: entity work.pixel_pipeline
        port map (clk => clk, bypass => bypass, bw => bw, dither_en => dither_en,
                  bright => bright, gain_r => sg_r, gain_g => sg_g, gain_b => sg_b,
                  lvl_lo => lvl_lo, lvl_k => lvl_k,
                  pix_in => pix_in, hs_in => hs_in, vs_in => vs_in, act_in => act_in,
                  xl_in => xl_in, yl_in => yl_in,
                  hs_out => hs_o, vs_out => vs_o, r_out => r_o, g_out => g_o, b_out => b_o);

    clk <= not clk after T/2 when not done;

    estimulo: process
        type vec12_t is array (0 to N-1) of pix12_t;
        type bit_t   is array (0 to N-1) of STD_LOGIC;
        variable exp_a  : vec12_t;
        variable exp_hs : bit_t;
        variable exp_vs : bit_t;
        variable total  : integer := 0;
        variable br_tab : int3_t := (0, 3, 7);
        variable seed   : integer;
        variable pr, pg, pb : integer;
        variable v      : pix24_t;
        variable a      : STD_LOGIC;
        variable h, s   : STD_LOGIC;
        variable got    : pix12_t;
        variable j      : integer;
        variable maxerr : integer := 0;
        variable e, pc, rec : integer;
        variable negp, posp : pix24_t;
        variable gv : integer;

        function rnd(st : integer) return integer is
        begin
            return (st * 75 + 74) mod 65537;
        end function;

        variable lo_tab : int3_t := (0, 10, 50);
        variable hi_tab : int3_t := (255, 240, 150);
        variable lo, kk : integer;

        procedure run_cfg(b, w, d : integer; br : integer) is
        begin
            if b = 1 then bypass    <= '1'; else bypass    <= '0'; end if;
            if w = 1 then bw        <= '1'; else bw        <= '0'; end if;
            if d = 1 then dither_en <= '1'; else dither_en <= '0'; end if;
            bright    <= to_unsigned(br, 3);
            for k in 1 to 8 loop
                wait until rising_edge(clk);
            end loop;

            seed := 4321 + 17 * total;
            for i in 0 to N + PIPE_LAT - 2 loop
                if i < N then
                    -- primeros vectores: casos extremos; despues, pseudoaleatorios
                    case i is
                        when 0 => v := rgb(0, 0, 0);
                        when 1 => v := rgb(255, 255, 255);
                        when 2 => v := rgb(BASE_R, BASE_G, BASE_B);
                        when 3 => v := rgb(255, 0, 0);
                        when 4 => v := rgb(0, 255, 0);
                        when 5 => v := rgb(0, 0, 255);
                        when others =>
                            seed := rnd(seed);  pr := seed mod 256;
                            seed := rnd(seed);  pg := seed mod 256;
                            seed := rnd(seed);  pb := seed mod 256;
                            v := rgb(pr, pg, pb);
                    end case;
                    if (i mod 7) = 0 then a := '0'; else a := '1'; end if;
                    if (i mod 5) = 0 then h := '0'; else h := '1'; end if;
                    if (i mod 3) = 0 then s := '0'; else s := '1'; end if;

                    pix_in <= v;
                    act_in <= a;
                    hs_in  <= h;
                    vs_in  <= s;
                    xl_in  <= to_unsigned(i mod 4, 2);
                    yl_in  <= to_unsigned((i / 4) mod 4, 2);

                    if a = '1' then
                        exp_a(i) := model_out(v, b = 1, w = 1, d = 1, br,
                                              i mod 4, (i / 4) mod 4, GAIN_R, GAIN_G, GAIN_B, lo, kk);
                    else
                        exp_a(i) := x"000";
                    end if;
                    exp_hs(i) := h;
                    exp_vs(i) := s;
                else
                    pix_in <= (others => '0');
                    act_in <= '0';
                end if;

                wait until rising_edge(clk);
                wait for 1 ns;

                if i >= PIPE_LAT - 1 then
                    j := i - (PIPE_LAT - 1);
                    got := r_o & g_o & b_o;
                    assert got = exp_a(j)
                        report "cfg(lo=" & integer'image(lo) & ",K=" & integer'image(kk) &
                               ",bypass=" & integer'image(b) & ",bw=" & integer'image(w) &
                               ",dither=" & integer'image(d) & ",bright=" & integer'image(br) &
                               ") vector " & integer'image(j) & ": salida " &
                               integer'image(to_integer(unsigned(got))) & ", esperado " &
                               integer'image(to_integer(unsigned(exp_a(j))))
                        severity failure;
                    assert hs_o = exp_hs(j) report "HS desalineado en vector " & integer'image(j) severity failure;
                    assert vs_o = exp_vs(j) report "VS desalineado en vector " & integer'image(j) severity failure;
                end if;
            end loop;
            total := total + 1;
        end procedure;

    begin
        wait until rising_edge(clk);

        for l in 0 to 2 loop
            lo := lo_tab(l);
            if l = 0 then
                kk := LVL_K_DEF;
            else
                kk := recip(hi_tab(l) - lo_tab(l));
            end if;
            lvl_lo <= to_unsigned(lo, 8);
            lvl_k  <= to_unsigned(kk, 16);
            for b in 0 to 1 loop
                for w in 0 to 1 loop
                    for d in 0 to 1 loop
                        for k in 0 to 2 loop
                            run_cfg(b, w, d, br_tab(k));
                        end loop;
                    end loop;
                end loop;
            end loop;
        end loop;
        report "tb_pixel_pipeline: " & integer'image(total) & " configuraciones x 512 vectores OK";

        -- Recuperacion: ganancia + inversion devuelve la escena positiva (+-2)
        for yy in 0 to IMG_H-1 loop
            for xx in 0 to IMG_W-1 loop
                negp := scene_neg(xx, yy);
                posp := scene_pos(xx, yy);
                for c in 0 to 2 loop
                    case c is
                        when 0 => gv := GAIN_R;
                        when 1 => gv := GAIN_G;
                        when others => gv := GAIN_B;
                    end case;
                    pc  := to_integer(unsigned(negp(23 - 8*c downto 16 - 8*c)));
                    rec := 255 - gain_apply(pc, gv);
                    e   := abs(rec - to_integer(unsigned(posp(23 - 8*c downto 16 - 8*c))));
                    if e > maxerr then maxerr := e; end if;
                    assert e <= 2
                        report "Recuperacion fuera de tolerancia en (" & integer'image(xx) & "," &
                               integer'image(yy) & ") canal " & integer'image(c) &
                               ": error " & integer'image(e)
                        severity failure;
                end loop;
            end loop;
        end loop;
        report "tb_pixel_pipeline: recuperacion de la escena OK (error maximo " &
               integer'image(maxerr) & " de 255)";

        report "tb_pixel_pipeline: OK";
        done <= true;
        wait;
    end process;

end sim;