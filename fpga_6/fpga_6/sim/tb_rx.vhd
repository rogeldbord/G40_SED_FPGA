library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use work.fb_pkg.ALL;
use work.crc16_pkg.ALL;

-- Autoverificable (fase 5): spi_slave + rx_fsm + rx_datapath.
-- El testbench hace de STM32 (maestro SPI modo 0, SCK a 10 MHz) y sigue el contrato:
-- espera ready, manda la cabecera, y por cada bloque espera ready, baja CS_n, manda
-- indice + 480 B + CRC16 y sube CS_n.
--
-- Casos:
--   0) CRC16("123456789") = 0x29B1 (el mismo que Python y la STM32)
--   1) imagen completa: 480 bloques; se comprueban las 76 800 escrituras en el framebuffer,
--      el pulso hdr_valid con los bytes de la cabecera, ready/err y el estado MOSTRAR.
--      La cabecera es la que genero negativo_sd.py para la foto de la Kodak.
--   2) cabecera con un byte cambiado (CRC mal)                   -> ERROR
--   3) cabecera con CRC bien pero magic mal                       -> ERROR
--   4) tras un ERROR, una cabecera buena borra err                -> RECIBIR
--   5) bloque con CRC mal                                         -> ERROR
--   6) bloque con indice que no toca (5 en vez de 1)              -> ERROR
--   7) bloque cortado (CS_n sube a los 100 bytes)                 -> ERROR
--   8) la STM32 deja de enviar (watchdog)                         -> ERROR
entity tb_rx is
end tb_rx;

architecture sim of tb_rx is
    constant T       : time := 10 ns;     -- clk 100 MHz
    constant HALF    : time := 50 ns;     -- SCK 10 MHz
    constant TIMEOUT : positive := 20_000; -- 200 us en simulacion

    signal clk  : STD_LOGIC := '0';
    signal rst  : STD_LOGIC := '1';
    signal sck  : STD_LOGIC := '0';
    signal mosi : STD_LOGIC := '0';
    signal cs_n : STD_LOGIC := '1';

    signal byte_data  : STD_LOGIC_VECTOR(7 downto 0);
    signal byte_valid, cs_start, cs_end : STD_LOGIC;
    signal clr, hdr_mode, wr_allow, blk_rst, blk_next, hdr_valid : STD_LOGIC;
    signal bcnt : unsigned(9 downto 0);
    signal crc_ok, fmt_ok, idx_ok, last_blk : STD_LOGIC;
    signal ready, err : STD_LOGIC;
    signal estado : STD_LOGIC_VECTOR(1 downto 0);
    signal h_r, h_g, h_b, h_m, h_lo, h_hi : STD_LOGIC_VECTOR(7 downto 0);
    signal wr_en   : STD_LOGIC;
    signal wr_addr : unsigned(ADDR_BITS-1 downto 0);
    signal wr_data : STD_LOGIC_VECTOR(PIXEL_BITS-1 downto 0);

    -- monitor de escrituras
    signal n_wr      : integer := 0;
    signal n_wr_bad  : integer := 0;
    signal n_hv      : integer := 0;
    signal hv_bytes  : STD_LOGIC_VECTOR(47 downto 0) := (others => '0');
    signal done      : boolean := false;

    type bytes_t is array (natural range <>) of STD_LOGIC_VECTOR(7 downto 0);

    -- Cabecera de PRUEBA.BIN (negativo_sd.py convertir kodak_negativo.png)
    constant HDR_KODAK : bytes_t(0 to 15) :=
        (x"A5", x"5A", x"01", x"01", x"01", x"40", x"00", x"F0",
         x"97", x"48", x"25", x"00", x"00", x"FF", x"6C", x"84");

    -- Imagen de prueba: valor conocido para cada pixel
    function pix(n : integer) return STD_LOGIC_VECTOR is
    begin
        return STD_LOGIC_VECTOR(to_unsigned((n * 7) mod 256, 8)) &
               STD_LOGIC_VECTOR(to_unsigned((n / 3) mod 256, 8)) &
               STD_LOGIC_VECTOR(to_unsigned((n * 13 + 5) mod 256, 8));
    end function;

    function crc_of(b : bytes_t) return STD_LOGIC_VECTOR is
        variable c : STD_LOGIC_VECTOR(15 downto 0) := CRC_INIT;
    begin
        for i in b'range loop
            c := crc16_byte(c, b(i));
        end loop;
        return c;
    end function;

    function estado_txt(e : STD_LOGIC_VECTOR(1 downto 0)) return string is
    begin
        case e is
            when "00"   => return "ESPERA";
            when "01"   => return "RECIBIR";
            when "10"   => return "MOSTRAR";
            when others => return "ERROR";
        end case;
    end function;

begin

    u_spi: entity work.spi_slave
        port map (clk => clk, rst => rst, sck => sck, mosi => mosi, cs_n => cs_n,
                  byte_data => byte_data, byte_valid => byte_valid, sck_rise => open,
                  cs_start => cs_start, cs_end => cs_end);

    u_fsm: entity work.rx_fsm
        generic map (TIMEOUT => TIMEOUT)
        port map (clk => clk, rst => rst, cs_start => cs_start, cs_end => cs_end,
                  byte_valid => byte_valid, bcnt => bcnt, crc_ok => crc_ok,
                  hdr_fmt_ok => fmt_ok, idx_ok => idx_ok, last_blk => last_blk,
                  clr => clr, hdr_mode => hdr_mode, wr_allow => wr_allow,
                  blk_rst => blk_rst, blk_next => blk_next, hdr_valid => hdr_valid,
                  ready => ready, err => err, estado => estado);

    u_dp: entity work.rx_datapath
        port map (clk => clk, rst => rst, byte_data => byte_data, byte_valid => byte_valid,
                  clr => clr, hdr_mode => hdr_mode, wr_allow => wr_allow,
                  blk_rst => blk_rst, blk_next => blk_next, bcnt => bcnt, crc_ok => crc_ok,
                  hdr_fmt_ok => fmt_ok, idx_ok => idx_ok, last_blk => last_blk,
                  hdr_base_r => h_r, hdr_base_g => h_g, hdr_base_b => h_b,
                  hdr_mode_b => h_m, hdr_lo => h_lo, hdr_hi => h_hi,
                  wr_en => wr_en, wr_addr => wr_addr, wr_data => wr_data);

    clk <= not clk after T/2 when not done;

    -- Monitor: cada escritura debe ir a la direccion siguiente con el pixel correcto
    monitor: process(clk)
    begin
        if rising_edge(clk) then
            if wr_en = '1' then
                if to_integer(wr_addr) /= n_wr or wr_data /= pix(n_wr) then
                    n_wr_bad <= n_wr_bad + 1;
                end if;
                n_wr <= n_wr + 1;
            end if;
            if hdr_valid = '1' then
                n_hv     <= n_hv + 1;
                hv_bytes <= h_r & h_g & h_b & h_m & h_lo & h_hi;
            end if;
        end if;
    end process;

    stm32: process

        procedure spi_byte(b : STD_LOGIC_VECTOR(7 downto 0)) is
        begin
            for i in 7 downto 0 loop
                mosi <= b(i);
                wait for HALF;
                sck <= '1';
                wait for HALF;
                sck <= '0';
            end loop;
        end procedure;

        -- Una transferencia completa con su CS_n (corta: manda solo los n primeros bytes)
        procedure spi_frame(b : bytes_t; n : integer) is
        begin
            cs_n <= '0';
            wait for HALF;
            for i in 0 to n - 1 loop
                spi_byte(b(b'low + i));
            end loop;
            wait for HALF;
            cs_n <= '1';
            wait for 4 * HALF;
        end procedure;

        procedure spi_frame(b : bytes_t) is
        begin
            spi_frame(b, b'length);
        end procedure;

        -- La STM32 espera ready (o err) con un limite
        procedure wait_ready is
        begin
            for i in 0 to 2000 loop
                exit when ready = '1' or err = '1';
                wait for T;
            end loop;
            assert ready = '1' or err = '1' report "FALLO: ready no sube" severity failure;
        end procedure;

        function header(b : bytes_t) return bytes_t is
            variable h : bytes_t(0 to 15) := b;
            variable c : STD_LOGIC_VECTOR(15 downto 0);
        begin
            c := crc_of(h(0 to 13));
            h(14) := c(15 downto 8);
            h(15) := c(7 downto 0);
            return h;
        end function;

        function block_of(idx : integer; bad_crc : boolean) return bytes_t is
            variable b : bytes_t(0 to 483);
            variable p : STD_LOGIC_VECTOR(23 downto 0);
            variable c : STD_LOGIC_VECTOR(15 downto 0);
        begin
            b(0) := STD_LOGIC_VECTOR(to_unsigned(idx / 256, 8));
            b(1) := STD_LOGIC_VECTOR(to_unsigned(idx mod 256, 8));
            for k in 0 to 159 loop
                p := pix(idx * 160 + k);
                b(2 + 3 * k)     := p(23 downto 16);
                b(2 + 3 * k + 1) := p(15 downto 8);
                b(2 + 3 * k + 2) := p(7 downto 0);
            end loop;
            c := crc_of(b(0 to 481));
            if bad_crc then
                c := c xor x"0001";
            end if;
            b(482) := c(15 downto 8);
            b(483) := c(7 downto 0);
            return b;
        end function;

        procedure check(cond : boolean; msg : string) is
        begin
            assert cond report "FALLO: " & msg & " (estado " & estado_txt(estado) &
                               ", ready=" & STD_LOGIC'image(ready) & ", err=" & STD_LOGIC'image(err) & ")"
                severity failure;
        end procedure;

        procedure expect_error(msg : string) is
        begin
            wait for 10 * T;
            check(estado = "11" and err = '1' and ready = '1', msg & ": se esperaba ERROR");
            report "tb_rx: " & msg & " -> ERROR OK";
        end procedure;

        variable n_ready_fall : integer;
        variable bad : bytes_t(0 to 15);
        variable blk : bytes_t(0 to 483);

    begin
        -- 0) CRC
        check(crc_of((x"31", x"32", x"33", x"34", x"35", x"36", x"37", x"38", x"39")) = x"29B1",
              "CRC16(123456789) debe ser 29B1");
        check(header(HDR_KODAK) = HDR_KODAK, "el CRC de la cabecera de Python debe coincidir (6C84)");
        report "tb_rx: caso 0 OK (CRC16 igual que Python: 29B1 y 6C84)";

        wait for 5 * T;
        rst <= '0';
        wait for 10 * T;
        check(estado = "00" and ready = '1' and err = '0', "tras el reset: ESPERA con ready = 1");

        -- 1) Imagen completa
        wait_ready;
        spi_frame(HDR_KODAK);
        wait_ready;
        check(err = '0' and estado = "01", "cabecera buena: debe seguir en RECIBIR sin err");
        check(n_hv = 1 and hv_bytes = x"97482500" & x"00FF", "hdr_valid con los bytes 8 a 13");
        for b in 0 to 479 loop
            wait_ready;
            check(err = '0', "err durante la imagen en el bloque " & integer'image(b));
            blk := block_of(b, false);
            cs_n <= '0';
            wait for HALF;
            for i in 0 to 483 loop
                spi_byte(blk(i));
            end loop;
            check(ready = '0', "ready debe estar a 0 mientras llega un bloque");
            wait for HALF;
            cs_n <= '1';
            wait for 4 * HALF;
        end loop;
        wait_ready;
        wait for 10 * T;
        check(estado = "10" and err = '0', "tras 480 bloques: MOSTRAR");
        check(n_wr = DEPTH, "se esperaban " & integer'image(DEPTH) & " escrituras y hubo " & integer'image(n_wr));
        check(n_wr_bad = 0, integer'image(n_wr_bad) & " escrituras con direccion o pixel mal");
        report "tb_rx: caso 1 OK (imagen completa: 76800 pixeles en su sitio, estado MOSTRAR)";

        -- 2) Cabecera con CRC mal
        bad := HDR_KODAK;
        bad(9) := x"00";
        wait_ready;
        spi_frame(bad);
        expect_error("caso 2, cabecera con CRC mal");

        -- 3) Magic mal con CRC correcto
        bad := header((x"A5", x"5B", x"01", x"01", x"01", x"40", x"00", x"F0",
                       x"97", x"48", x"25", x"00", x"00", x"FF", x"00", x"00"));
        spi_frame(bad);
        expect_error("caso 3, magic mal");

        -- 4) Recuperacion: una cabecera buena borra err
        spi_frame(HDR_KODAK);
        wait for 10 * T;
        check(err = '0' and estado = "01" and ready = '1', "caso 4: la cabecera buena debe borrar err");
        report "tb_rx: caso 4 OK (err se borra con la siguiente transferencia)";

        -- 5) Bloque con CRC mal
        spi_frame(block_of(0, true));
        expect_error("caso 5, bloque con CRC mal");

        -- 6) Indice que no toca
        spi_frame(HDR_KODAK);
        spi_frame(block_of(0, false));
        check(err = '0', "caso 6: el bloque 0 debe ir bien");
        spi_frame(block_of(5, false));
        expect_error("caso 6, indice 5 cuando tocaba el 1");

        -- 7) Bloque cortado
        spi_frame(HDR_KODAK);
        spi_frame(block_of(0, false), 100);
        expect_error("caso 7, bloque cortado a los 100 bytes");

        -- 8) Watchdog
        spi_frame(HDR_KODAK);
        check(estado = "01", "caso 8: tras la cabecera debe esperar bloques");
        wait for (TIMEOUT + 100) * T;
        expect_error("caso 8, la STM32 deja de enviar");

        report "tb_rx: OK (todos los casos)";
        done <= true;
        wait;
    end process;

end sim;
