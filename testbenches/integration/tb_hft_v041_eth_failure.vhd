-- SPDX-License-Identifier: MIT
-- MAC AXIS checker -> L3 index failure-injection integration test.
-- Duplicate valid seq is rejected, invalid payload never commits, and
-- a sequence gap poisons/clears the book with no speculative continuation.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.hft_v01_pkg.all;
use std.textio.all;
use std.env.all;
entity tb_hft_v041_eth_failure is end entity;
architecture sim of tb_hft_v041_eth_failure is
  signal clk : std_logic := '0';
  signal rst : std_logic := '1';
  signal d : std_logic_vector(7 downto 0) := (others => '0');
  signal v, l, u : std_logic := '0';
  signal total, valid_frames, in_order, bad, dup, gaps, missing, expected_rx, last_seq : std_logic_vector(31 downto 0);
  signal accepted, halted, book_ready, poison : std_logic;
  signal reason : std_logic_vector(2 downto 0);
  signal queue : std_logic_vector(7 downto 0);
  signal seen, issued, responses, expected, active, commits, rejects, reused, collisions : std_logic_vector(31 downto 0);
begin
  clk <= not clk after 4 ns;
  receiver : entity work.hft_v01_frame_rx port map (
    clk=>clk, rst=>rst, tdata=>d, tvalid=>v, tlast=>l, tuser=>u,
    rx_frames_total=>total, rx_frames_valid=>valid_frames,
    rx_frames_in_order=>in_order, rx_frames_bad=>bad,
    rx_duplicate=>dup, rx_gap_events=>gaps,
    rx_missing_total=>missing, rx_expected_seq=>expected_rx,
    rx_last_seq=>last_seq, frame_accepted_pulse=>accepted,
    rx_stream_halted=>halted);
  book : entity work.hft_v041_testframe_book
    generic map(G_FIFO_BITS => 3, G_BUCKET_BITS => 3, G_RECORD_BITS => 3)
    port map(clk=>clk, rst=>rst, frame_accepted=>accepted,
      frame_seq=>last_seq, stream_halted=>halted, book_ready=>book_ready,
      fatal=>poison, fatal_reason=>reason,
      fifo_occupancy=>queue, events_seen=>seen, events_dispatched=>issued,
      responses_seen=>responses, expected_seq=>expected,
      active_orders=>active, completed_ops=>commits, rejected_ops=>rejects,
      reused_slots=>reused, collisions=>collisions);
  stimulus : process
    file passed : text open write_mode is "HFT_V041_ETH_FAILURE_PASS.flag";
    variable ln : line;
    procedure frame(constant n : natural; constant corrupt : boolean := false) is
      variable b : std_logic_vector(7 downto 0);
    begin
      for i in 0 to C_FRAME_BYTES-1 loop
        wait until falling_edge(clk);
        b := frame_byte(i, to_unsigned(n, 32));
        if corrupt and i=48 then b := not b; end if;
        d <= b;
        v <= '1';
        if i=C_FRAME_BYTES-1 then l <= '1'; else l <= '0'; end if;
      end loop;
      wait until falling_edge(clk);
      v <= '0'; l <= '0';
    end procedure;
  begin
    wait for 40 ns;
    wait until falling_edge(clk);
    rst <= '0';
    wait until book_ready = '1' for 200 ns;
    assert book_ready = '1' report "Index failed to initialize" severity failure;
    frame(0);
    wait for 160 ns;
    assert unsigned(active) = 1 and unsigned(commits) = 1 and unsigned(seen) = 1
      report "Failed to accept first in-order add" severity failure;
    frame(0);
    wait for 32 ns;
    assert unsigned(dup) = 1 and unsigned(seen) = 1 and unsigned(active) = 1
      report "Duplicate frame mutated book" severity failure;
    frame(1, true);
    wait for 32 ns;
    assert unsigned(bad) = 1 and unsigned(seen) = 1
      report "Corrupt frame unexpectedly committed" severity failure;
    frame(3);
    wait for 64 ns;
    assert unsigned(gaps) = 1 and unsigned(missing) = 2 and halted = '1'
      report "Sequence-gap detector failed closed" severity failure;
    assert poison = '1' and unsigned(active) = 0
      report "Book not invalidated on upstream sequence gap" severity failure;
    frame(1);
    wait for 64 ns;
    assert unsigned(seen) = 1 and unsigned(active) = 0
      report "Poisoned book accepted more transactions" severity failure;
    write(ln, string'("PASS tb_hft_v041_eth_failure"));
    writeline(passed, ln);
    report "PASS tb_hft_v041_eth_failure: duplicate, corrupted frame, gap, poison" severity note;
    stop;
    wait;
  end process;
end architecture;
