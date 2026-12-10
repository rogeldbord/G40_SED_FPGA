library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

-- Constantes, escena de prueba y MODELO DE REFERENCIA del procesado (fase 3).
-- Lo usan el framebuffer (para inicializarse), el pipeline (constantes) y los
-- testbenches (para calcular el resultado esperado).
--
-- Formato de pixel en memoria: 24 bits, R(23:16) G(15:8) B(7:0)  (8 bits por canal)
package fb_pkg is
    constant IMG_W      : integer := 320;
    constant IMG_H      : integer := 240;
    constant DEPTH      : integer := IMG_W * IMG_H;   -- 76800 pixeles
    constant PIXEL_BITS : integer := 24;
    constant ADDR_BITS  : integer := 17;              -- 2^17 = 131072 >= 76800

    -- Color de la base de la pelicula (la "mascara naranja") que se mide en el escaner
    constant BASE_R : integer := 235;
    constant BASE_G : integer := 150;
    constant BASE_B : integer := 85;

    -- Ganancias en punto fijo U4.8:  GAIN = round(256 * 255 / BASE)
    constant GAIN_R : integer := 278;
    constant GAIN_G : integer := 435;
    constant GAIN_B : integer := 768;

    -- Latencia del pixel_pipeline en ciclos de clk (5 de la fase 3 + 2 de la etapa de niveles)
    constant PIPE_LAT : integer := 7;

    -- Niveles por defecto (identidad): lo = 0, K = 256
    constant LVL_LO_DEF : integer := 0;
    constant LVL_K_DEF  : integer := 256;

    subtype pix24_t is STD_LOGIC_VECTOR(23 downto 0);
    subtype pix12_t is STD_LOGIC_VECTOR(11 downto 0);
    type int3_t  is array (0 to 2) of integer;
    type bayer_t is array (0 to 3, 0 to 3) of integer;

    -- Matriz de Bayer 4x4 (fila = y mod 4, columna = x mod 4)
    constant BAYER_M : bayer_t := ((0,  8,  2, 10),
                                   (12, 4, 14,  6),
                                   (3, 11,  1,  9),
                                   (15, 7, 13,  5));

    function rgb(r, g, b : integer) return pix24_t;

    -- Escena en POSITIVO (como deberia verse la foto final), x: 0..319, y: 0..239
    --   borde de 1 pixel blanco
    --   y   1..99  : 8 barras de color de 40 px (blanco, amarillo, cian, verde, magenta, rojo, azul, negro)
    --   y 100..159 : rampa de grises suave (0..255)
    --   y 160..239 : tablero 8x8 con grises 200 / 55
    function scene_pos(x, y : integer) return pix24_t;

    -- Escena en NEGATIVO sintetico: lo que "veria" el escaner (invertido y con tinte naranja)
    --   n = BASE * (255 - p) / 255   en cada canal
    function scene_neg(x, y : integer) return pix24_t;

    function bayer(xl, yl : integer) return integer;

    -- t = min(255, (n * gain + 128) / 256)
    function gain_apply(n, gain : integer) return integer;

    -- Resultado esperado del pipeline (RGB444) para un pixel de entrada n
    --   bypass: salta ganancia, inversion, blanco y negro y brillo
    --   bw    : pasa a grises Y = (77R + 150G + 29B) / 256
    --   dith  : dithering Bayer con (xl, yl) = (x mod 4, y mod 4) de PANTALLA
    --   bright: 0..7 (suma 8*bright con saturacion)
    function model_out(n : pix24_t; bypass, bw, dith : boolean;
                       bright, xl, yl, gr, gg, gb : integer) return pix12_t;

    -- Fase 6. Reciproco que usan la ROM de hdr_params y los modelos:
    --   recip(d) = round(65280 / d) = round(255 * 256 / d),  recip(0) = 65535
    function recip(d : integer) return integer;
    -- Ganancia U4.8 (12 bits) a partir del color base: min(4095, recip(base))
    function gain_from_base(base : integer) return integer;
    -- Etapa de niveles: p' = min(255, (max(p - lo, 0) * K + 128) / 256)
    function levels_apply(p, lo, k : integer) return integer;

    -- Modelo con la etapa de niveles (va despues de la inversion y antes del B/N)
    function model_out(n : pix24_t; bypass, bw, dith : boolean;
                       bright, xl, yl, gr, gg, gb, lo, k : integer) return pix12_t;
end package fb_pkg;

package body fb_pkg is

    function rgb(r, g, b : integer) return pix24_t is
    begin
        return STD_LOGIC_VECTOR(to_unsigned(r, 8)) &
               STD_LOGIC_VECTOR(to_unsigned(g, 8)) &
               STD_LOGIC_VECTOR(to_unsigned(b, 8));
    end function;

    function scene_pos(x, y : integer) return pix24_t is
        variable v : integer;
    begin
        if x = 0 or x = IMG_W-1 or y = 0 or y = IMG_H-1 then
            return rgb(255, 255, 255);
        elsif y < 100 then
            case x / 40 is
                when 0      => return rgb(255, 255, 255);   -- blanco
                when 1      => return rgb(255, 255,   0);   -- amarillo
                when 2      => return rgb(  0, 255, 255);   -- cian
                when 3      => return rgb(  0, 255,   0);   -- verde
                when 4      => return rgb(255,   0, 255);   -- magenta
                when 5      => return rgb(255,   0,   0);   -- rojo
                when 6      => return rgb(  0,   0, 255);   -- azul
                when others => return rgb(  0,   0,   0);   -- negro
            end case;
        elsif y < 160 then
            v := (x * 255 + 159) / 319;
            return rgb(v, v, v);
        else
            if ((x / 8) + ((y - 160) / 8)) mod 2 = 0 then
                return rgb(200, 200, 200);
            else
                return rgb(55, 55, 55);
            end if;
        end if;
    end function;

    function scene_neg(x, y : integer) return pix24_t is
        variable p : pix24_t;
        variable r, g, b : integer;
    begin
        p := scene_pos(x, y);
        r := (BASE_R * (255 - to_integer(unsigned(p(23 downto 16)))) + 127) / 255;
        g := (BASE_G * (255 - to_integer(unsigned(p(15 downto 8))))  + 127) / 255;
        b := (BASE_B * (255 - to_integer(unsigned(p(7 downto 0))))   + 127) / 255;
        return rgb(r, g, b);
    end function;

    function bayer(xl, yl : integer) return integer is
    begin
        return BAYER_M(yl, xl);
    end function;

    function gain_apply(n, gain : integer) return integer is
        variable v : integer;
    begin
        v := (n * gain + 128) / 256;
        if v > 255 then
            v := 255;
        end if;
        return v;
    end function;

    function recip(d : integer) return integer is
    begin
        if d <= 0 then
            return 65535;
        elsif (65280 + d / 2) / d > 65535 then
            return 65535;
        else
            return (65280 + d / 2) / d;
        end if;
    end function;

    function gain_from_base(base : integer) return integer is
    begin
        if recip(base) > 4095 then
            return 4095;
        else
            return recip(base);
        end if;
    end function;

    function levels_apply(p, lo, k : integer) return integer is
        variable d, v : integer;
    begin
        d := p - lo;
        if d < 0 then
            d := 0;
        end if;
        v := (d * k + 128) / 256;
        if v > 255 then
            v := 255;
        end if;
        return v;
    end function;

    function model_out(n : pix24_t; bypass, bw, dith : boolean;
                       bright, xl, yl, gr, gg, gb : integer) return pix12_t is
    begin
        return model_out(n, bypass, bw, dith, bright, xl, yl, gr, gg, gb, LVL_LO_DEF, LVL_K_DEF);
    end function;

    function model_out(n : pix24_t; bypass, bw, dith : boolean;
                       bright, xl, yl, gr, gg, gb, lo, k : integer) return pix12_t is
        variable nc, g, p : int3_t;
        variable y, thr, q0, q1, q2 : integer;
        variable o : pix12_t;

        function quant(pv, th : integer; d : boolean) return integer is
            variable q : integer;
        begin
            if d then
                q := (pv + th) / 16;
            else
                q := pv / 16;
            end if;
            if q > 15 then
                q := 15;
            end if;
            return q;
        end function;
    begin
        nc(0) := to_integer(unsigned(n(23 downto 16)));
        nc(1) := to_integer(unsigned(n(15 downto 8)));
        nc(2) := to_integer(unsigned(n(7 downto 0)));
        g(0) := gr;  g(1) := gg;  g(2) := gb;

        for i in 0 to 2 loop
            if bypass then
                p(i) := nc(i);
            else
                p(i) := levels_apply(255 - gain_apply(nc(i), g(i)), lo, k);
            end if;
        end loop;

        if bw and not bypass then
            y := (77 * p(0) + 150 * p(1) + 29 * p(2)) / 256;
            p(0) := y;  p(1) := y;  p(2) := y;
        end if;

        if not bypass then
            for i in 0 to 2 loop
                p(i) := p(i) + 8 * bright;
                if p(i) > 255 then
                    p(i) := 255;
                end if;
            end loop;
        end if;

        thr := bayer(xl, yl);
        q0 := quant(p(0), thr, dith);
        q1 := quant(p(1), thr, dith);
        q2 := quant(p(2), thr, dith);
        o := STD_LOGIC_VECTOR(to_unsigned(q0, 4)) &
             STD_LOGIC_VECTOR(to_unsigned(q1, 4)) &
             STD_LOGIC_VECTOR(to_unsigned(q2, 4));
        return o;
    end function;

end package body fb_pkg;