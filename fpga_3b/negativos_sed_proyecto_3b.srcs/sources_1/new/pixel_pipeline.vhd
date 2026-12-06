library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use work.fb_pkg.ALL;

-- Pipeline de procesado de pixel (fase 3). 5 etapas registradas = 5 ciclos de clk:
--   E1: multiplica cada canal por su ganancia           (n * gain)
--   E2: redondea, satura a 255 e INVIERTE (255 - t)      [bypass: pasa n sin tocar]
--   E3: blanco y negro opcional  Y = (77R + 150G + 29B) / 256
--   E4: brillo  p + 8*bright, saturado a 255             [bypass: se salta]
--   E5: cuantiza a 4 bits (con dithering Bayer opcional) y pone negro fuera de la zona visible
-- hs, vs, act y las coordenadas (xl, yl) viajan en paralelo para salir alineados con el color.
-- Los controles (bypass, bw, dither_en, bright) son estaticos (vienen de switches ya sincronizados).
entity pixel_pipeline is
    Port (
        clk       : in  STD_LOGIC;
        -- controles
        bypass    : in  STD_LOGIC;
        bw        : in  STD_LOGIC;
        dither_en : in  STD_LOGIC;
        bright    : in  unsigned(2 downto 0);
        -- ganancias U4.8 por canal
        gain_r    : in  unsigned(11 downto 0);
        gain_g    : in  unsigned(11 downto 0);
        gain_b    : in  unsigned(11 downto 0);
        -- entrada
        pix_in    : in  STD_LOGIC_VECTOR(23 downto 0);   -- R(23:16) G(15:8) B(7:0)
        hs_in     : in  STD_LOGIC;
        vs_in     : in  STD_LOGIC;
        act_in    : in  STD_LOGIC;
        xl_in     : in  unsigned(1 downto 0);            -- x de pantalla mod 4
        yl_in     : in  unsigned(1 downto 0);            -- y de pantalla mod 4
        -- salida VGA (RGB444)
        hs_out    : out STD_LOGIC;
        vs_out    : out STD_LOGIC;
        r_out     : out STD_LOGIC_VECTOR(3 downto 0);
        g_out     : out STD_LOGIC_VECTOR(3 downto 0);
        b_out     : out STD_LOGIC_VECTOR(3 downto 0)
    );
end pixel_pipeline;

architecture rtl of pixel_pipeline is

    subtype u8  is unsigned(7 downto 0);
    subtype u20 is unsigned(19 downto 0);

    -- (prod + 128) / 256, saturado a 255, y luego 255 - t
    function inv_gain(prod : u20) return u8 is
        variable v : unsigned(20 downto 0);
        variable q : unsigned(12 downto 0);
    begin
        v := resize(prod, 21) + 128;
        q := v(20 downto 8);
        if q > 255 then
            return to_unsigned(0, 8);          -- t = 255  ->  p = 0
        else
            return 255 - q(7 downto 0);
        end if;
    end function;

    -- a + boost, saturado a 255
    function sat_add(a : u8; boost : unsigned(8 downto 0)) return u8 is
        variable s : unsigned(8 downto 0);
    begin
        s := resize(a, 9) + boost;
        if s > 255 then
            return to_unsigned(255, 8);
        else
            return s(7 downto 0);
        end if;
    end function;

    -- cuantiza 8 -> 4 bits; con dithering suma antes el umbral de Bayer
    function quant(p : u8; thr : unsigned(3 downto 0); dith : STD_LOGIC) return STD_LOGIC_VECTOR is
        variable v : unsigned(8 downto 0);
    begin
        if dith = '1' then
            v := resize(p, 9) + resize(thr, 9);
        else
            v := resize(p, 9);
        end if;
        if v(8 downto 4) > 15 then
            return "1111";
        else
            return STD_LOGIC_VECTOR(v(7 downto 4));
        end if;
    end function;

    -- Etapa 1
    signal s1_pr, s1_pg, s1_pb : u20 := (others => '0');
    signal s1_nr, s1_ng, s1_nb : u8  := (others => '0');
    signal s1_hs, s1_vs        : STD_LOGIC := '1';
    signal s1_act              : STD_LOGIC := '0';
    signal s1_xl, s1_yl        : unsigned(1 downto 0) := (others => '0');
    -- Etapa 2
    signal s2_r, s2_g, s2_b    : u8  := (others => '0');
    signal s2_hs, s2_vs        : STD_LOGIC := '1';
    signal s2_act              : STD_LOGIC := '0';
    signal s2_xl, s2_yl        : unsigned(1 downto 0) := (others => '0');
    -- Etapa 3
    signal s3_r, s3_g, s3_b    : u8  := (others => '0');
    signal s3_hs, s3_vs        : STD_LOGIC := '1';
    signal s3_act              : STD_LOGIC := '0';
    signal s3_xl, s3_yl        : unsigned(1 downto 0) := (others => '0');
    -- Etapa 4
    signal s4_r, s4_g, s4_b    : u8  := (others => '0');
    signal s4_hs, s4_vs        : STD_LOGIC := '1';
    signal s4_act              : STD_LOGIC := '0';
    signal s4_xl, s4_yl        : unsigned(1 downto 0) := (others => '0');
    -- Etapa 5 (salida)
    signal o_r, o_g, o_b       : STD_LOGIC_VECTOR(3 downto 0) := (others => '0');
    signal o_hs, o_vs          : STD_LOGIC := '1';

begin

    process(clk)
        variable gray  : unsigned(15 downto 0);
        variable y8    : u8;
        variable boost : unsigned(8 downto 0);
        variable thr   : unsigned(3 downto 0);
    begin
        if rising_edge(clk) then

            -- E1: productos
            s1_pr  <= unsigned(pix_in(23 downto 16)) * gain_r;
            s1_pg  <= unsigned(pix_in(15 downto 8))  * gain_g;
            s1_pb  <= unsigned(pix_in(7 downto 0))   * gain_b;
            s1_nr  <= unsigned(pix_in(23 downto 16));
            s1_ng  <= unsigned(pix_in(15 downto 8));
            s1_nb  <= unsigned(pix_in(7 downto 0));
            s1_hs  <= hs_in;   s1_vs <= vs_in;   s1_act <= act_in;
            s1_xl  <= xl_in;   s1_yl <= yl_in;

            -- E2: ganancia redondeada + saturacion + inversion (o bypass)
            if bypass = '1' then
                s2_r <= s1_nr;  s2_g <= s1_ng;  s2_b <= s1_nb;
            else
                s2_r <= inv_gain(s1_pr);
                s2_g <= inv_gain(s1_pg);
                s2_b <= inv_gain(s1_pb);
            end if;
            s2_hs  <= s1_hs;   
            s2_vs <= s1_vs;  
            s2_act <= s1_act;
            s2_xl  <= s1_xl;   
            s2_yl <= s1_yl;

            -- E3: blanco y negro
            gray := (s2_r * to_unsigned(77, 8)) +
                    (s2_g * to_unsigned(150, 8)) +
                    (s2_b * to_unsigned(29, 8));
            y8 := gray(15 downto 8);
            if bw = '1' and bypass = '0' then
                s3_r <= y8;  
                s3_g <= y8;  
                s3_b <= y8;
            else
                s3_r <= s2_r;  
                s3_g <= s2_g;  
                s3_b <= s2_b;
            end if;
            s3_hs  <= s2_hs;   
            s3_vs <= s2_vs;   
            s3_act <= s2_act;
            s3_xl  <= s2_xl;   
            s3_yl <= s2_yl;

            -- E4: brillo
            boost := shift_left(resize(bright, 9), 3);      -- 8 * bright
            if bypass = '1' then
                s4_r <= s3_r;  
                s4_g <= s3_g;  
                s4_b <= s3_b;
            else
                s4_r <= sat_add(s3_r, boost);
                s4_g <= sat_add(s3_g, boost);
                s4_b <= sat_add(s3_b, boost);
            end if;
            s4_hs  <= s3_hs;   
            s4_vs <= s3_vs;   
            s4_act <= s3_act;
            s4_xl  <= s3_xl;   
            s4_yl <= s3_yl;

            -- E5: cuantizacion a 4 bits (+ dithering) y blanking
            thr := to_unsigned(BAYER_M(to_integer(s4_yl), to_integer(s4_xl)), 4);
            if s4_act = '1' then
                o_r <= quant(s4_r, thr, dither_en);
                o_g <= quant(s4_g, thr, dither_en);
                o_b <= quant(s4_b, thr, dither_en);
            else
                o_r <= (others => '0');
                o_g <= (others => '0');
                o_b <= (others => '0');
            end if;
            o_hs <= s4_hs;
            o_vs <= s4_vs;

        end if;
    end process;

    hs_out <= o_hs;
    vs_out <= o_vs;
    r_out  <= o_r;
    g_out  <= o_g;
    b_out  <= o_b;

end rtl;