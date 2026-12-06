library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

-- Parpadeo de un LED a partir del pulso de enable.
-- Con en a 25 MHz y BITS=24 el LED cambia cada 2^23 / 25e6 = 0,34 s.
entity led_blink is
    Generic (
        BITS : positive := 24
    );
    Port (
        clk : in  STD_LOGIC;
        rst : in  STD_LOGIC;
        en  : in  STD_LOGIC;
        led : out STD_LOGIC
    );
end led_blink;

architecture Behavioral of led_blink is
    signal cnt : unsigned(BITS-1 downto 0) := (others => '0');
begin
    process(clk)
    begin
        if rising_edge(clk) then
            if rst = '1' then
                cnt <= (others => '0');
            elsif en = '1' then
                cnt <= cnt + 1;
            end if;
        end if;
    end process;

    led <= cnt(BITS-1);
end Behavioral;