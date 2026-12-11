-- SPDX-License-Identifier: MIT
-- HFT v0.3.4: REFCLK-domain IDELAYCTRL reset (REQP-1817 correction).
-- While MMCM is unlocked, asynchronously assert reset. Once locked,
-- hold reset asserted for 64 REFCLK rising edges (~192 ns at 333.333 MHz),
-- then synchronously deassert. A REFCLK FF directly drives RST.
-- No feedback from IDELAYCTRL.RDY is used (avoids calibration oscillation).
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity hft_v034_idelayctrl_reset is
  port (
    refclk : in std_logic;
    clock_locked : in std_logic;
    rst : out std_logic
  );
end entity;

architecture rtl of hft_v034_idelayctrl_reset is
  signal hold_count : unsigned(5 downto 0) := (others => '0');
  signal rst_q : std_logic := '1';
  attribute SHREG_EXTRACT : string;
  attribute SHREG_EXTRACT of rst_q : signal is "NO";
begin
  process(refclk, clock_locked)
  begin
    if clock_locked = '0' then
      hold_count <= (others => '0');
      rst_q <= '1';
    elsif rising_edge(refclk) then
      if hold_count = to_unsigned(63, hold_count'length) then
        rst_q <= '0';
      else
        hold_count <= hold_count + 1;
        rst_q <= '1';
      end if;
    end if;
  end process;
  rst <= rst_q;
end architecture;
