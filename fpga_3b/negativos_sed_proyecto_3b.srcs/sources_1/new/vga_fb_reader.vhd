library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use work.fb_pkg.ALL;

-- Genera la direccion de lectura del framebuffer (320x240) a partir de la
-- posicion VGA (640x480): cada pixel de la imagen se repite en 2 columnas y 2 lineas.
--
-- Ya NO saca color: el dato del framebuffer va directo al pixel_pipeline.
-- La BRAM tarda 1 ciclo de clk en responder, asi que hs, vs, act y las
-- coordenadas de pantalla (x mod 4, y mod 4) se retrasan 1 ciclo de clk
-- para llegar alineados con el pixel que sale de la BRAM.
entity vga_fb_reader is
    Port (
        clk       : in  STD_LOGIC;
        -- desde vga_timing
        hs_in     : in  STD_LOGIC;
        vs_in     : in  STD_LOGIC;
        active_in : in  STD_LOGIC;
        x         : in  unsigned(9 downto 0);
        y         : in  unsigned(9 downto 0);
        -- hacia el framebuffer
        rd_addr   : out unsigned(ADDR_BITS-1 downto 0);
        -- hacia el pixel_pipeline (alineados con el dato de la BRAM)
        hs        : out STD_LOGIC;
        vs        : out STD_LOGIC;
        act       : out STD_LOGIC;
        xl        : out unsigned(1 downto 0);
        yl        : out unsigned(1 downto 0)
    );
end vga_fb_reader;

architecture Behavioral of vga_fb_reader is
begin

    -- Direccion = (y/2) * 320 + (x/2)   (dividir entre 2 = descartar el bit 0)
    process(active_in, x, y)
        variable a : integer;
    begin
        if active_in = '1' then
            a := to_integer(y(9 downto 1)) * IMG_W + to_integer(x(9 downto 1));
        else
            a := 0;
        end if;
        rd_addr <= to_unsigned(a, ADDR_BITS);
    end process;

    -- Retraso de 1 ciclo para alinear con el dato de la BRAM
    process(clk)
    begin
        if rising_edge(clk) then
            hs  <= hs_in;
            vs  <= vs_in;
            act <= active_in;
            xl  <= x(1 downto 0);
            yl  <= y(1 downto 0);
        end if;
    end process;

end Behavioral;