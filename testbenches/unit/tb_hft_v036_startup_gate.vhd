-- SPDX-License-Identifier: MIT
-- Tests that the existing asynchronous-assert/synchronous-release primitive
-- and TX-domain link synchronizer prohibit TX until J10B RX is released.
library ieee;
use ieee.std_logic_1164.all;
use std.textio.all;
entity tb_hft_v036_startup_gate is end entity;
architecture sim of tb_hft_v036_startup_gate is
  signal txclk, rxclk : std_logic := '0';
  signal allow, app_rx_resetn, permit : std_logic := '0';
  signal phy_a, phy_b, mac_a : std_logic := '0';
  signal tx_reset : std_logic := '1';
begin
  txclk <= not txclk after 4 ns;
  rxclk <= not rxclk after 3.9 ns;
  u_rx : entity work.hft_v033_reset_release
    port map(clk => rxclk, allow_nreset => allow, resetn => app_rx_resetn);
  u_gate : entity work.hft_v033_link_enable
    port map(tx_clk => txclk, tx_rst => tx_reset,
      phy_a_1000_full => phy_a, phy_b_1000_full => phy_b,
      mac_a_ready => mac_a, mac_b_ready => app_rx_resetn,
      frame_start_enable => permit);
  stimulus : process
    file passflag : text;
    variable lineout : line;
  begin
    wait for 80 ns;
    tx_reset <= '0'; phy_a <= '1'; phy_b <= '1'; mac_a <= '1';
    wait for 80 ns;
    assert permit = '0' and app_rx_resetn = '0'
      report "TX was permitted before RX reset release" severity failure;
    allow <= '1';
    wait for 100 ns;
    assert app_rx_resetn = '1' and permit = '1'
      report "RX reset release not safely propagated to TX" severity failure;
    allow <= '0';
    wait for 100 ns;
    assert app_rx_resetn = '0' and permit = '0'
      report "Reset reassertion did not disable TX" severity failure;
    file_open(passflag, "HFT_V036_GATE_PASS.flag", write_mode);
    write(lineout, string'("PASS tb_hft_v036_startup_gate"));
    writeline(passflag, lineout);
    file_close(passflag);
    report "PASS tb_hft_v036_startup_gate: TX remains gated until RX reset is released" severity note;
    std.env.stop;
    wait;
  end process;
end architecture;
