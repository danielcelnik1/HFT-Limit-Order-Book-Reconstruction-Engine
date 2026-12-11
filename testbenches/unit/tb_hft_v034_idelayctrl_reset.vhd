-- SPDX-License-Identifier: MIT
-- Standalone, self-checking VHDL-2008 testbench; no AMD IP required.
library ieee;
use ieee.std_logic_1164.all;
use std.env.all;

entity tb_hft_v034_idelayctrl_reset is
end entity;

architecture sim of tb_hft_v034_idelayctrl_reset is
  signal refclk : std_logic := '0';
  signal locked : std_logic := '0';
  signal rst : std_logic;
begin
  refclk <= not refclk after 1.5 ns;

  dut : entity work.hft_v034_idelayctrl_reset
    port map(refclk => refclk, clock_locked => locked, rst => rst);

  process
  begin
    wait for 8 ns;
    assert rst = '1' report "reset must initially be asserted" severity failure;
    wait until falling_edge(refclk);
    locked <= '1';
    for i in 1 to 63 loop
      wait until rising_edge(refclk);
      wait for 0.1 ns;
      assert rst = '1' report "reset released before 64 REFCLK edges" severity failure;
    end loop;
    wait until rising_edge(refclk);
    wait for 0.1 ns;
    assert rst = '0' report "reset failed to release on 64th edge" severity failure;
    -- Check asynchronous reassertion while REFCLK continues.
    wait until falling_edge(refclk);
    locked <= '0';
    wait for 0.1 ns;
    assert rst = '1' report "reset failed asynchronous reassertion" severity failure;
    wait until falling_edge(refclk);
    locked <= '1';
    for i in 1 to 63 loop
      wait until rising_edge(refclk);
      wait for 0.1 ns;
      assert rst = '1' report "reset released early after relock" severity failure;
    end loop;
    wait until rising_edge(refclk);
    wait for 0.1 ns;
    assert rst = '0' report "reset failed release after relock" severity failure;
    report "PASS tb_hft_v034_idelayctrl_reset: 64-cycle hold, synchronous release, asynchronous reassert, relock" severity note;
    stop;
    wait;
  end process;
end architecture;
