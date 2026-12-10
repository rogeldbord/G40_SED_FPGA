library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use work.fb_pkg.ALL;
use work.crc16_pkg.ALL;

-- Fase 5: camino de datos de la recepcion.
--
-- Cada transferencia (un CS_n) empieza con un pulso de clr desde rx_fsm, que pone a
-- cero el contador de bytes y carga el CRC con 0xFFFF.
--
-- Cabecera (hdr_mode = 1): guarda los 16 bytes.
--   0-1 A5 5A | 2 tipo 01 | 3 version 01 | 4-5 ancho 320 | 6-7 alto 240 |
--   8-10 color base R,G,B | 11 modo | 12 nivel lo | 13 nivel hi | 14-15 CRC16
--
-- Bloque (hdr_mode = 0): 2 B de indice + 480 B (160 pixeles RGB) + 2 B de CRC16 = 484 B.
--   El indice debe ser el esperado (0, 1, 2 ... 479). Cada 3 bytes forman un pixel de
--   24 bits (R en 23..16) que se escribe en el framebuffer en indice*160 + n.
--   Se escribe a la vez que llega (no hay doble buffer). Si el bloque luego tiene el
--   CRC mal, rx_fsm pasa a ERROR y la STM32 aborta la imagen.
--
-- Todos los campos multibyte van en big endian (MSB primero), igual que el SPI.
entity rx_datapath is
    Port (
        clk        : in  STD_LOGIC;
        rst        : in  STD_LOGIC;
        -- desde spi_slave
        byte_data  : in  STD_LOGIC_VECTOR(7 downto 0);
        byte_valid : in  STD_LOGIC;
        -- control desde rx_fsm
        clr        : in  STD_LOGIC;   -- pulso: empieza una transferencia
        hdr_mode   : in  STD_LOGIC;   -- 1: cabecera, 0: bloque
        wr_allow   : in  STD_LOGIC;   -- 1 mientras se recibe un bloque
        blk_rst    : in  STD_LOGIC;   -- pulso: bloque esperado = 0
        blk_next   : in  STD_LOGIC;   -- pulso: bloque esperado + 1
        -- estado hacia rx_fsm
        bcnt       : out unsigned(9 downto 0);   -- bytes de la transferencia (satura)
        crc_ok     : out STD_LOGIC;              -- CRC de lo recibido (con su CRC) = 0
        hdr_fmt_ok : out STD_LOGIC;              -- magic, tipo, version y tamano correctos
        idx_ok     : out STD_LOGIC;              -- indice del bloque = el esperado
        last_blk   : out STD_LOGIC;              -- el esperado es el ultimo (479)
        -- campos de la cabecera hacia hdr_params
        hdr_base_r : out STD_LOGIC_VECTOR(7 downto 0);
        hdr_base_g : out STD_LOGIC_VECTOR(7 downto 0);
        hdr_base_b : out STD_LOGIC_VECTOR(7 downto 0);
        hdr_mode_b : out STD_LOGIC_VECTOR(7 downto 0);
        hdr_lo     : out STD_LOGIC_VECTOR(7 downto 0);
        hdr_hi     : out STD_LOGIC_VECTOR(7 downto 0);
        -- puerto de escritura del framebuffer
        wr_en      : out STD_LOGIC;
        wr_addr    : out unsigned(ADDR_BITS-1 downto 0);
        wr_data    : out STD_LOGIC_VECTOR(PIXEL_BITS-1 downto 0)
    );
end rx_datapath;

architecture rtl of rx_datapath is

    constant HDR_BYTES : integer := 16;
    constant PIX_BLK   : integer := 160;                 -- pixeles por bloque
    constant BLK_BYTES : integer := 2 + 3 * PIX_BLK + 2;  -- 484
    constant N_BLK     : integer := DEPTH / PIX_BLK;     -- 480

    type hdr_t is array (0 to HDR_BYTES-1) of STD_LOGIC_VECTOR(7 downto 0);
    signal hdr     : hdr_t := (others => (others => '0'));

    signal cnt     : unsigned(9 downto 0) := (others => '0');
    signal crc     : STD_LOGIC_VECTOR(15 downto 0) := CRC_INIT;

    signal idx_hi  : STD_LOGIC_VECTOR(7 downto 0) := (others => '0');
    signal exp_blk : unsigned(8 downto 0) := (others => '0');   -- 0..479
    signal idx_eq  : STD_LOGIC := '0';

    signal base    : unsigned(ADDR_BITS-1 downto 0) := (others => '0');
    signal pix_n   : unsigned(7 downto 0) := (others => '0');   -- 0..159
    signal ph      : unsigned(1 downto 0) := (others => '0');   -- byte dentro del pixel
    signal r_b, g_b : STD_LOGIC_VECTOR(7 downto 0) := (others => '0');

    signal r_wr_en   : STD_LOGIC := '0';
    signal r_wr_addr : unsigned(ADDR_BITS-1 downto 0) := (others => '0');
    signal r_wr_data : STD_LOGIC_VECTOR(PIXEL_BITS-1 downto 0) := (others => '0');

    function u16(hi, lo : STD_LOGIC_VECTOR(7 downto 0)) return integer is
    begin
        return to_integer(unsigned(STD_LOGIC_VECTOR'(hi & lo)));
    end function;

begin

    process(clk)
        variable i : integer;
    begin
        if rising_edge(clk) then
            r_wr_en <= '0';

            if rst = '1' then
                cnt     <= (others => '0');
                crc     <= CRC_INIT;
                exp_blk <= (others => '0');
                idx_eq  <= '0';
                ph      <= (others => '0');
                pix_n   <= (others => '0');
            else
                -- contador de bloque esperado
                if blk_rst = '1' then
                    exp_blk <= (others => '0');
                elsif blk_next = '1' then
                    exp_blk <= exp_blk + 1;
                end if;

                if clr = '1' then
                    cnt    <= (others => '0');
                    crc    <= CRC_INIT;
                    ph     <= (others => '0');
                    pix_n  <= (others => '0');
                    idx_eq <= '0';
                elsif byte_valid = '1' then
                    crc <= crc16_byte(crc, byte_data);
                    if cnt /= 1023 then
                        cnt <= cnt + 1;
                    end if;
                    i := to_integer(cnt);

                    if hdr_mode = '1' then
                        -- cabecera
                        if i < HDR_BYTES then
                            hdr(i) <= byte_data;
                        end if;
                    else
                        -- bloque
                        if i = 0 then
                            idx_hi <= byte_data;
                        elsif i = 1 then
                            base <= resize(resize(unsigned(STD_LOGIC_VECTOR'(idx_hi & byte_data)), ADDR_BITS)
                                           * to_unsigned(PIX_BLK, 8), ADDR_BITS);
                            if unsigned(STD_LOGIC_VECTOR'(idx_hi & byte_data)) = resize(exp_blk, 16) then
                                idx_eq <= '1';
                            else
                                idx_eq <= '0';
                            end if;
                        elsif i < 2 + 3 * PIX_BLK then
                            -- datos: R, G, B
                            case ph is
                                when "00" =>
                                    r_b <= byte_data;
                                    ph  <= "01";
                                when "01" =>
                                    g_b <= byte_data;
                                    ph  <= "10";
                                when others =>
                                    ph <= "00";
                                    if wr_allow = '1' and idx_eq = '1' then
                                        r_wr_en   <= '1';
                                        r_wr_addr <= base + pix_n;
                                        r_wr_data <= r_b & g_b & byte_data;
                                    end if;
                                    pix_n <= pix_n + 1;
                            end case;
                        end if;
                    end if;
                end if;
            end if;
        end if;
    end process;

    bcnt     <= cnt;
    crc_ok   <= '1' when crc = x"0000" else '0';
    idx_ok   <= idx_eq;
    last_blk <= '1' when exp_blk = N_BLK - 1 else '0';

    hdr_fmt_ok <= '1' when hdr(0) = x"A5" and hdr(1) = x"5A" and
                           hdr(2) = x"01" and hdr(3) = x"01" and
                           u16(hdr(4), hdr(5)) = IMG_W and
                           u16(hdr(6), hdr(7)) = IMG_H
                  else '0';

    hdr_base_r <= hdr(8);
    hdr_base_g <= hdr(9);
    hdr_base_b <= hdr(10);
    hdr_mode_b <= hdr(11);
    hdr_lo     <= hdr(12);
    hdr_hi     <= hdr(13);

    wr_en   <= r_wr_en;
    wr_addr <= r_wr_addr;
    wr_data <= r_wr_data;

end rtl;
