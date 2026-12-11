-- SPDX-License-Identifier: MIT
-- v0.1: custom experimental raw-Ethernet payload; not Nasdaq ITCH.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

package hft_v01_pkg is
  constant C_FRAME_BYTES : natural := 64;
  constant C_DEST_MAC    : std_logic_vector(47 downto 0) := x"020000000002";
  constant C_SOURCE_MAC  : std_logic_vector(47 downto 0) := x"020000000001";
  function frame_byte(idx : natural; seq : unsigned(31 downto 0))
    return std_logic_vector;
end package;

package body hft_v01_pkg is
  function frame_byte(idx : natural; seq : unsigned(31 downto 0))
    return std_logic_vector is
    variable b       : std_logic_vector(7 downto 0) := (others => '0');
    variable orderid : unsigned(63 downto 0);
    variable price   : unsigned(31 downto 0);
    variable qty     : unsigned(31 downto 0);
  begin
    orderid := resize(seq, 64);
    price := to_unsigned(1925000, 32) + resize(seq(7 downto 0), 32);
    qty := to_unsigned(100, 32) + resize(seq(7 downto 0), 32);
    if idx <= 5 then
      b := C_DEST_MAC(47-idx*8 downto 40-idx*8);
    elsif idx <= 11 then
      b := C_SOURCE_MAC(47-(idx-6)*8 downto 40-(idx-6)*8);
    else
      case idx is
        when 12 => b := x"88";
        when 13 => b := x"B5";
        when 14 => b := x"4C"; -- 'L'
        when 15 => b := x"33"; -- '3'
        when 16 to 19 => b := std_logic_vector(seq(31-(idx-16)*8 downto 24-(idx-16)*8));
        when 20 =>
          if seq(0) = '1' then b := x"44"; else b := x"41"; end if;
        when 21 to 28 => b := std_logic_vector(orderid(63-(idx-21)*8 downto 56-(idx-21)*8));
        when 29 =>
          if seq(0) = '1' then b := x"53"; else b := x"42"; end if;
        when 30 to 33 => b := std_logic_vector(price(31-(idx-30)*8 downto 24-(idx-30)*8));
        when 34 to 37 => b := std_logic_vector(qty(31-(idx-34)*8 downto 24-(idx-34)*8));
        when 38 to 63 => b := std_logic_vector(seq(7 downto 0)) xor
                                     std_logic_vector(to_unsigned(idx, 8)) xor x"A5";
        when others => b := x"00";
      end case;
    end if;
    return b;
  end function;
end package body;
