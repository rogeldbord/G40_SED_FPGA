library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

-- Autoverificable. Se prueba vga_timing con en='1' (1 pixel por ciclo de clk),
-- asi un frame completo son 800*525 = 420.000 ciclos.
-- Comprueba: ancho y periodo de HSYNC, ancho y periodo de VSYNC
-- y numero de pixeles visibles por frame (640*480 = 307.200).
entity tb_vga_timing is
end tb_vga_timing;

architecture sim of tb_vga_timing is
    constant T : time := 10 ns;
    signal clk    : STD_LOGIC := '0';
    signal rst    : STD_LOGIC := '1';
    signal en     : STD_LOGIC := '1';
    signal hs     : STD_LOGIC;
    signal vs     : STD_LOGIC;
    signal active : STD_LOGIC;
    signal x, y   : unsigned(9 downto 0);
    signal done   : boolean := false;
begin

    dut: entity work.vga_timing
        port map (clk => clk, 
                    rst => rst,
                     en => en,
                     hs => hs, 
                     vs => vs, 
                     active => active, 
                     x => x, 
                     y => y);

    clk <= not clk after T/2 when not done;

    reset_gen: process
    begin
        wait for 3*T;
        rst <= '0';
        wait;
    end process;

    -- HSYNC: 96 pixeles en bajo, periodo 800 pixeles
    check_h: process
        variable t1 : time;
    begin
        wait until falling_edge(hs);
        t1 := now;
        wait until rising_edge(hs);
        assert now - t1 = 96*T
            report "HSYNC: ancho incorrecto (esperado 96 pixeles)" severity failure;
        wait until falling_edge(hs);
        assert now - t1 = 800*T
            report "HSYNC: periodo incorrecto (esperado 800 pixeles)" severity failure;
        report "HSYNC OK: pulso de 96 pixeles, periodo de 800 pixeles";
        wait;
    end process;

    -- VSYNC: 2 lineas (1600 pixeles) en bajo, periodo 525 lineas (420000 pixeles)
    check_v: process
        variable t1 : time;
    begin
        wait until falling_edge(vs);
        t1 := now;
        wait until rising_edge(vs);
        assert now - t1 = 1600*T
            report "VSYNC: ancho incorrecto (esperado 2 lineas)" severity failure;
        wait until falling_edge(vs);
        assert now - t1 = 420000*T
            report "VSYNC: periodo incorrecto (esperado 525 lineas)" severity failure;
        report "VSYNC OK: pulso de 2 lineas, periodo de 525 lineas";
        wait;
    end process;

    -- Pixeles visibles en un frame completo (entre dos flancos de bajada de VSYNC)
    check_active: process(clk)
        variable n      : integer := 0;
        variable prev   : STD_LOGIC := '1';
        variable frames : integer := 0;
    begin
        if rising_edge(clk) then
            if prev = '1' and vs = '0' then
                if frames >= 1 then
                    assert n = 640*480
                        report "Pixeles visibles por frame: " & integer'image(n) &
                               " (esperado 307200)" severity failure;
                    report "ACTIVE OK: 640x480 = 307200 pixeles visibles por frame";
                    report "tb_vga_timing: OK";
                    done <= true;
                end if;
                frames := frames + 1;
                n := 0;
            end if;
            if active = '1' then
                n := n + 1;
            end if;
            prev := vs;
        end if;
    end process;

end sim;