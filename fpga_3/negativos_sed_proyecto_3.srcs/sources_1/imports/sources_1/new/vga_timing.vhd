library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

-- Generador de sincronismos VGA 640x480 @ 60 Hz.
-- Se avanza un pixel por cada pulso de "en" (25 MHz con clk de 100 MHz).
-- Todas las salidas estan registradas y alineadas entre si.
--
--  Horizontal (pixeles): 640 activos + 16 front porch + 96 sync + 48 back porch = 800
--  Vertical   (lineas) : 480 activas  + 10 front porch +  2 sync + 33 back porch = 525
--  HSYNC y VSYNC son activos en bajo.
entity vga_timing is
    Port (
        clk    : in  STD_LOGIC;
        rst    : in  STD_LOGIC;
        en     : in  STD_LOGIC;
        hs     : out STD_LOGIC;
        vs     : out STD_LOGIC;
        active : out STD_LOGIC;              -- '1' dentro de la zona visible
        x      : out unsigned(9 downto 0);   -- columna (0..799)
        y      : out unsigned(9 downto 0)    -- linea   (0..524)
    );
end vga_timing;

architecture Behavioral of vga_timing is

    constant H_ACTIVE : integer := 640;
    constant H_FP     : integer := 16;
    constant H_SYNC   : integer := 96;
    constant H_BP     : integer := 48;
    constant H_TOTAL  : integer := H_ACTIVE + H_FP + H_SYNC + H_BP;  -- 800

    constant V_ACTIVE : integer := 480;
    constant V_FP     : integer := 10;
    constant V_SYNC   : integer := 2;
    constant V_BP     : integer := 33;
    constant V_TOTAL  : integer := V_ACTIVE + V_FP + V_SYNC + V_BP;  -- 525

    signal h_cnt : integer range 0 to H_TOTAL-1 := 0;
    signal v_cnt : integer range 0 to V_TOTAL-1 := 0;

begin

    process(clk)
    begin
        if rising_edge(clk) then
            if rst = '1' then
                h_cnt  <= 0;
                v_cnt  <= 0;
                hs     <= '1';
                vs     <= '1';
                active <= '0';
                x      <= (others => '0');
                y      <= (others => '0');

            elsif en = '1' then
                -- Salidas registradas a partir de los contadores actuales
                if h_cnt >= H_ACTIVE + H_FP and h_cnt < H_ACTIVE + H_FP + H_SYNC then
                    hs <= '0';
                else
                    hs <= '1';
                end if;

                if v_cnt >= V_ACTIVE + V_FP and v_cnt < V_ACTIVE + V_FP + V_SYNC then
                    vs <= '0';
                else
                    vs <= '1';
                end if;

                if h_cnt < H_ACTIVE and v_cnt < V_ACTIVE then
                    active <= '1';
                else
                    active <= '0';
                end if;

                x <= to_unsigned(h_cnt, 10);
                y <= to_unsigned(v_cnt, 10);

                -- Avance de los contadores
                if h_cnt = H_TOTAL-1 then
                    h_cnt <= 0;
                    if v_cnt = V_TOTAL-1 then
                        v_cnt <= 0;
                    else
                        v_cnt <= v_cnt + 1;
                    end if;
                else
                    h_cnt <= h_cnt + 1;
                end if;
            end if;
        end if;
    end process;

end Behavioral;