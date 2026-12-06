library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use work.fb_pkg.ALL;

-- Fase 2: base (reset, enable 25 MHz, LED) + VGA leyendo un framebuffer
-- de 320x240 en BRAM (escalado x2). El framebuffer arranca con un patron de prueba.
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
        Port (clk : in STD_LOGIC; 
              btn_rst_n : in STD_LOGIC; 
              rst : out STD_LOGIC);
    end component;

    component clk_enable
        Generic (DIV : positive);
        Port (clk : in STD_LOGIC; 
              rst : in STD_LOGIC; 
              en : out STD_LOGIC);
    end component;

    component led_blink
        Generic (BITS : positive);
        Port (clk : in STD_LOGIC; 
              rst : in STD_LOGIC; 
              en : in STD_LOGIC; 
              led : out STD_LOGIC);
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
        Generic (INIT_PATTERN : boolean);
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
            rd_data   : in  STD_LOGIC_VECTOR(PIXEL_BITS-1 downto 0);
            hs        : out STD_LOGIC;
            vs        : out STD_LOGIC;
            r         : out STD_LOGIC_VECTOR(3 downto 0);
            g         : out STD_LOGIC_VECTOR(3 downto 0);
            b         : out STD_LOGIC_VECTOR(3 downto 0)
        );
    end component;

    signal s_rst     : STD_LOGIC;
    signal s_en      : STD_LOGIC;
    signal s_hs      : STD_LOGIC;
    signal s_vs      : STD_LOGIC;
    signal s_active  : STD_LOGIC;
    signal s_x       : unsigned(9 downto 0);
    signal s_y       : unsigned(9 downto 0);
    signal s_rd_addr : unsigned(ADDR_BITS-1 downto 0);
    signal s_rd_data : STD_LOGIC_VECTOR(PIXEL_BITS-1 downto 0);

    -- Puerto de escritura del framebuffer: sin usar hasta la fase 5 (SPI)
    signal s_wr_en   : STD_LOGIC;
    signal s_wr_addr : unsigned(ADDR_BITS-1 downto 0);
    signal s_wr_data : STD_LOGIC_VECTOR(PIXEL_BITS-1 downto 0);

begin

    s_wr_en   <= '0';
    s_wr_addr <= (others => '0');
    s_wr_data <= (others => '0');

    inst_reset: reset_sync
        port map (clk => clk, 
                  btn_rst_n => btn_rst_n, 
                  rst => s_rst);

    inst_en: clk_enable
        generic map (DIV => DIV)
        port map (clk => clk, 
                  rst => s_rst, 
                  en => s_en);

    inst_blink: led_blink
        generic map (BITS => BLINK_BITS)
        port map (clk => clk, 
                  rst => s_rst, 
                  en => s_en, 
                  led => led(0));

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
        generic map (INIT_PATTERN => true)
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
            rd_data   => s_rd_data,
            hs        => vga_hs,
            vs        => vga_vs,
            r         => vga_r,
            g         => vga_g,
            b         => vga_b
        );

    led(1) <= s_rst;

end Structural;