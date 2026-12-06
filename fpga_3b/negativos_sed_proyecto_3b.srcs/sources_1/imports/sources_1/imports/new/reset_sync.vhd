library IEEE;
use IEEE.STD_LOGIC_1164.ALL;

-- Reset asincrono al activarse, sincrono al liberarse.
-- Entrada: boton activo en bajo (CPU RESET de la Nexys 4 DDR).
-- Salida : rst activo en alto, sincronizado con clk.
entity reset_sync is
    Port (
        clk       : in  STD_LOGIC;
        btn_rst_n : in  STD_LOGIC;
        rst       : out STD_LOGIC
    );
end reset_sync;

architecture Behavioral of reset_sync is
    signal ff : STD_LOGIC_VECTOR(1 downto 0) := "11";
begin
    process(clk, btn_rst_n)
    begin
        if btn_rst_n = '0' then
            ff <= "11";
        elsif rising_edge(clk) then
            ff <= ff(0) & '0';
        end if;
    end process;

    rst <= ff(1);
end Behavioral;