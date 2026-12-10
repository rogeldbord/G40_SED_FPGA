library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

-- SPI esclavo modo 0 (CPOL=0, CPHA=0), MSB primero, solo recepcion.
-- Un unico reloj (clk de 100 MHz): SCK, MOSI y CS_n entran por un sincronizador
-- de 2 flip-flops y se detectan flancos con el reloj rapido.
-- Requisito: clk al menos 4-5 veces mas rapido que SCK.
-- ready y err no van aqui: los genera rx_fsm.
entity spi_slave is
    Port (
        clk        : in  STD_LOGIC;
        rst        : in  STD_LOGIC;
        sck        : in  STD_LOGIC;
        mosi       : in  STD_LOGIC;
        cs_n       : in  STD_LOGIC;
        byte_data  : out STD_LOGIC_VECTOR(7 downto 0);
        byte_valid : out STD_LOGIC;   -- pulso de 1 ciclo al completar 8 bits
        sck_rise   : out STD_LOGIC;   -- pulso en cada flanco de subida de SCK
        cs_start   : out STD_LOGIC;   -- pulso cuando CS_n baja
        cs_end     : out STD_LOGIC    -- pulso cuando CS_n sube
    );
end spi_slave;

architecture Behavioral of spi_slave is
    -- bit 0: primer FF, bit 1: sincronizado, bit 2: valor anterior
    signal sck_s  : STD_LOGIC_VECTOR(2 downto 0) := "000";
    signal mosi_s : STD_LOGIC_VECTOR(2 downto 0) := "000";
    signal cs_s   : STD_LOGIC_VECTOR(2 downto 0) := "111";

    signal shift  : STD_LOGIC_VECTOR(6 downto 0) := (others => '0');
    signal bitcnt : integer range 0 to 7 := 0;

    signal rise_i : STD_LOGIC;
begin

    rise_i <= sck_s(1) and not sck_s(2);

    process(clk)
    begin
        if rising_edge(clk) then
            -- sincronizadores
            sck_s  <= sck_s(1 downto 0)  & sck;
            mosi_s <= mosi_s(1 downto 0) & mosi;
            cs_s   <= cs_s(1 downto 0)   & cs_n;

            -- pulsos por defecto
            byte_valid <= '0';
            sck_rise   <= '0';
            cs_start   <= '0';
            cs_end     <= '0';

            if rst = '1' then
                bitcnt <= 0;
                shift  <= (others => '0');
            else
                if cs_s(2) = '1' and cs_s(1) = '0' then
                    cs_start <= '1';
                end if;
                if cs_s(2) = '0' and cs_s(1) = '1' then
                    cs_end <= '1';
                end if;

                if cs_s(1) = '1' then
                    -- CS_n alto: se descarta cualquier byte a medias
                    bitcnt <= 0;
                elsif rise_i = '1' then
                    sck_rise <= '1';
                    if bitcnt = 7 then
                        byte_data  <= shift & mosi_s(1);
                        byte_valid <= '1';
                        bitcnt     <= 0;
                    else
                        shift  <= shift(5 downto 0) & mosi_s(1);
                        bitcnt <= bitcnt + 1;
                    end if;
                end if;
            end if;
        end if;
    end process;

end Behavioral;