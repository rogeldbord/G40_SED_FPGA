library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

-- Constantes del framebuffer y patron de prueba compartidos por
-- el framebuffer, el lector VGA y los testbenches.
package fb_pkg is
    constant IMG_W      : integer := 320;
    constant IMG_H      : integer := 240;
    constant DEPTH      : integer := IMG_W * IMG_H;   -- 76800 pixeles
    constant PIXEL_BITS : integer := 12;              -- RGB444: R(11:8) G(7:4) B(3:0)
    constant ADDR_BITS  : integer := 17;              -- 2^17 = 131072 >= 76800

    -- Patron de prueba (x: 0..319, y: 0..239):
    --   borde de 1 pixel blanco alrededor de toda la imagen
    --   y   1..119 : 8 barras de color de 40 pixeles (blanco, amarillo, cian, verde,
    --                magenta, rojo, azul, negro)
    --   y 120..179 : rampa de grises de 16 niveles
    --   y 180..239 : tablero de ajedrez de 8x8 pixeles
    function pixel_pattern(x, y : integer) return STD_LOGIC_VECTOR;
end package fb_pkg;

package body fb_pkg is

    function pixel_pattern(x, y : integer) return STD_LOGIC_VECTOR is
        variable v   : STD_LOGIC_VECTOR(11 downto 0);
        variable lvl : unsigned(3 downto 0);
    begin
        if x = 0 or x = IMG_W-1 or y = 0 or y = IMG_H-1 then
            v := x"FFF";
        elsif y < 120 then
            case x / 40 is
                when 0      => v := x"FFF";   -- blanco
                when 1      => v := x"FF0";   -- amarillo
                when 2      => v := x"0FF";   -- cian
                when 3      => v := x"0F0";   -- verde
                when 4      => v := x"F0F";   -- magenta
                when 5      => v := x"F00";   -- rojo
                when 6      => v := x"00F";   -- azul
                when others => v := x"000";   -- negro
            end case;
        elsif y < 180 then
            lvl := to_unsigned(x / 20, 4);
            v   := STD_LOGIC_VECTOR(lvl & lvl & lvl);
        else
            if ((x / 8) + ((y - 180) / 8)) mod 2 = 0 then
                v := x"FFF";
            else
                v := x"000";
            end if;
        end if;
        return v;
    end function;

end package body fb_pkg;