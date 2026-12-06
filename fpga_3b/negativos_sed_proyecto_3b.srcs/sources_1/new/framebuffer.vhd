library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use work.fb_pkg.ALL;
use work.img_pkg.ALL;

-- Framebuffer de 320x240 pixeles (24 bits por pixel) en BRAM de doble puerto.
--   Puerto de escritura: lo usara la FSM de recepcion SPI (fase 5).
--   Puerto de lectura  : lo usa el lector VGA. Lectura SINCRONA: el dato
--                        aparece 1 ciclo de clk despues de cambiar rd_addr.
-- Con INIT_PATTERN = true la memoria arranca con una imagen y asi seguira hasta que llegue
-- la primera por SPI:
--   USE_IMG = false : el NEGATIVO sintetico (scene_neg), como en la fase 3
--   USE_IMG = true  : tu foto convertida (IMG_ROM de img_pkg.vhd), fase 3b
entity framebuffer is
    Generic (
        INIT_PATTERN : boolean := true;
        USE_IMG      : boolean := false
    );
    Port (
        clk     : in  STD_LOGIC;
        -- escritura
        wr_en   : in  STD_LOGIC;
        wr_addr : in  unsigned(ADDR_BITS-1 downto 0);
        wr_data : in  STD_LOGIC_VECTOR(PIXEL_BITS-1 downto 0);
        -- lectura
        rd_addr : in  unsigned(ADDR_BITS-1 downto 0);
        rd_data : out STD_LOGIC_VECTOR(PIXEL_BITS-1 downto 0)
    );
end framebuffer;

architecture Behavioral of framebuffer is

    type ram_t is array (0 to DEPTH-1) of STD_LOGIC_VECTOR(PIXEL_BITS-1 downto 0);

    function init_ram(pattern, con_foto : boolean) return ram_t is
        variable m : ram_t := (others => (others => '0'));
    begin
        if pattern then
            for yy in 0 to IMG_H-1 loop
                for xx in 0 to IMG_W-1 loop
                    if con_foto then
                        m(yy * IMG_W + xx) := IMG_ROM(yy * IMG_W + xx);
                    else
                        m(yy * IMG_W + xx) := scene_neg(xx, yy);
                    end if;
                end loop;
            end loop;
        end if;
        return m;
    end function;

    signal ram  : ram_t := init_ram(INIT_PATTERN, USE_IMG);
    signal rd_q : STD_LOGIC_VECTOR(PIXEL_BITS-1 downto 0) := (others => '0');

    attribute ram_style : string;
    attribute ram_style of ram : signal is "block";

    -- Evita encadenar (cascade) bloques BRAM para memorias profundas:
    -- el DRC DXSTAT-2 de Vivado falla con la cascada de esta memoria de 76800 posiciones.
    attribute cascade_height : integer;
    attribute cascade_height of ram : signal is 1;

begin

    process(clk)
    begin
        if rising_edge(clk) then
            if wr_en = '1' then
                ram(to_integer(wr_addr)) <= wr_data;
            end if;
            rd_q <= ram(to_integer(rd_addr));
        end if;
    end process;

    rd_data <= rd_q;

end Behavioral;