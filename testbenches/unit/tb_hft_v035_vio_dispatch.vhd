-- SPDX-License-Identifier: MIT
library ieee;
use ieee.std_logic_1164.all;
entity tb_hft_v035_vio_dispatch is end entity;
architecture sim of tb_hft_v035_vio_dispatch is
  signal clk : std_logic := '0';
  signal rst, toggle, target : std_logic := '0';
  signal a,b : std_logic;
begin
  clk <= not clk after 20 ns;
  dut: entity work.hft_v035_vio_dispatch
    port map(clk=>clk, rst=>rst, vio_toggle=>toggle, vio_target=>target,
             command_a=>a, command_b=>b);
  process
  begin
    rst <= '1'; wait for 100 ns;
    rst <= '0'; wait for 100 ns;
    assert a='0' and b='0' report "Reset state" severity failure;
    target <= '0'; toggle <= '1'; wait for 100 ns;
    assert a='1' and b='0' report "J10A toggle" severity failure;
    target <= '1'; wait for 100 ns;
    assert a='1' and b='0' report "Target switch wrongly triggered" severity failure;
    toggle <= '0'; wait for 100 ns;
    assert a='1' and b='1' report "J10B toggle" severity failure;
    report "PASS tb_hft_v035_vio_dispatch: one-shot target isolation" severity note;
    std.env.stop;
    wait;
  end process;
end architecture;
