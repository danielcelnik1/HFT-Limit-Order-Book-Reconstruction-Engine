-- SPDX-License-Identifier: MIT
-- Actual generated J10A Ethernet frame bytes -> J10B MAC-AXIS boundary ->
-- IPv4/UDP/MoldUDP64/ITCH parser -> order-index; no vendor PHY simulation.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;
use std.textio.all;
entity tb_hft_v042_tx_to_book is end entity;
architecture sim of tb_hft_v042_tx_to_book is
  signal clk : std_logic := '0';signal rst : std_logic := '1';
  signal en : std_logic := '0';signal rd : std_logic := '1';
  signal data : std_logic_vector(7 downto 0);
  signal valid,last,user_err : std_logic;
  signal frames,bytes,txseq : std_logic_vector(31 downto 0);
  signal ready,fatal : std_logic;signal reason : std_logic_vector(3 downto 0);
  signal seen,accepted,ignored,msgs,issued,seq,last_id : std_logic_vector(31 downto 0);
  signal msg_type : std_logic_vector(7 downto 0);
  signal active,done,rejected,collisions,reused : std_logic_vector(31 downto 0);
begin
  clk <= not clk after 4 ns;
  gen:entity work.hft_v042_mold_tx
    generic map(G_GAP_CYCLES=>500)
    port map(clk=>clk,rst=>rst,enable=>en,tready=>rd,tdata=>data,
      tvalid=>valid,tlast=>last,tuser=>user_err,
      frames_sent=>frames,bytes_sent=>bytes,next_seq_low=>txseq);
  dut:entity work.hft_v042_feed_book
    port map(clk=>clk,rst=>rst,rx_tdata=>data,
      rx_tvalid=>(valid and rd),rx_tlast=>last,rx_tuser=>user_err,
      feed_ready=>ready,feed_fatal=>fatal,fatal_reason=>reason,
      packets_seen=>seen,packets_accepted=>accepted,packets_ignored=>ignored,
      itch_messages=>msgs,commands_issued=>issued,next_sequence_low=>seq,
      last_order_id_low=>last_id,last_itch_type=>msg_type,
      active_orders=>active,completed_ops=>done,rejected_ops=>rejected,
      collisions=>collisions,reused_slots=>reused);
  stimulus : process
    file passfile : text;variable ln : line;
  begin
    wait for 50 ns;wait until falling_edge(clk);rst <= '0';
    for i in 0 to 3000 loop
      wait until rising_edge(clk);exit when ready='1';
      if i=3000 then assert false report "Initialization timeout" severity failure;end if;
    end loop;
    wait until falling_edge(clk);en<='1';
    for i in 0 to 80000 loop
      wait until rising_edge(clk);
      assert fatal='0' report "Generator->parser fatal " & to_hstring(reason) severity failure;
      -- completed_ops is updated when the index commits; packets_accepted
      -- is updated later, after the parser receives its response and finishes
      -- S_NEXT. Wait for the end-to-end packet acceptance boundary.
      exit when unsigned(accepted)=6;
      if i=80000 then
        assert false report "TX->book timeout: frames=" & to_hstring(frames) &
          " accepted=" & to_hstring(accepted) & " completed=" & to_hstring(done) &
          " issued=" & to_hstring(issued) & " active=" & to_hstring(active) &
          " seq=" & to_hstring(seq) & " fatal_reason=" & to_hstring(reason)
          severity failure;
      end if;
    end loop;
    assert unsigned(done)=6 and unsigned(active)=0 and unsigned(accepted)=6
      report "Six real-format Ethernet frames did not commit 3 add/delete pairs" severity failure;
    assert unsigned(seq)=7 and unsigned(issued)=6 and unsigned(rejected)=0
      report "Generated MoldUDP64 sequence or order commands wrong" severity failure;
    assert unsigned(frames)>=6 report "TX frame counter not advancing" severity failure;
    assert unsigned(seen)=6 and unsigned(ignored)=0 and msg_type=x"44"
      report "TX->book unexpected packet accounting or last ITCH type" severity failure;
    file_open(passfile,"HFT_V042_TX_TO_BOOK_PASS.flag",write_mode);
    write(ln,string'("PASS tb_hft_v042_tx_to_book: six physical-format packets / six committed ITCH events"));
    writeline(passfile,ln);file_close(passfile);
    report "PASS tb_hft_v042_tx_to_book" severity note;
    finish;
  end process;
end architecture;
