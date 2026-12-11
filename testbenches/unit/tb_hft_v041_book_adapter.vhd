-- SPDX-License-Identifier: MIT
-- Directed unit-level verification of FIFO, handshake, recycle, and fail closed.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use std.env.all;
entity tb_hft_v041_book_adapter is end entity;
architecture sim of tb_hft_v041_book_adapter is
  signal clk : std_logic := '0';
  signal rst : std_logic := '1';
  signal accept : std_logic := '0';
  signal seq : std_logic_vector(31 downto 0) := (others => '0');
  signal halt : std_logic := '0';
  signal ready, fatal : std_logic;
  signal reason : std_logic_vector(2 downto 0);
  signal level : std_logic_vector(7 downto 0);
  signal seen, issued, responses, expected, active, committed, rejected, reused, collisions : std_logic_vector(31 downto 0);
begin
  clk <= not clk after 4 ns;
  dut : entity work.hft_v041_testframe_book
    generic map(G_FIFO_BITS => 2, G_BUCKET_BITS => 2, G_RECORD_BITS => 3)
    port map(clk => clk, rst => rst, frame_accepted => accept, frame_seq => seq,
      stream_halted => halt, book_ready => ready, fatal => fatal,
      fatal_reason => reason, fifo_occupancy => level,
      events_seen => seen, events_dispatched => issued,
      responses_seen => responses, expected_seq => expected,
      active_orders => active, completed_ops => committed,
      rejected_ops => rejected, reused_slots => reused, collisions => collisions);

  test : process
    file passed : text open write_mode is "HFT_V041_ADAPTER_PASS.flag";
    variable ln : line;
    procedure event(constant n : natural) is
    begin
      wait until falling_edge(clk);
      seq <= std_logic_vector(to_unsigned(n, 32));
      accept <= '1';
      wait until falling_edge(clk);
      accept <= '0';
    end procedure;
    procedure reset_core is
    begin
      wait until falling_edge(clk);
      rst <= '1'; accept <= '0'; halt <= '0';
      for i in 1 to 3 loop wait until falling_edge(clk); end loop;
      rst <= '0';
    end procedure;
  begin
    reset_core;
    wait until ready = '1' for 5 us;
    assert ready = '1' report "Adapter cannot initialize order index" severity failure;
    for n in 0 to 7 loop
      event(n);
      wait for 160 ns;  -- enough for ADD/DELETE and response handshake
    end loop;
    wait for 500 ns;
    assert fatal = '0' report "Unexpected poison with ordered traffic" severity failure;
    assert unsigned(seen) = 8 and unsigned(issued) = 8
      report "Lost or duplicated accepted test frames" severity failure;
    assert unsigned(committed) = 8 and unsigned(responses) = 8
      report "Missing index commit/response" severity failure;
    assert unsigned(active) = 0 and unsigned(rejected) = 0
      report "ADD/DELETE pairs did not clear book" severity failure;
    assert unsigned(reused) >= 3 report "Free list did not recycle slots" severity failure;

    -- Local order sequence discontinuity must permanently poison state.
    event(9);
    wait for 40 ns;
    assert fatal = '1' and reason = "001" report "Adapter missed local seq gap" severity failure;
    assert unsigned(active) = 0 report "Poison failed to invalidate order RAM heads" severity failure;

    reset_core;
    wait until ready = '1' for 5 us;
    assert ready = '1' report "Reset did not restore readyness" severity failure;
    event(0);
    wait for 160 ns;
    halt <= '1';
    wait for 32 ns;
    assert fatal = '1' and reason = "100" report "Upstream halted did not poison" severity failure;
    assert unsigned(active) = 0 report "Upstream gap failed to clear active count" severity failure;

    -- Reset then deliver 16 events at a rate faster than an index can
    -- retire its commands. The bounded four-entry FIFO MUST fail closed.
    reset_core;
    for n in 0 to 15 loop
      event(n);
    end loop;
    wait for 40 ns;
    -- The order index is single-issue and cannot handle 1 event/2 clocks.
    -- Fast source traffic must never cause a silent FIFO drop.
    assert fatal = '1' and reason = "010"
      report "FIFO overflow was not detected and latched" severity failure;
    write(ln, string'("PASS tb_hft_v041_book_adapter"));
    writeline(passed, ln);
    report "PASS tb_hft_v041_book_adapter" severity note;
    stop;
    wait;
  end process;
end architecture;
