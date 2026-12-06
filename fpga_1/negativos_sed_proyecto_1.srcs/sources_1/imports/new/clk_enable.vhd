library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

-- Genera un pulso de 1 ciclo de clk cada DIV ciclos (DIV=4 -> 25 MHz con clk de 100 MHz).
-- No crea un reloj nuevo: todo el diseno sigue con un unico clk.
entity clk_enable is
    Generic (
        DIV : positive := 4
    );
    Port (
        clk : in  STD_LOGIC;
        rst : in  STD_LOGIC;
        en  : out STD_LOGIC
    );
end clk_enable;

architecture Behavioral of clk_enable is
    signal cnt : integer range 0 to DIV-1 := 0;
begin
    process(clk)
    begin
        if rising_edge(clk) then
            if rst = '1' then
                cnt <= 0;
                en  <= '0';
            elsif cnt = DIV-1 then
                cnt <= 0;
                en  <= '1';
            else
                cnt <= cnt + 1;
                en  <= '0';
            end if;
        end if;
    end process;
end Behavioral;