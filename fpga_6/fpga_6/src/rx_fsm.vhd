library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

-- Fase 5: maquina de estados de la recepcion (Moore, 8 estados).
--
--   IDLE --cs_start--> RX_HEADER --cs_end--> CHECK_HEADER --ok--> WAIT_BLOCK
--   WAIT_BLOCK --cs_start--> RX_BLOCK --cs_end--> CHECK_BLOCK --ok--> WAIT_BLOCK
--                                                             --ok, ultimo--> DONE
--   CHECK_* mal, o sin actividad durante TIMEOUT ciclos --> ERROR
--   DONE y ERROR --cs_start--> RX_HEADER (imagen nueva; err se borra)
--
-- Estado general (para la memoria y los LED): ESPERA = IDLE, RECIBIR = RX_*, CHECK_*
-- y WAIT_BLOCK, MOSTRAR = DONE, ERROR = ERROR.
--
-- Lineas hacia la STM32:
--   ready = 1 en IDLE, WAIT_BLOCK, DONE y ERROR: se puede enviar la siguiente trama.
--         Baja mientras se recibe y comprueba, asi que la subida tras un bloque es su ACK.
--   err   = 1 solo en ERROR, y se mantiene hasta la siguiente transferencia.
entity rx_fsm is
    Generic (
        TIMEOUT : positive := 10_000_000   -- 100 ms a 100 MHz sin bytes ni bloques
    );
    Port (
        clk        : in  STD_LOGIC;
        rst        : in  STD_LOGIC;
        -- desde spi_slave
        cs_start   : in  STD_LOGIC;
        cs_end     : in  STD_LOGIC;
        byte_valid : in  STD_LOGIC;
        -- desde rx_datapath
        bcnt       : in  unsigned(9 downto 0);
        crc_ok     : in  STD_LOGIC;
        hdr_fmt_ok : in  STD_LOGIC;
        idx_ok     : in  STD_LOGIC;
        last_blk   : in  STD_LOGIC;
        -- hacia rx_datapath
        clr        : out STD_LOGIC;
        hdr_mode   : out STD_LOGIC;
        wr_allow   : out STD_LOGIC;
        blk_rst    : out STD_LOGIC;
        blk_next   : out STD_LOGIC;
        -- hacia hdr_params
        hdr_valid  : out STD_LOGIC;
        -- hacia la STM32 y los LED
        ready      : out STD_LOGIC;
        err        : out STD_LOGIC;
        estado     : out STD_LOGIC_VECTOR(1 downto 0)   -- 00 ESPERA, 01 RECIBIR, 10 MOSTRAR, 11 ERROR
    );
end rx_fsm;

architecture rtl of rx_fsm is

    type st_t is (IDLE, RX_HEADER, CHECK_HEADER, WAIT_BLOCK, RX_BLOCK, CHECK_BLOCK, DONE, ERR_ST);
    signal st : st_t := IDLE;

    constant HDR_BYTES : integer := 16;
    constant BLK_BYTES : integer := 484;

    signal wd : integer range 0 to TIMEOUT := 0;   -- watchdog

    signal r_clr, r_blk_rst, r_blk_next, r_hdr_valid : STD_LOGIC := '0';

begin

    process(clk)
    begin
        if rising_edge(clk) then
            -- pulsos de un ciclo
            r_clr       <= '0';
            r_blk_rst   <= '0';
            r_blk_next  <= '0';
            r_hdr_valid <= '0';

            if rst = '1' then
                st <= IDLE;
                wd <= 0;
            else
                -- watchdog: cuenta mientras se espera algo de la STM32
                if st = RX_HEADER or st = WAIT_BLOCK or st = RX_BLOCK then
                    if byte_valid = '1' or cs_start = '1' or cs_end = '1' then
                        wd <= 0;
                    elsif wd < TIMEOUT then
                        wd <= wd + 1;
                    end if;
                else
                    wd <= 0;
                end if;

                case st is
                    when IDLE | DONE | ERR_ST =>
                        if cs_start = '1' then
                            r_clr <= '1';
                            st    <= RX_HEADER;
                        end if;

                    when RX_HEADER =>
                        if cs_end = '1' then
                            st <= CHECK_HEADER;
                        elsif wd = TIMEOUT then
                            st <= ERR_ST;
                        end if;

                    when CHECK_HEADER =>
                        if bcnt = HDR_BYTES and crc_ok = '1' and hdr_fmt_ok = '1' then
                            r_hdr_valid <= '1';
                            r_blk_rst   <= '1';
                            st          <= WAIT_BLOCK;
                        else
                            st <= ERR_ST;
                        end if;

                    when WAIT_BLOCK =>
                        if cs_start = '1' then
                            r_clr <= '1';
                            st    <= RX_BLOCK;
                        elsif wd = TIMEOUT then
                            st <= ERR_ST;
                        end if;

                    when RX_BLOCK =>
                        if cs_end = '1' then
                            st <= CHECK_BLOCK;
                        elsif wd = TIMEOUT then
                            st <= ERR_ST;
                        end if;

                    when CHECK_BLOCK =>
                        if bcnt = BLK_BYTES and crc_ok = '1' and idx_ok = '1' then
                            r_blk_next <= '1';
                            if last_blk = '1' then
                                st <= DONE;
                            else
                                st <= WAIT_BLOCK;
                            end if;
                        else
                            st <= ERR_ST;
                        end if;
                end case;
            end if;
        end if;
    end process;

    clr       <= r_clr;
    blk_rst   <= r_blk_rst;
    blk_next  <= r_blk_next;
    hdr_valid <= r_hdr_valid;

    -- salidas de Moore
    hdr_mode <= '1' when st = RX_HEADER else '0';
    wr_allow <= '1' when st = RX_BLOCK else '0';
    ready    <= '1' when st = IDLE or st = WAIT_BLOCK or st = DONE or st = ERR_ST else '0';
    err      <= '1' when st = ERR_ST else '0';

    with st select estado <=
        "00" when IDLE,
        "10" when DONE,
        "11" when ERR_ST,
        "01" when others;

end rtl;
