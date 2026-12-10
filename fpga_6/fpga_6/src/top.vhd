library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use work.fb_pkg.ALL;
use work.img_pkg.ALL;

-- Fase 3b: base (reset, enable 25 MHz, LED) + framebuffer con negativo sintetico (24 bits)
--         + pixel_pipeline (ganancia, inversion, niveles, B/N, brillo, dithering) + VGA.
-- Fase 4:  spi_slave (recepcion SPI modo 0 desde la STM32, Pmod JA).
-- Fase 5:  rx_fsm + rx_datapath: cabecera y 480 bloques con indice y CRC16, escritura en el
--          framebuffer, lineas ready y err hacia la STM32 y watchdog de 100 ms.
-- Fase 6:  hdr_params pasa los parametros de la cabecera (color base, modo, niveles) al
--          pipeline. Hasta que llegue una cabecera se usan las ganancias fijas y los switches.
-- Switches:  sw(0) bypass   sw(1) blanco y negro   sw(2) dithering   sw(5:3) brillo (0..7)
-- LED: 0 parpadeo | 1 reset | 2 cabecera cargada | 3 err |
--      5..4 estado de la FPGA: 00 ESPERA, 01 RECIBIR, 10 MOSTRAR, 11 ERROR
entity top is
    Generic (
        DIV        : positive := 4;   -- 100 MHz / 4 = 25 MHz
        BLINK_BITS : positive := 24;  -- se reduce en simulacion
        USE_IMG    : boolean  := true;  -- true: tu foto (img_pkg), false: escena sintetica de la fase 3
        TIMEOUT    : positive := 10_000_000  -- watchdog de la recepcion (100 ms); menor en simulacion
    );
    Port (
        clk       : in  STD_LOGIC;
        btn_rst_n : in  STD_LOGIC;
        sw        : in  STD_LOGIC_VECTOR(5 downto 0);
        led       : out STD_LOGIC_VECTOR(5 downto 0);
        -- enlace SPI con la STM32 (Pmod JA)
        spi_cs_n  : in  STD_LOGIC;
        spi_sck   : in  STD_LOGIC;
        spi_mosi  : in  STD_LOGIC;
        spi_ready : out STD_LOGIC;
        spi_err   : out STD_LOGIC;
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
            lvl_lo    : in  unsigned(7 downto 0);
            lvl_k     : in  unsigned(15 downto 0);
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

    component hdr_params
        Generic (DEF_GAIN_R : integer; DEF_GAIN_G : integer; DEF_GAIN_B : integer);
        Port (
            clk        : in  STD_LOGIC;
            rst        : in  STD_LOGIC;
            hdr_valid  : in  STD_LOGIC;
            hdr_base_r : in  STD_LOGIC_VECTOR(7 downto 0);
            hdr_base_g : in  STD_LOGIC_VECTOR(7 downto 0);
            hdr_base_b : in  STD_LOGIC_VECTOR(7 downto 0);
            hdr_mode   : in  STD_LOGIC_VECTOR(7 downto 0);
            hdr_lo     : in  STD_LOGIC_VECTOR(7 downto 0);
            hdr_hi     : in  STD_LOGIC_VECTOR(7 downto 0);
            sw_mode    : in  STD_LOGIC_VECTOR(5 downto 0);
            loaded     : out STD_LOGIC;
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
    end component;

    -- Ganancias por defecto: las de tu foto (img_pkg) o las de la escena sintetica (fb_pkg)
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

    -- Puerto de escritura del framebuffer (lo maneja rx_datapath)
    signal s_wr_en   : STD_LOGIC;
    signal s_wr_addr : unsigned(ADDR_BITS-1 downto 0);
    signal s_wr_data : STD_LOGIC_VECTOR(PIXEL_BITS-1 downto 0);

    -- Recepcion SPI
    signal s_byte_data  : STD_LOGIC_VECTOR(7 downto 0);
    signal s_byte_valid : STD_LOGIC;
    signal s_cs_start   : STD_LOGIC;
    signal s_cs_end     : STD_LOGIC;
    signal s_clr        : STD_LOGIC;
    signal s_hdr_mode_c : STD_LOGIC;
    signal s_wr_allow   : STD_LOGIC;
    signal s_blk_rst    : STD_LOGIC;
    signal s_blk_next   : STD_LOGIC;
    signal s_bcnt       : unsigned(9 downto 0);
    signal s_crc_ok     : STD_LOGIC;
    signal s_fmt_ok     : STD_LOGIC;
    signal s_idx_ok     : STD_LOGIC;
    signal s_last_blk   : STD_LOGIC;
    signal s_estado     : STD_LOGIC_VECTOR(1 downto 0);
    signal s_err        : STD_LOGIC;

    -- Cabecera recibida (pulso hdr_valid de un ciclo con los campos estables)
    signal s_hdr_valid  : STD_LOGIC;
    signal s_hdr_base_r : STD_LOGIC_VECTOR(7 downto 0);
    signal s_hdr_base_g : STD_LOGIC_VECTOR(7 downto 0);
    signal s_hdr_base_b : STD_LOGIC_VECTOR(7 downto 0);
    signal s_hdr_mode   : STD_LOGIC_VECTOR(7 downto 0);
    signal s_hdr_lo     : STD_LOGIC_VECTOR(7 downto 0);
    signal s_hdr_hi     : STD_LOGIC_VECTOR(7 downto 0);

    -- Parametros que salen de hdr_params hacia el pipeline
    signal s_sw_mode    : STD_LOGIC_VECTOR(5 downto 0);
    signal s_gain_r     : unsigned(11 downto 0);
    signal s_gain_g     : unsigned(11 downto 0);
    signal s_gain_b     : unsigned(11 downto 0);
    signal s_lvl_lo     : unsigned(7 downto 0);
    signal s_lvl_k      : unsigned(15 downto 0);
    signal s_bypass     : STD_LOGIC;
    signal s_bw         : STD_LOGIC;
    signal s_dither     : STD_LOGIC;
    signal s_bright     : unsigned(2 downto 0);

    -- Switches sincronizados (2 flip-flops contra metaestabilidad)
    signal sw_m      : STD_LOGIC_VECTOR(5 downto 0) := (others => '0');
    signal sw_s      : STD_LOGIC_VECTOR(5 downto 0) := (others => '0');

begin

    -- Fase 4: recepcion SPI
    inst_spi: entity work.spi_slave
        port map (
            clk        => clk,
            rst        => s_rst,
            sck        => spi_sck,
            mosi       => spi_mosi,
            cs_n       => spi_cs_n,
            byte_data  => s_byte_data,
            byte_valid => s_byte_valid,
            sck_rise   => open,
            cs_start   => s_cs_start,
            cs_end     => s_cs_end
        );

    -- Fase 5: maquina de estados y camino de datos de la recepcion
    inst_rx_fsm: entity work.rx_fsm
        generic map (TIMEOUT => TIMEOUT)
        port map (
            clk        => clk,
            rst        => s_rst,
            cs_start   => s_cs_start,
            cs_end     => s_cs_end,
            byte_valid => s_byte_valid,
            bcnt       => s_bcnt,
            crc_ok     => s_crc_ok,
            hdr_fmt_ok => s_fmt_ok,
            idx_ok     => s_idx_ok,
            last_blk   => s_last_blk,
            clr        => s_clr,
            hdr_mode   => s_hdr_mode_c,
            wr_allow   => s_wr_allow,
            blk_rst    => s_blk_rst,
            blk_next   => s_blk_next,
            hdr_valid  => s_hdr_valid,
            ready      => spi_ready,
            err        => s_err,
            estado     => s_estado
        );

    inst_rx_dp: entity work.rx_datapath
        port map (
            clk        => clk,
            rst        => s_rst,
            byte_data  => s_byte_data,
            byte_valid => s_byte_valid,
            clr        => s_clr,
            hdr_mode   => s_hdr_mode_c,
            wr_allow   => s_wr_allow,
            blk_rst    => s_blk_rst,
            blk_next   => s_blk_next,
            bcnt       => s_bcnt,
            crc_ok     => s_crc_ok,
            hdr_fmt_ok => s_fmt_ok,
            idx_ok     => s_idx_ok,
            last_blk   => s_last_blk,
            hdr_base_r => s_hdr_base_r,
            hdr_base_g => s_hdr_base_g,
            hdr_base_b => s_hdr_base_b,
            hdr_mode_b => s_hdr_mode,
            hdr_lo     => s_hdr_lo,
            hdr_hi     => s_hdr_hi,
            wr_en      => s_wr_en,
            wr_addr    => s_wr_addr,
            wr_data    => s_wr_data
        );

    spi_err <= s_err;
    led(3)  <= s_err;
    led(5 downto 4) <= s_estado;

    -- Switches con el mismo formato que el byte de modo:
    -- bits 2..0 brillo, 3 B/N, 4 dithering, 5 bypass
    s_sw_mode <= sw_s(0) & sw_s(2) & sw_s(1) & sw_s(5 downto 3);

    inst_params: hdr_params
        generic map (DEF_GAIN_R => to_integer(C_GAIN_R),
                     DEF_GAIN_G => to_integer(C_GAIN_G),
                     DEF_GAIN_B => to_integer(C_GAIN_B))
        port map (
            clk        => clk,
            rst        => s_rst,
            hdr_valid  => s_hdr_valid,
            hdr_base_r => s_hdr_base_r,
            hdr_base_g => s_hdr_base_g,
            hdr_base_b => s_hdr_base_b,
            hdr_mode   => s_hdr_mode,
            hdr_lo     => s_hdr_lo,
            hdr_hi     => s_hdr_hi,
            sw_mode    => s_sw_mode,
            loaded     => led(2),
            gain_r     => s_gain_r,
            gain_g     => s_gain_g,
            gain_b     => s_gain_b,
            lvl_lo     => s_lvl_lo,
            lvl_k      => s_lvl_k,
            bypass     => s_bypass,
            bw         => s_bw,
            dither_en  => s_dither,
            bright     => s_bright
        );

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
            bypass    => s_bypass,
            bw        => s_bw,
            dither_en => s_dither,
            bright    => s_bright,
            gain_r    => s_gain_r,
            gain_g    => s_gain_g,
            gain_b    => s_gain_b,
            lvl_lo    => s_lvl_lo,
            lvl_k     => s_lvl_k,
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