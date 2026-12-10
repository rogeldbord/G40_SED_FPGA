library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use work.crc16_pkg.ALL;

-- Autoverificable: el top completo visto desde los pines (como lo vera la STM32).
-- Comprueba el cableado de las fases 4, 5 y 6 en top.vhd y el XDC:
--   1) tras el reset: ready = 1, err = 0, LED de estado = ESPERA, led(2) apagado
--   2) cabecera buena por los pines SPI -> RECIBIR, ready = 1 y led(2) encendido
--      (hdr_params ha cargado los parametros)
--   3) un bloque bueno (indice 0)        -> sigue en RECIBIR, ready vuelve a 1
--   4) un bloque con CRC mal             -> err = 1, led(3) encendido, estado ERROR
--   5) reset                             -> todo vuelve al principio
entity tb_top_spi is
end tb_top_spi;

architecture sim of tb_top_spi is
    constant T    : time := 10 ns;
    constant HALF : time := 50 ns;

    signal clk       : STD_LOGIC := '0';
    signal btn_rst_n : STD_LOGIC := '0';
    signal sw        : STD_LOGIC_VECTOR(5 downto 0) := (others => '0');
    signal led       : STD_LOGIC_VECTOR(5 downto 0);
    signal cs_n      : STD_LOGIC := '1';
    signal sck       : STD_LOGIC := '0';
    signal mosi      : STD_LOGIC := '0';
    signal ready     : STD_LOGIC;
    signal err       : STD_LOGIC;
    signal done      : boolean := false;

    type bytes_t is array (natural range <>) of STD_LOGIC_VECTOR(7 downto 0);
    constant HDR : bytes_t(0 to 15) :=
        (x"A5", x"5A", x"01", x"01", x"01", x"40", x"00", x"F0",
         x"97", x"48", x"25", x"00", x"00", x"FF", x"6C", x"84");
begin

    dut: entity work.top
        generic map (DIV => 4, BLINK_BITS => 3, USE_IMG => false, TIMEOUT => 50_000)
        port map (clk => clk, btn_rst_n => btn_rst_n, sw => sw, led => led,
                  vga_r => open, vga_g => open, vga_b => open, vga_hs => open, vga_vs => open,
                  spi_cs_n => cs_n, spi_sck => sck, spi_mosi => mosi,
                  spi_ready => ready, spi_err => err);

    clk <= not clk after T/2 when not done;

    principal: process
        procedure spi_frame(b : bytes_t) is
        begin
            cs_n <= '0';
            wait for HALF;
            for k in b'range loop
                for i in 7 downto 0 loop
                    mosi <= b(k)(i);
                    wait for HALF;
                    sck <= '1';
                    wait for HALF;
                    sck <= '0';
                end loop;
            end loop;
            wait for HALF;
            cs_n <= '1';
            wait for 20 * T;
        end procedure;

        function block0(bad : boolean) return bytes_t is
            variable b : bytes_t(0 to 483);
            variable c : STD_LOGIC_VECTOR(15 downto 0) := CRC_INIT;
        begin
            b(0) := x"00";
            b(1) := x"00";
            for i in 2 to 481 loop
                b(i) := STD_LOGIC_VECTOR(to_unsigned(i mod 256, 8));
            end loop;
            for i in 0 to 481 loop
                c := crc16_byte(c, b(i));
            end loop;
            if bad then
                c := not c;
            end if;
            b(482) := c(15 downto 8);
            b(483) := c(7 downto 0);
            return b;
        end function;

        procedure check(cond : boolean; msg : string) is
        begin
            assert cond report "FALLO: " & msg severity failure;
        end procedure;
    begin
        wait for 10 * T;
        btn_rst_n <= '1';
        wait for 20 * T;

        check(ready = '1' and err = '0' and led(5 downto 4) = "00" and led(2) = '0',
              "tras el reset: ESPERA, ready = 1, sin cabecera");
        report "tb_top_spi: caso 1 OK (ESPERA)";

        spi_frame(HDR);
        check(ready = '1' and err = '0' and led(5 downto 4) = "01", "cabecera: RECIBIR y ready = 1");
        check(led(2) = '1', "cabecera: led(2) debe encenderse (hdr_params cargado)");
        report "tb_top_spi: caso 2 OK (cabecera por los pines, parametros cargados)";

        spi_frame(block0(false));
        check(ready = '1' and err = '0' and led(5 downto 4) = "01", "bloque 0: sigue en RECIBIR");
        report "tb_top_spi: caso 3 OK (bloque bueno)";

        spi_frame(block0(true));
        check(err = '1' and led(3) = '1' and led(5 downto 4) = "11", "bloque con CRC mal: ERROR");
        report "tb_top_spi: caso 4 OK (err y led(3))";

        btn_rst_n <= '0';
        wait for 10 * T;
        btn_rst_n <= '1';
        wait for 20 * T;
        check(ready = '1' and err = '0' and led(5 downto 4) = "00" and led(2) = '0', "tras el reset");
        report "tb_top_spi: OK";
        done <= true;
        wait;
    end process;

end sim;
