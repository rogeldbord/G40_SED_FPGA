library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

-- Fase 1: base (reset, enable 25 MHz, LED) + salida VGA con barras de color.
entity top is
    Generic (
        DIV        : positive := 4;   -- 100 MHz / 4 = 25 MHz
        BLINK_BITS : positive := 24   -- se reduce en simulacion
    );
    Port (
        clk       : in  STD_LOGIC;
        btn_rst_n : in  STD_LOGIC;
        led       : out STD_LOGIC_VECTOR(1 downto 0);  -- led(0): parpadeo, led(1): reset activo
        vga_r     : out STD_LOGIC_VECTOR(3 downto 0);
        vga_g     : out STD_LOGIC_VECTOR(3 downto 0);
        vga_b     : out STD_LOGIC_VECTOR(3 downto 0);
        vga_hs    : out STD_LOGIC;
        vga_vs    : out STD_LOGIC
    );
end top;

architecture Structural of top is

    component reset_sync
        Port (clk : in STD_LOGIC; btn_rst_n : in STD_LOGIC; rst : out STD_LOGIC);
    end component;

    component clk_enable
        Generic (DIV : positive);
        Port (clk : in STD_LOGIC; rst : in STD_LOGIC; en : out STD_LOGIC);
    end component;

    component led_blink
        Generic (BITS : positive);
        Port (clk : in STD_LOGIC; rst : in STD_LOGIC; en : in STD_LOGIC; led : out STD_LOGIC);
    end component;

    component vga_timing
        Port (
            clk    : in  STD_LOGIC;
            rst    : in  STD_LOGIC;
            en     : in  STD_LOGIC;
            hs     : out STD_LOGIC;
            vs     : out STD_LOGIC;
            active : out STD_LOGIC;
            x      : out unsigned(9 downto 0);
            y      : out unsigned(9 downto 0)
        );
    end component;

    component vga_bars
        Port (
            active : in  STD_LOGIC;
            x      : in  unsigned(9 downto 0);
            r      : out STD_LOGIC_VECTOR(3 downto 0);
            g      : out STD_LOGIC_VECTOR(3 downto 0);
            b      : out STD_LOGIC_VECTOR(3 downto 0)
        );
    end component;

    signal s_rst    : STD_LOGIC;
    signal s_en     : STD_LOGIC;
    signal s_active : STD_LOGIC;
    signal s_x      : unsigned(9 downto 0);
    signal s_y      : unsigned(9 downto 0);

begin

    inst_reset: reset_sync
        port map (clk => clk, btn_rst_n => btn_rst_n, rst => s_rst);

    inst_en: clk_enable
        generic map (DIV => DIV)
        port map (clk => clk, rst => s_rst, en => s_en);

    inst_blink: led_blink
        generic map (BITS => BLINK_BITS)
        port map (clk => clk, rst => s_rst, en => s_en, led => led(0));

    inst_vga: vga_timing
        port map (
            clk    => clk,
            rst    => s_rst,
            en     => s_en,
            hs     => vga_hs,
            vs     => vga_vs,
            active => s_active,
            x      => s_x,
            y      => s_y
        );

    inst_bars: vga_bars
        port map (
            active => s_active,
            x      => s_x,
            r      => vga_r,
            g      => vga_g,
            b      => vga_b
        );

    led(1) <= s_rst;

end Structural;