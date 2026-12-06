library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use work.fb_pkg.ALL;

-- Lee el framebuffer (320x240) y lo saca por VGA a 640x480 con escalado x2:
-- cada pixel de la imagen se repite en 2 columnas y 2 lineas.
--
-- La BRAM tarda 1 ciclo de clk en responder, asi que hs, vs y "active" se
-- retrasan 1 ciclo de clk para que lleguen alineados con el color.
-- Fuera de la zona visible la salida es negra.
-- Formato de pixel: RGB444 -> R(11:8) G(7:4) B(3:0)
entity vga_fb_reader is
    Port (
        clk       : in  STD_LOGIC;
        -- desde vga_timing
        hs_in     : in  STD_LOGIC;
        vs_in     : in  STD_LOGIC;
        active_in : in  STD_LOGIC;
        x         : in  unsigned(9 downto 0);
        y         : in  unsigned(9 downto 0);
        -- hacia / desde el framebuffer
        rd_addr   : out unsigned(ADDR_BITS-1 downto 0);
        rd_data   : in  STD_LOGIC_VECTOR(PIXEL_BITS-1 downto 0);
        -- salida VGA
        hs        : out STD_LOGIC;
        vs        : out STD_LOGIC;
        r         : out STD_LOGIC_VECTOR(3 downto 0);
        g         : out STD_LOGIC_VECTOR(3 downto 0);
        b         : out STD_LOGIC_VECTOR(3 downto 0)
    );
end vga_fb_reader;

architecture Behavioral of vga_fb_reader is
    signal act_d : STD_LOGIC := '0';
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

    -- Retraso de 1 ciclo para alinear los sincronismos con el dato de la BRAM
    process(clk)
    begin
        if rising_edge(clk) then
            hs    <= hs_in;
            vs    <= vs_in;
            act_d <= active_in;
        end if;
    end process;

    r <= rd_data(11 downto 8) when act_d = '1' else (others => '0');
    g <= rd_data(7 downto 4)  when act_d = '1' else (others => '0');
    b <= rd_data(3 downto 0)  when act_d = '1' else (others => '0');

end Behavioral;