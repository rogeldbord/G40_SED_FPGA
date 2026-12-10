library IEEE;
use IEEE.STD_LOGIC_1164.ALL;

-- Autoverificable: con generics pequenos, led(0) debe parpadear
-- y led(1) debe indicar el reset mientras el boton esta pulsado.
-- Los switches se dejan a 0 (procesado normal, sin dithering).
entity tb_top is
end tb_top;

architecture sim of tb_top is
    constant T : time := 10 ns;
    signal clk       : STD_LOGIC := '0';
    signal btn_rst_n : STD_LOGIC := '0';
    signal sw        : STD_LOGIC_VECTOR(5 downto 0) := (others => '0');
    signal led       : STD_LOGIC_VECTOR(5 downto 0);
    signal done      : boolean := false;
    signal cambios   : integer := 0;
begin

    dut: entity work.top
        generic map (DIV => 4, BLINK_BITS => 3)
        port map (clk => clk, 
                  btn_rst_n => btn_rst_n, 
                  sw => sw, 
                  led => led,
                  spi_cs_n => '1', spi_sck => '0', spi_mosi => '0',
                  spi_ready => open, spi_err => open);

    clk <= not clk after T/2 when not done;

    -- Cuenta los cambios del LED de parpadeo
    contador: process(led(0))
    begin
        if led(0)'event and now > 10*T then
            cambios <= cambios + 1;
        end if;
    end process;

    principal: process
    begin
        -- Reset pulsado: led(1) debe estar a 1
        wait for 5*T;
        assert led(1) = '1' report "led(1) deberia indicar reset activo" severity failure;

        -- Se suelta el reset
        btn_rst_n <= '1';
        wait for 4*T;
        assert led(1) = '0' report "led(1) deberia apagarse al liberar el reset" severity failure;

        -- BLINK_BITS=3 y DIV=4 -> led(0) cambia cada 4*4*T = 160 ns; en 2 us hay unos 12 cambios
        wait for 2 us;
        assert cambios >= 8
            report "led(0) no parpadea: solo " & integer'image(cambios) & " cambios"
            severity failure;

        report "tb_top: OK (" & integer'image(cambios) & " cambios en led(0))";
        done <= true;
        wait;
    end process;

end sim;