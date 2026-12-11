-- SPDX-License-Identifier: MIT
-- A one-bit VIO command toggle is distributed to one of two PHYs.
-- All signals synchronous to 25 MHz; no PHY is ever given an unsolicited
-- command when target is switched. Initial VIO output values must be zero.
library ieee;
use ieee.std_logic_1164.all;
entity hft_v035_vio_dispatch is
  port(clk, rst, vio_toggle, vio_target : in std_logic;
       command_a, command_b : out std_logic);
end entity;
architecture rtl of hft_v035_vio_dispatch is
  signal last : std_logic := '0';
  signal ca, cb : std_logic := '0';
  attribute SHREG_EXTRACT : string;
  attribute SHREG_EXTRACT of ca, cb : signal is "NO";
begin
  process(clk)
  begin
    if rising_edge(clk) then
      if rst = '1' then
        last <= '0'; ca <= '0'; cb <= '0';
      elsif vio_toggle /= last then
        last <= vio_toggle;
        if vio_target = '0' then ca <= not ca;
        else cb <= not cb;
        end if;
      end if;
    end if;
  end process;
  command_a <= ca; command_b <= cb;
end architecture;
