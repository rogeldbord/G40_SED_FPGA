library IEEE;
use IEEE.STD_LOGIC_1164.ALL;

-- Autoverificable. El testbench hace de STM32 (maestro SPI modo 0, SCK a 5 MHz).
-- Casos:
--   1) una transaccion con 4 bytes: A5 3C FF 00
--   2) transaccion cortada a mitad de byte (4 bits y CS_n sube): no debe salir byte
--   3) nueva transaccion con 5A: el contador de bits debe haberse reiniciado
-- Tambien cuenta los pulsos cs_start y cs_end (esperado: 3 y 3).
entity tb_spi_slave is
end tb_spi_slave;

architecture sim of tb_spi_slave is
    constant T     : time := 10 ns;     -- clk 100 MHz
    constant HALF  : time := 100 ns;    -- medio periodo de SCK (5 MHz)

    signal clk  : STD_LOGIC := '0';
    signal rst  : STD_LOGIC := '1';
    signal sck  : STD_LOGIC := '0';
    signal mosi : STD_LOGIC := '0';
    signal cs_n : STD_LOGIC := '1';

    signal byte_data  : STD_LOGIC_VECTOR(7 downto 0);
    signal byte_valid : STD_LOGIC;
    signal sck_rise   : STD_LOGIC;
    signal cs_start   : STD_LOGIC;
    signal cs_end     : STD_LOGIC;

    type byte_arr is array (0 to 15) of STD_LOGIC_VECTOR(7 downto 0);
    signal rx      : byte_arr := (others => (others => '0'));
    signal n_rx    : integer := 0;
    signal n_start : integer := 0;
    signal n_end   : integer := 0;
    signal done    : boolean := false;
begin

    dut: entity work.spi_slave
        port map (clk => clk, rst => rst, sck => sck, mosi => mosi, cs_n => cs_n,
                  byte_data => byte_data, byte_valid => byte_valid,
                  sck_rise => sck_rise, cs_start => cs_start, cs_end => cs_end);

    clk <= not clk after T/2 when not done;

    -- Monitor: guarda cada byte recibido y cuenta los pulsos
    monitor: process(clk)
    begin
        if rising_edge(clk) then
            if byte_valid = '1' then
                rx(n_rx) <= byte_data;
                n_rx     <= n_rx + 1;
            end if;
            if cs_start = '1' then n_start <= n_start + 1; end if;
            if cs_end   = '1' then n_end   <= n_end + 1;   end if;
        end if;
    end process;

    estimulo: process

        -- Envia los n bits altos de b, MSB primero (SCK en reposo a 0)
        procedure spi_bits(b : STD_LOGIC_VECTOR(7 downto 0); n : integer) is
        begin
            for i in 7 downto 8 - n loop
                mosi <= b(i);
                wait for HALF;
                sck  <= '1';
                wait for HALF;
                sck  <= '0';
            end loop;
        end procedure;

        procedure spi_byte(b : STD_LOGIC_VECTOR(7 downto 0)) is
        begin
            spi_bits(b, 8);
        end procedure;

    begin
        wait for 5*T;
        rst <= '0';
        wait for 10*T;

        -- Caso 1: 4 bytes
        cs_n <= '0';
        wait for 4*T;
        spi_byte(x"A5");
        spi_byte(x"3C");
        spi_byte(x"FF");
        spi_byte(x"00");
        wait for 4*T;
        cs_n <= '1';
        wait for 10*T;

        assert n_rx = 4
            report "Caso 1: se esperaban 4 bytes y llegaron " & integer'image(n_rx)
            severity failure;
        assert rx(0) = x"A5" report "Caso 1: byte 0 incorrecto" severity failure;
        assert rx(1) = x"3C" report "Caso 1: byte 1 incorrecto" severity failure;
        assert rx(2) = x"FF" report "Caso 1: byte 2 incorrecto" severity failure;
        assert rx(3) = x"00" report "Caso 1: byte 3 incorrecto" severity failure;
        report "tb_spi_slave: caso 1 OK (A5 3C FF 00 recibidos)";

        -- Caso 2: transaccion cortada a mitad de byte
        cs_n <= '0';
        wait for 4*T;
        spi_bits(x"F0", 4);
        wait for 4*T;
        cs_n <= '1';
        wait for 10*T;

        assert n_rx = 4
            report "Caso 2: un byte a medias no debe generar byte_valid"
            severity failure;
        report "tb_spi_slave: caso 2 OK (corte de CS_n descarta el byte)";

        -- Caso 3: transaccion nueva, el contador de bits debe estar en 0
        cs_n <= '0';
        wait for 4*T;
        spi_byte(x"5A");
        wait for 4*T;
        cs_n <= '1';
        wait for 10*T;

        assert n_rx = 5
            report "Caso 3: se esperaban 5 bytes en total y hay " & integer'image(n_rx)
            severity failure;
        assert rx(4) = x"5A"
            report "Caso 3: el byte tras el corte no es 5A (contador de bits no reiniciado)"
            severity failure;
        report "tb_spi_slave: caso 3 OK (5A tras el corte)";

        assert n_start = 3
            report "cs_start: esperados 3 pulsos y hubo " & integer'image(n_start)
            severity failure;
        assert n_end = 3
            report "cs_end: esperados 3 pulsos y hubo " & integer'image(n_end)
            severity failure;

        report "tb_spi_slave: OK";
        done <= true;
        wait;
    end process;

end sim;