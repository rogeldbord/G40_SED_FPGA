library IEEE;
use IEEE.STD_LOGIC_1164.ALL;

-- CRC16-CCITT del contrato: polinomio 0x1021, valor inicial 0xFFFF, sin reflexion
-- y sin XOR final. Es el mismo que calculan la STM32 y el script de Python.
-- Comprobacion: CRC("123456789") = 0x29B1.
--
-- Propiedad que usa rx_datapath: si al final del mensaje se pasan tambien los dos
-- bytes del CRC (MSB primero), el registro termina en 0x0000 cuando no hay errores.
package crc16_pkg is
    constant CRC_INIT : STD_LOGIC_VECTOR(15 downto 0) := x"FFFF";
    function crc16_byte(crc : STD_LOGIC_VECTOR(15 downto 0);
                        d   : STD_LOGIC_VECTOR(7 downto 0)) return STD_LOGIC_VECTOR;
end package crc16_pkg;

package body crc16_pkg is
    function crc16_byte(crc : STD_LOGIC_VECTOR(15 downto 0);
                        d   : STD_LOGIC_VECTOR(7 downto 0)) return STD_LOGIC_VECTOR is
        variable c : STD_LOGIC_VECTOR(15 downto 0);
    begin
        c := crc xor (d & x"00");
        for i in 0 to 7 loop
            if c(15) = '1' then
                c := (c(14 downto 0) & '0') xor x"1021";
            else
                c := c(14 downto 0) & '0';
            end if;
        end loop;
        return c;
    end function;
end package body crc16_pkg;
