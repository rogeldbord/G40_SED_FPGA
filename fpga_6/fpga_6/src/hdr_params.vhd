library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use work.fb_pkg.ALL;

-- Fase 6: parametros de la cabecera -> pipeline de pixeles.
--
-- Cuando rx_fsm (persona 1) valida una cabecera (CRC correcto) da un pulso de un
-- ciclo en hdr_valid con los campos de la cabecera estables en ese mismo ciclo:
--   hdr_base_r/g/b  bytes 8, 9, 10   color base de la mascara naranja
--   hdr_mode        byte 11          bits 2..0 brillo, 3 B/N, 4 dithering, 5 bypass
--   hdr_lo, hdr_hi  bytes 12, 13     niveles sobre el positivo (lo = 0, hi = 255: sin cambio)
--
-- Ciclo 1: se guardan los bytes.  Ciclo 2: se leen las ROM de reciprocos y se
-- actualizan las salidas. Las salidas son registros y no cambian entre cabeceras.
--
--   ganancia = min(4095, round(65280 / base))       (U4.8, igual que el script de Python)
--   K        = round(65280 / (hi - lo))             (si hi <= lo: lo = 0, K = 256, identidad)
--
-- Hasta la primera cabecera (y despues de cada reset) se usan las ganancias de los
-- generics, niveles identidad y el modo de los switches, como en la fase 3.
entity hdr_params is
    Generic (
        DEF_GAIN_R : integer := GAIN_R;
        DEF_GAIN_G : integer := GAIN_G;
        DEF_GAIN_B : integer := GAIN_B
    );
    Port (
        clk        : in  STD_LOGIC;
        rst        : in  STD_LOGIC;
        -- desde la recepcion SPI (persona 1)
        hdr_valid  : in  STD_LOGIC;
        hdr_base_r : in  STD_LOGIC_VECTOR(7 downto 0);
        hdr_base_g : in  STD_LOGIC_VECTOR(7 downto 0);
        hdr_base_b : in  STD_LOGIC_VECTOR(7 downto 0);
        hdr_mode   : in  STD_LOGIC_VECTOR(7 downto 0);
        hdr_lo     : in  STD_LOGIC_VECTOR(7 downto 0);
        hdr_hi     : in  STD_LOGIC_VECTOR(7 downto 0);
        -- modo de los switches ya sincronizados, mismo formato que hdr_mode(5 downto 0)
        sw_mode    : in  STD_LOGIC_VECTOR(5 downto 0);
        -- hacia el pipeline
        loaded     : out STD_LOGIC;                 -- 1 desde la primera cabecera
        gain_r     : out unsigned(11 downto 0);
        gain_g     : out unsigned(11 downto 0);
        gain_b     : out unsigned(11 downto 0);
        lvl_lo     : out unsigned(7 downto 0);
        lvl_k      : out unsigned(15 downto 0);
        bypass     : out STD_LOGIC;
        bw         : out STD_LOGIC;
        dither_en  : out STD_LOGIC;
        bright     : out unsigned(2 downto 0)
    );
end hdr_params;

architecture rtl of hdr_params is

    type rom_t is array (0 to 255) of unsigned(15 downto 0);

    function init_recip return rom_t is
        variable r : rom_t;
    begin
        for d in 0 to 255 loop
            r(d) := to_unsigned(recip(d), 16);
        end loop;
        return r;
    end function;

    -- ROM de reciprocos: round(65280 / d). La sintesis la deja en LUT (256 x 16 bits).
    constant RECIP_ROM : rom_t := init_recip;

    function to_gain(v : unsigned(15 downto 0)) return unsigned is
    begin
        if v > 4095 then
            return to_unsigned(4095, 12);
        else
            return v(11 downto 0);
        end if;
    end function;

    -- bytes de la cabecera guardados
    signal b_r, b_g, b_b : unsigned(7 downto 0) := (others => '0');
    signal b_lo, b_hi    : unsigned(7 downto 0) := (others => '0');
    signal b_mode        : STD_LOGIC_VECTOR(5 downto 0) := (others => '0');
    signal upd           : STD_LOGIC := '0';

    -- registros de salida
    signal r_loaded      : STD_LOGIC := '0';
    signal r_mode        : STD_LOGIC_VECTOR(5 downto 0) := (others => '0');
    signal r_gain_r      : unsigned(11 downto 0) := to_unsigned(DEF_GAIN_R, 12);
    signal r_gain_g      : unsigned(11 downto 0) := to_unsigned(DEF_GAIN_G, 12);
    signal r_gain_b      : unsigned(11 downto 0) := to_unsigned(DEF_GAIN_B, 12);
    signal r_lo          : unsigned(7 downto 0)  := to_unsigned(LVL_LO_DEF, 8);
    signal r_k           : unsigned(15 downto 0) := to_unsigned(LVL_K_DEF, 16);

    signal mode          : STD_LOGIC_VECTOR(5 downto 0);

begin

    process(clk)
    begin
        if rising_edge(clk) then
            if rst = '1' then
                upd      <= '0';
                r_loaded <= '0';
                r_mode   <= (others => '0');
                r_gain_r <= to_unsigned(DEF_GAIN_R, 12);
                r_gain_g <= to_unsigned(DEF_GAIN_G, 12);
                r_gain_b <= to_unsigned(DEF_GAIN_B, 12);
                r_lo     <= to_unsigned(LVL_LO_DEF, 8);
                r_k      <= to_unsigned(LVL_K_DEF, 16);
            else
                -- Ciclo 1: guardar la cabecera
                upd <= hdr_valid;
                if hdr_valid = '1' then
                    b_r    <= unsigned(hdr_base_r);
                    b_g    <= unsigned(hdr_base_g);
                    b_b    <= unsigned(hdr_base_b);
                    b_lo   <= unsigned(hdr_lo);
                    b_hi   <= unsigned(hdr_hi);
                    b_mode <= hdr_mode(5 downto 0);
                end if;

                -- Ciclo 2: ROM y salidas
                if upd = '1' then
                    r_loaded <= '1';
                    r_mode   <= b_mode;
                    r_gain_r <= to_gain(RECIP_ROM(to_integer(b_r)));
                    r_gain_g <= to_gain(RECIP_ROM(to_integer(b_g)));
                    r_gain_b <= to_gain(RECIP_ROM(to_integer(b_b)));
                    if b_hi > b_lo then
                        r_lo <= b_lo;
                        r_k  <= RECIP_ROM(to_integer(b_hi - b_lo));
                    else
                        r_lo <= to_unsigned(LVL_LO_DEF, 8);
                        r_k  <= to_unsigned(LVL_K_DEF, 16);
                    end if;
                end if;
            end if;
        end if;
    end process;

    -- Modo: el de la cabecera si ya ha llegado alguna, si no el de los switches
    mode <= r_mode when r_loaded = '1' else sw_mode;

    loaded    <= r_loaded;
    gain_r    <= r_gain_r;
    gain_g    <= r_gain_g;
    gain_b    <= r_gain_b;
    lvl_lo    <= r_lo;
    lvl_k     <= r_k;
    bright    <= unsigned(mode(2 downto 0));
    bw        <= mode(3);
    dither_en <= mode(4);
    bypass    <= mode(5);

end rtl;
