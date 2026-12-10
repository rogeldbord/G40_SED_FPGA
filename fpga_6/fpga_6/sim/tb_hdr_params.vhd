library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use work.fb_pkg.ALL;

-- Autoverificable (fase 6): hdr_params.
--  1. Tras el reset: ganancias por defecto, niveles identidad y modo de los switches.
--  2. Cabecera de la Kodak (151, 72, 37): ganancias 432, 907, 1764 (las de img_pkg).
--  3. Byte de modo: brillo, B/N, dithering y bypass; los switches ya no mandan.
--  4. Niveles 10..240 -> lo = 10, K = 284. Niveles con hi <= lo -> identidad.
--  5. Bases 0..255 en los tres canales: ganancia = gain_from_base (satura a 4095).
--  6. Sin pulso hdr_valid los parametros no cambian aunque cambien las entradas.
--  7. Un reset vuelve a los valores por defecto.
entity tb_hdr_params is
end tb_hdr_params;

architecture sim of tb_hdr_params is
    constant T : time := 10 ns;

    signal clk        : STD_LOGIC := '0';
    signal rst        : STD_LOGIC := '1';
    signal hdr_valid  : STD_LOGIC := '0';
    signal hdr_base_r : STD_LOGIC_VECTOR(7 downto 0) := (others => '0');
    signal hdr_base_g : STD_LOGIC_VECTOR(7 downto 0) := (others => '0');
    signal hdr_base_b : STD_LOGIC_VECTOR(7 downto 0) := (others => '0');
    signal hdr_mode   : STD_LOGIC_VECTOR(7 downto 0) := (others => '0');
    signal hdr_lo     : STD_LOGIC_VECTOR(7 downto 0) := (others => '0');
    signal hdr_hi     : STD_LOGIC_VECTOR(7 downto 0) := (others => '1');
    signal sw_mode    : STD_LOGIC_VECTOR(5 downto 0) := "010101";  -- dither=1, brillo=5

    signal loaded     : STD_LOGIC;
    signal gain_r     : unsigned(11 downto 0);
    signal gain_g     : unsigned(11 downto 0);
    signal gain_b     : unsigned(11 downto 0);
    signal lvl_lo     : unsigned(7 downto 0);
    signal lvl_k      : unsigned(15 downto 0);
    signal bypass     : STD_LOGIC;
    signal bw         : STD_LOGIC;
    signal dither_en  : STD_LOGIC;
    signal bright     : unsigned(2 downto 0);

    signal done       : boolean := false;

    function b8(v : integer) return STD_LOGIC_VECTOR is
    begin
        return STD_LOGIC_VECTOR(to_unsigned(v, 8));
    end function;
begin

    dut: entity work.hdr_params
        generic map (DEF_GAIN_R => work.fb_pkg.GAIN_R, DEF_GAIN_G => work.fb_pkg.GAIN_G,
                     DEF_GAIN_B => work.fb_pkg.GAIN_B)
        port map (clk => clk, rst => rst, hdr_valid => hdr_valid,
                  hdr_base_r => hdr_base_r, hdr_base_g => hdr_base_g, hdr_base_b => hdr_base_b,
                  hdr_mode => hdr_mode, hdr_lo => hdr_lo, hdr_hi => hdr_hi, sw_mode => sw_mode,
                  loaded => loaded, gain_r => gain_r, gain_g => gain_g, gain_b => gain_b,
                  lvl_lo => lvl_lo, lvl_k => lvl_k, bypass => bypass, bw => bw,
                  dither_en => dither_en, bright => bright);

    clk <= not clk after T/2 when not done;

    principal: process
        variable n_ok : integer := 0;

        -- Envia una cabecera: pulso de un ciclo y espera a que se actualicen las salidas
        procedure cabecera(r, g, b, modo, lo, hi : integer) is
        begin
            hdr_base_r <= b8(r);
            hdr_base_g <= b8(g);
            hdr_base_b <= b8(b);
            hdr_mode   <= b8(modo);
            hdr_lo     <= b8(lo);
            hdr_hi     <= b8(hi);
            hdr_valid  <= '1';
            wait until rising_edge(clk);
            hdr_valid  <= '0';
            wait until rising_edge(clk);
            wait until rising_edge(clk);
            wait for 1 ns;
        end procedure;

        procedure comprobar(cond : boolean; msg : string) is
        begin
            assert cond report "FALLO: " & msg severity failure;
            n_ok := n_ok + 1;
        end procedure;

        procedure comprobar_ganancias(gr, gg, gb : integer; msg : string) is
        begin
            comprobar(to_integer(gain_r) = gr and to_integer(gain_g) = gg and to_integer(gain_b) = gb,
                      msg & ": ganancias " & integer'image(to_integer(gain_r)) & ", " &
                      integer'image(to_integer(gain_g)) & ", " & integer'image(to_integer(gain_b)) &
                      " (esperado " & integer'image(gr) & ", " & integer'image(gg) & ", " &
                      integer'image(gb) & ")");
        end procedure;

        procedure comprobar_modo(bp, w, d : STD_LOGIC; br : integer; msg : string) is
        begin
            comprobar(bypass = bp and bw = w and dither_en = d and to_integer(bright) = br,
                      msg & ": modo incorrecto");
        end procedure;

        procedure comprobar_niveles(lo, k : integer; msg : string) is
        begin
            comprobar(to_integer(lvl_lo) = lo and to_integer(lvl_k) = k,
                      msg & ": niveles lo=" & integer'image(to_integer(lvl_lo)) & " K=" &
                      integer'image(to_integer(lvl_k)) & " (esperado " & integer'image(lo) &
                      ", " & integer'image(k) & ")");
        end procedure;
    begin
        -- 1. Reset
        for i in 1 to 3 loop
            wait until rising_edge(clk);
        end loop;
        rst <= '0';
        wait until rising_edge(clk);
        wait for 1 ns;
        comprobar(loaded = '0', "loaded debe ser 0 tras el reset");
        comprobar_ganancias(work.fb_pkg.GAIN_R, work.fb_pkg.GAIN_G, work.fb_pkg.GAIN_B, "reset");
        comprobar_niveles(LVL_LO_DEF, LVL_K_DEF, "reset");
        comprobar_modo('0', '0', '1', 5, "switches tras el reset");
        sw_mode <= "101010";                  -- bypass=1, B/N=1, brillo=2
        wait for 1 ns;
        comprobar_modo('1', '1', '0', 2, "switches cambiados");

        -- 2 y 3. Cabecera de la Kodak, modo = B/N + brillo 3 (0x0B)
        cabecera(151, 72, 37, 16#0B#, 0, 255);
        comprobar(loaded = '1', "loaded debe ser 1 tras la cabecera");
        comprobar_ganancias(432, 907, 1764, "Kodak");
        comprobar_niveles(0, 256, "niveles 0..255");
        comprobar_modo('0', '1', '0', 3, "modo 0x0B");
        sw_mode <= "000000";
        wait for 1 ns;
        comprobar_modo('0', '1', '0', 3, "los switches no deben mandar tras la cabecera");

        -- Escena sintetica y modo = dithering + bypass + brillo 7 (0x37)
        cabecera(235, 150, 85, 16#37#, 0, 255);
        comprobar_ganancias(278, 435, 768, "escena sintetica");
        comprobar_modo('1', '0', '1', 7, "modo 0x37");

        -- Los bits 7..6 del modo se ignoran
        cabecera(235, 150, 85, 16#C0#, 0, 255);
        comprobar_modo('0', '0', '0', 0, "modo 0xC0 (bits altos ignorados)");

        -- 4. Niveles
        cabecera(151, 72, 37, 0, 10, 240);
        comprobar_niveles(10, recip(230), "niveles 10..240");
        comprobar(recip(230) = 284, "recip(230) = 284");
        cabecera(151, 72, 37, 0, 200, 100);
        comprobar_niveles(LVL_LO_DEF, LVL_K_DEF, "niveles hi < lo -> identidad");
        cabecera(151, 72, 37, 0, 77, 77);
        comprobar_niveles(LVL_LO_DEF, LVL_K_DEF, "niveles hi = lo -> identidad");
        cabecera(151, 72, 37, 0, 0, 1);
        comprobar_niveles(0, 65280, "niveles 0..1 (K maximo)");

        -- 5. Todas las bases
        for v in 0 to 255 loop
            cabecera(v, 255 - v, (v * 7) mod 256, 0, 0, 255);
            comprobar_ganancias(gain_from_base(v), gain_from_base(255 - v),
                                gain_from_base((v * 7) mod 256),
                                "base " & integer'image(v));
        end loop;
        cabecera(0, 15, 16, 0, 0, 255);
        comprobar_ganancias(4095, 4095, 4080, "saturacion con bases 0, 15, 16");

        -- 6. Sin hdr_valid no cambia nada
        cabecera(151, 72, 37, 16#13#, 20, 220);
        hdr_base_r <= b8(1);
        hdr_base_g <= b8(2);
        hdr_base_b <= b8(3);
        hdr_mode   <= b8(16#3F#);
        hdr_lo     <= b8(0);
        hdr_hi     <= b8(255);
        for i in 1 to 10 loop
            wait until rising_edge(clk);
        end loop;
        wait for 1 ns;
        comprobar_ganancias(432, 907, 1764, "sin hdr_valid");
        comprobar_niveles(20, recip(200), "sin hdr_valid");
        comprobar_modo('0', '0', '1', 3, "sin hdr_valid");

        -- 7. Reset
        rst <= '1';
        wait until rising_edge(clk);
        rst <= '0';
        sw_mode <= "000100";                  -- brillo 4
        wait until rising_edge(clk);
        wait for 1 ns;
        comprobar(loaded = '0', "loaded debe volver a 0 con el reset");
        comprobar_ganancias(work.fb_pkg.GAIN_R, work.fb_pkg.GAIN_G, work.fb_pkg.GAIN_B, "tras reset");
        comprobar_niveles(LVL_LO_DEF, LVL_K_DEF, "tras reset");
        comprobar_modo('0', '0', '0', 4, "switches tras reset");

        report "tb_hdr_params: OK (" & integer'image(n_ok) & " comprobaciones)";
        done <= true;
        wait;
    end process;

end sim;
