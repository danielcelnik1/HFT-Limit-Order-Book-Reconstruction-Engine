-- SPDX-License-Identifier: MIT
library ieee;
use ieee.std_logic_1164.all;
use std.env.all;

entity tb_hft_v033_reset_release is
end entity;

architecture tb of tb_hft_v033_reset_release is
  signal clk : std_logic := '0';
  signal allow_nreset : std_logic := '0';
  signal resetn : std_logic;
begin
  clk <= not clk after 4 ns;
  dut : entity work.hft_v033_reset_release
    port map(clk => clk, allow_nreset => allow_nreset, resetn => resetn);
  stimulus : process
  begin
    wait for 2 ns;
    assert resetn = '0' report "Reset must assert initially" severity failure;
    allow_nreset <= '1';
    for i in 1 to 4 loop wait until rising_edge(clk); end loop;
    wait for 1 ns;
    assert resetn = '1' report "Reset release should take four rising edges" severity failure;
    allow_nreset <= '0';
    wait for 1 ns;
    assert resetn = '0' report "Asynchronous assertion failed" severity failure;
    allow_nreset <= '1';
    wait for 1 ns;
    assert resetn = '0' report "Must not release between clock edges" severity failure;
    for i in 1 to 4 loop wait until rising_edge(clk); end loop;
    wait for 1 ns;
    assert resetn = '1' report "Second release failed" severity failure;
    report "PASS tb_hft_v033_reset_release" severity note;
    finish;
  end process;
end architecture;
