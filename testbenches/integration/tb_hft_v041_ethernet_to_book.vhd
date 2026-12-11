-- SPDX-License-Identifier: MIT
-- Integration simulation for actual v0.1 Ethernet test-frame RTL -> RX
-- integrity and sequence checker -> bounded command FIFO -> v0.4 BRAM index.
-- TEMAC, RGMII DDR, PHY, and independent RX/TX clocks require vendor-level
-- and hardware tests; this TB deliberately emulates the MAC AXIS loop.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use std.env.all;
entity tb_hft_v041_ethernet_to_book is end entity;
architecture sim of tb_hft_v041_ethernet_to_book is
  signal clk : std_logic := '0';
  signal rst : std_logic := '1';
  signal tx_enable : std_logic;
  signal tx_ready : std_logic := '1';
  signal d : std_logic_vector(7 downto 0);
  signal v, l, u : std_logic;
  signal tx_count, tx_seq : std_logic_vector(31 downto 0);
  signal rx_total, rx_valid, rx_ordered, rx_bad, rx_dup, rx_gaps, rx_missing, rx_expected, rx_last : std_logic_vector(31 downto 0);
  signal accepted, halted : std_logic;
  signal ready, fatal : std_logic;
  signal reason : std_logic_vector(2 downto 0);
  signal fifo : std_logic_vector(7 downto 0);
  signal seen, issued, responses, expected, active, commits, rejected, recycled, collisions : std_logic_vector(31 downto 0);
  signal cyc : natural := 0;
begin
  clk <= not clk after 4 ns;
  tx_enable <= '1' when unsigned(tx_count) < 20 else '0';
  -- Occasional TREADY stalls verify AXI stable-byte/last behavior.
  tx_ready <= '0' when (cyc mod 17) = 0 else '1';
  process(clk)
  begin
    if rising_edge(clk) then
      if rst = '1' then cyc <= 0; else cyc <= cyc + 1; end if;
    end if;
  end process;

  transmitter : entity work.hft_v01_frame_tx
    generic map(G_GAP_CYCLES => 160)
    port map(clk => clk, rst => rst, enable => tx_enable, tready => tx_ready,
      tdata => d, tvalid => v, tlast => l, tuser => u,
      sent_frames => tx_count, next_seq => tx_seq);
  receiver : entity work.hft_v01_frame_rx
    port map(clk => clk, rst => rst, tdata => d, tvalid => (v and tx_ready),
      tlast => l, tuser => u,
      rx_frames_total => rx_total, rx_frames_valid => rx_valid,
      rx_frames_in_order => rx_ordered, rx_frames_bad => rx_bad,
      rx_duplicate => rx_dup, rx_gap_events => rx_gaps,
      rx_missing_total => rx_missing, rx_expected_seq => rx_expected,
      rx_last_seq => rx_last, frame_accepted_pulse => accepted,
      rx_stream_halted => halted);
  book : entity work.hft_v041_testframe_book
    generic map(G_FIFO_BITS => 4, G_BUCKET_BITS => 4, G_RECORD_BITS => 4)
    port map(clk => clk, rst => rst, frame_accepted => accepted,
      frame_seq => rx_last, stream_halted => halted,
      book_ready => ready, fatal => fatal, fatal_reason => reason,
      fifo_occupancy => fifo, events_seen => seen,
      events_dispatched => issued, responses_seen => responses,
      expected_seq => expected, active_orders => active,
      completed_ops => commits, rejected_ops => rejected,
      reused_slots => recycled, collisions => collisions);
  test : process
    file passed : text open write_mode is "HFT_V041_ETH_TO_BOOK_PASS.flag";
    variable ln : line;
  begin
    wait for 40 ns;
    wait until falling_edge(clk);
    rst <= '0';
    wait until unsigned(responses) = 20 for 150 us;
    assert unsigned(responses) = 20 report "End-to-end path response timeout" severity failure;
    wait for 80 ns;
    assert unsigned(tx_count) = 20 report "TX count mismatch" severity failure;
    assert unsigned(rx_total) = 20 and unsigned(rx_valid) = 20 and unsigned(rx_ordered) = 20
      report "Legacy RX frame checker dropped/duplicated valid frames" severity failure;
    assert unsigned(rx_bad) = 0 and unsigned(rx_dup) = 0 and
           unsigned(rx_gaps) = 0 and halted = '0'
      report "Frame integrity or sequence error" severity failure;
    assert unsigned(seen) = 20 and unsigned(issued) = 20 and unsigned(expected) = 20
      report "Adapter lost packets or FIFO ordering" severity failure;
    assert unsigned(commits) = 20 and unsigned(rejected) = 0 and
           unsigned(active) = 0 and unsigned(recycled) >= 9
      report "Order index end-to-end ADD/DELETE behavior wrong" severity failure;
    assert fatal = '0' and unsigned(fifo) = 0
      report "Unexpected fail-closed or queued events" severity failure;
    write(ln, string'("PASS tb_hft_v041_ethernet_to_book"));
    writeline(passed, ln);
    report "PASS tb_hft_v041_ethernet_to_book: 20 framed Ethernet-test events -> L3 index" severity note;
    stop;
    wait;
  end process;
end architecture;
