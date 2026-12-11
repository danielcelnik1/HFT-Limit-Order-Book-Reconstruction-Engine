-- SPDX-License-Identifier: MIT
-- Independent-clock, self-checking telemetry testbench.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;

entity tb_hft_v03_axis_telemetry is end entity;
architecture test of tb_hft_v03_axis_telemetry is
  signal tx_clk : std_logic := '0';
  signal rx_clk : std_logic := '0';
  signal tx_rst, rx_rst : std_logic := '1';
  signal tv, tr, tl : std_logic := '0';
  signal rv, rl, ru : std_logic := '0';
  signal tx_bytes, tx_stalls, tx_frames : std_logic_vector(31 downto 0);
  signal rx_bytes, rx_frames, rx_errors : std_logic_vector(31 downto 0);
begin
  tx_clk <= not tx_clk after 4 ns;
  rx_clk <= not rx_clk after 5 ns;

  dut: entity work.hft_v03_axis_telemetry
    port map(tx_clk=>tx_clk, tx_rst=>tx_rst, tx_tvalid=>tv,
      tx_tready=>tr, tx_tlast=>tl,
      rx_clk=>rx_clk, rx_rst=>rx_rst, rx_tvalid=>rv,
      rx_tlast=>rl, rx_tuser=>ru,
      tx_accepted_bytes=>tx_bytes, tx_backpressure_cycles=>tx_stalls,
      tx_completed_frames=>tx_frames, rx_received_bytes=>rx_bytes,
      rx_completed_frames=>rx_frames, rx_error_frames=>rx_errors);

  tx_stimulus: process
  begin
    for i in 1 to 3 loop wait until falling_edge(tx_clk); end loop;
    tx_rst <= '0';
    tv <= '1'; tr <= '1'; tl <= '0';
    wait until falling_edge(tx_clk); -- byte 1 accepted
    tr <= '0';
    wait until falling_edge(tx_clk); -- stall 1
    wait until falling_edge(tx_clk); -- stall 2
    tr <= '1'; tl <= '1';
    wait until falling_edge(tx_clk); -- byte 2 accepted, frame 1
    tl <= '0';
    wait until falling_edge(tx_clk); -- byte 3 accepted
    tl <= '1';
    wait until falling_edge(tx_clk); -- byte 4 accepted, frame 2
    tv <= '0'; tl <= '0';
    wait for 1 ns;
    assert unsigned(tx_bytes) = 4 and unsigned(tx_stalls) = 2 and
           unsigned(tx_frames) = 2
      report "TX handshake statistics incorrect" severity failure;
    wait;
  end process;

  rx_stimulus: process
  begin
    for i in 1 to 3 loop wait until falling_edge(rx_clk); end loop;
    rx_rst <= '0';
    rv <= '1'; rl <= '0'; ru <= '0';
    wait until falling_edge(rx_clk); -- byte 1
    rl <= '1'; ru <= '1';
    wait until falling_edge(rx_clk); -- byte 2 / bad frame 1
    rv <= '0'; rl <= '0'; ru <= '0';
    wait until falling_edge(rx_clk); -- idle
    rv <= '1';
    wait until falling_edge(rx_clk); -- byte 3
    rl <= '1';
    wait until falling_edge(rx_clk); -- byte 4 / good frame 2
    rv <= '0'; rl <= '0';
    wait for 1 ns;
    assert unsigned(rx_bytes) = 4 and unsigned(rx_frames) = 2 and
           unsigned(rx_errors) = 1
      report "RX MAC telemetry incorrect" severity failure;
    report "PASS tb_hft_v03_axis_telemetry: tx_bytes=4 stalls=2 frames=2 rx_bytes=4 frames=2 bad_end=1" severity note;
    finish;
    wait;
  end process;

  watchdog: process
  begin
    wait for 1 us;
    assert false report "TIMEOUT tb_hft_v03_axis_telemetry" severity failure;
    wait;
  end process;
end architecture;
