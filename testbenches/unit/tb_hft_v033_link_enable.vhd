-- SPDX-License-Identifier: MIT
library ieee;
use ieee.std_logic_1164.all;
use std.env.all;

entity tb_hft_v033_link_enable is
end entity;

architecture tb of tb_hft_v033_link_enable is
  signal clk : std_logic := '0';
  signal rst : std_logic := '1';
  signal phy_a, phy_b, mac_a, mac_b : std_logic := '0';
  signal permitted : std_logic;
begin
  clk <= not clk after 4 ns;
  dut : entity work.hft_v033_link_enable
    port map(tx_clk => clk, tx_rst => rst,
             phy_a_1000_full => phy_a, phy_b_1000_full => phy_b,
             mac_a_ready => mac_a, mac_b_ready => mac_b,
             frame_start_enable => permitted);
  stimulus : process
  begin
    for i in 1 to 4 loop wait until rising_edge(clk); end loop;
    wait for 1 ns;
    assert permitted = '0' report "Must be off in reset" severity failure;
    rst <= '0';
    phy_a <= '1'; phy_b <= '1'; mac_a <= '1';
    for i in 1 to 4 loop wait until rising_edge(clk); end loop;
    wait for 1 ns;
    assert permitted = '0' report "Missing remote RX readiness must inhibit TX" severity failure;
    mac_b <= '1';
    for i in 1 to 4 loop wait until rising_edge(clk); end loop;
    wait for 1 ns;
    assert permitted = '1' report "Link should permit TX after synchronizers settle" severity failure;
    phy_b <= '0';
    for i in 1 to 4 loop wait until rising_edge(clk); end loop;
    wait for 1 ns;
    assert permitted = '0' report "PHY loss must inhibit TX" severity failure;
    phy_b <= '1';
    for i in 1 to 4 loop wait until rising_edge(clk); end loop;
    wait for 1 ns;
    assert permitted = '1' report "Recovery must permit TX" severity failure;
    mac_a <= '0';
    wait for 1 ns;
    assert permitted = '0' report "Local TX MAC reset must block TX" severity failure;
    report "PASS tb_hft_v033_link_enable" severity note;
    finish;
  end process;
end architecture;
