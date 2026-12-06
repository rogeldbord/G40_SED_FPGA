library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

-- Patron de prueba: 8 barras verticales de 80 pixeles cada una.
-- Blanco, amarillo, cian, verde, magenta, rojo, azul y negro.
-- Fuera de la zona visible la salida es negra (obligatorio en VGA).
entity vga_bars is
    Port (
        active : in  STD_LOGIC;
        x      : in  unsigned(9 downto 0);
        r      : out STD_LOGIC_VECTOR(3 downto 0);
        g      : out STD_LOGIC_VECTOR(3 downto 0);
        b      : out STD_LOGIC_VECTOR(3 downto 0)
    );
end vga_bars;

architecture Behavioral of vga_bars is
begin

    process(active, x)
        variable rgb : STD_LOGIC_VECTOR(11 downto 0);  -- R(11:8) G(7:4) B(3:0)
    begin
        if active = '0' then
            rgb := x"000";
        elsif x < 80 then
            rgb := x"FFF";   -- blanco
        elsif x < 160 then
            rgb := x"FF0";   -- amarillo
        elsif x < 240 then
            rgb := x"0FF";   -- cian
        elsif x < 320 then
            rgb := x"0F0";   -- verde
        elsif x < 400 then
            rgb := x"F0F";   -- magenta
        elsif x < 480 then
            rgb := x"F00";   -- rojo
        elsif x < 560 then
            rgb := x"00F";   -- azul
        else
            rgb := x"000";   -- negro
        end if;

        r <= rgb(11 downto 8);
        g <= rgb(7 downto 4);
        b <= rgb(3 downto 0);
    end process;

end Behavioral;