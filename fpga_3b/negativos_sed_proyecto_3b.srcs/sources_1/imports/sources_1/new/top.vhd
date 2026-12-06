library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use work.fb_pkg.ALL;
use work.img_pkg.ALL;

-- Fase 3b: base (reset, enable 25 MHz, LED) + framebuffer con negativo sintetico (24 bits)
--         + pixel_pipeline (ganancia, inversion, B/N, brillo, dithering) + VGA.
-- Switches:  sw(0) bypass   sw(1) blanco y negro   sw(2) dithering   sw(5:3) brillo (0..7)
entity top is
    Generic (
        DIV        : positive := 4;   -- 100 MHz / 4 = 25 MHz
        BLINK_BITS : positive := 24;  -- se reduce en simulacion
        USE_IMG    : boolean  := true  -- true: tu foto (img_pkg), false: escena sintetica de la fase 3
    );
    Port (
        clk       : in  STD_LOGIC;
        btn_rst_n : in  STD_LOGIC;
        sw        : in  STD_LOGIC_VECTOR(5 downto 0);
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

    component framebuffer
        Generic (INIT_PATTERN : boolean; USE_IMG : boolean);
        Port (
            clk     : in  STD_LOGIC;
            wr_en   : in  STD_LOGIC;
            wr_addr : in  unsigned(ADDR_BITS-1 downto 0);
            wr_data : in  STD_LOGIC_VECTOR(PIXEL_BITS-1 downto 0);
            rd_addr : in  unsigned(ADDR_BITS-1 downto 0);
            rd_data : out STD_LOGIC_VECTOR(PIXEL_BITS-1 downto 0)
        );
    end component;

    component vga_fb_reader
        Port (
            clk       : in  STD_LOGIC;
            hs_in     : in  STD_LOGIC;
            vs_in     : in  STD_LOGIC;
            active_in : in  STD_LOGIC;
            x         : in  unsigned(9 downto 0);
            y         : in  unsigned(9 downto 0);
            rd_addr   : out unsigned(ADDR_BITS-1 downto 0);
            hs        : out STD_LOGIC;
            vs        : out STD_LOGIC;
            act       : out STD_LOGIC;
            xl        : out unsigned(1 downto 0);
            yl        : out unsigned(1 downto 0)
        );
    end component;

    component pixel_pipeline
        Port (
            clk       : in  STD_LOGIC;
            bypass    : in  STD_LOGIC;
            bw        : in  STD_LOGIC;
            dither_en : in  STD_LOGIC;
            bright    : in  unsigned(2 downto 0);
            gain_r    : in  unsigned(11 downto 0);
            gain_g    : in  unsigned(11 downto 0);
            gain_b    : in  unsigned(11 downto 0);
            pix_in    : in  STD_LOGIC_VECTOR(23 downto 0);
            hs_in     : in  STD_LOGIC;
            vs_in     : in  STD_LOGIC;
            act_in    : in  STD_LOGIC;
            xl_in     : in  unsigned(1 downto 0);
            yl_in     : in  unsigned(1 downto 0);
            hs_out    : out STD_LOGIC;
            vs_out    : out STD_LOGIC;
            r_out     : out STD_LOGIC_VECTOR(3 downto 0);
            g_out     : out STD_LOGIC_VECTOR(3 downto 0);
            b_out     : out STD_LOGIC_VECTOR(3 downto 0)
        );
    end component;

    -- Ganancias: las de tu foto (img_pkg) o las de la escena sintetica (fb_pkg)
    constant C_GAIN_R : unsigned(11 downto 0) := to_unsigned(pick(USE_IMG, IMG_GAIN_R, GAIN_R), 12);
    constant C_GAIN_G : unsigned(11 downto 0) := to_unsigned(pick(USE_IMG, IMG_GAIN_G, GAIN_G), 12);
    constant C_GAIN_B : unsigned(11 downto 0) := to_unsigned(pick(USE_IMG, IMG_GAIN_B, GAIN_B), 12);

    signal s_rst     : STD_LOGIC;
    signal s_en      : STD_LOGIC;
    signal s_hs      : STD_LOGIC;
    signal s_vs      : STD_LOGIC;
    signal s_active  : STD_LOGIC;
    signal s_x       : unsigned(9 downto 0);
    signal s_y       : unsigned(9 downto 0);
    signal s_rd_addr : unsigned(ADDR_BITS-1 downto 0);
    signal s_rd_data : STD_LOGIC_VECTOR(PIXEL_BITS-1 downto 0);

    -- salidas del lector, alineadas con s_rd_data
    signal s_hs_r    : STD_LOGIC;
    signal s_vs_r    : STD_LOGIC;
    signal s_act_r   : STD_LOGIC;
    signal s_xl      : unsigned(1 downto 0);
    signal s_yl      : unsigned(1 downto 0);

    -- Puerto de escritura del framebuffer: sin usar hasta la fase 5 (SPI)
    signal s_wr_en   : STD_LOGIC;
    signal s_wr_addr : unsigned(ADDR_BITS-1 downto 0);
    signal s_wr_data : STD_LOGIC_VECTOR(PIXEL_BITS-1 downto 0);

    -- Switches sincronizados (2 flip-flops contra metaestabilidad)
    signal sw_m      : STD_LOGIC_VECTOR(5 downto 0) := (others => '0');
    signal sw_s      : STD_LOGIC_VECTOR(5 downto 0) := (others => '0');

begin

    s_wr_en   <= '0';
    s_wr_addr <= (others => '0');
    s_wr_data <= (others => '0');

    process(clk)
    begin
        if rising_edge(clk) then
            sw_m <= sw;
            sw_s <= sw_m;
        end if;
    end process;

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
            hs     => s_hs,
            vs     => s_vs,
            active => s_active,
            x      => s_x,
            y      => s_y
        );

    inst_fb: framebuffer
        generic map (INIT_PATTERN => true, USE_IMG => USE_IMG)
        port map (
            clk     => clk,
            wr_en   => s_wr_en,
            wr_addr => s_wr_addr,
            wr_data => s_wr_data,
            rd_addr => s_rd_addr,
            rd_data => s_rd_data
        );

    inst_reader: vga_fb_reader
        port map (
            clk       => clk,
            hs_in     => s_hs,
            vs_in     => s_vs,
            active_in => s_active,
            x         => s_x,
            y         => s_y,
            rd_addr   => s_rd_addr,
            hs        => s_hs_r,
            vs        => s_vs_r,
            act       => s_act_r,
            xl        => s_xl,
            yl        => s_yl
        );

    inst_pipe: pixel_pipeline
        port map (
            clk       => clk,
            bypass    => sw_s(0),
            bw        => sw_s(1),
            dither_en => sw_s(2),
            bright    => unsigned(sw_s(5 downto 3)),
            gain_r    => C_GAIN_R,
            gain_g    => C_GAIN_G,
            gain_b    => C_GAIN_B,
            pix_in    => s_rd_data,
            hs_in     => s_hs_r,
            vs_in     => s_vs_r,
            act_in    => s_act_r,
            xl_in     => s_xl,
            yl_in     => s_yl,
            hs_out    => vga_hs,
            vs_out    => vga_vs,
            r_out     => vga_r,
            g_out     => vga_g,
            b_out     => vga_b
        );

    led(1) <= s_rst;

end Structural;