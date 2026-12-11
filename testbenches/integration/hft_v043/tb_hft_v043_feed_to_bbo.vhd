-- SPDX-License-Identifier: MIT
-- Actual generated J10A Ethernet frame bytes -> J10B MAC-AXIS boundary ->
-- IPv4/UDP/MoldUDP64/ITCH parser -> order-index; no vendor PHY simulation.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;
use std.textio.all;
entity tb_hft_v043_feed_to_bbo is end entity;
architecture sim of tb_hft_v043_feed_to_bbo is
  signal clk : std_logic := '0';signal rst : std_logic := '1';
  signal en : std_logic := '0';signal rd : std_logic := '1';
  signal data : std_logic_vector(7 downto 0);
  signal valid,last,user_err : std_logic;
  signal frames,bytes,txseq : std_logic_vector(31 downto 0);
  signal ready,fatal : std_logic;signal reason : std_logic_vector(3 downto 0);
  signal seen,accepted,ignored,msgs,issued,seq,last_id : std_logic_vector(31 downto 0);
  signal msg_type : std_logic_vector(7 downto 0);
  signal active,done,rejected,collisions,reused : std_logic_vector(31 downto 0);
  signal bbo_strobe,bid_valid,ask_valid : std_logic;
  signal bbo_sym : std_logic_vector(15 downto 0);
  signal bidp,bidq,askp,askq,bbo_seq,levels,fin,fout : std_logic_vector(31 downto 0);
  signal occ,high : std_logic_vector(7 downto 0);
begin
  clk <= not clk after 4 ns;
  gen:entity work.hft_v042_mold_tx
    generic map(G_GAP_CYCLES=>500)
    port map(clk=>clk,rst=>rst,enable=>en,tready=>rd,tdata=>data,
      tvalid=>valid,tlast=>last,tuser=>user_err,
      frames_sent=>frames,bytes_sent=>bytes,next_seq_low=>txseq);
  dut:entity work.hft_v043_feed_book
    port map(clk=>clk,rst=>rst,rx_tdata=>data,
      rx_tvalid=>(valid and rd),rx_tlast=>last,rx_tuser=>user_err,
      feed_ready=>ready,feed_fatal=>fatal,fatal_reason=>reason,
      packets_seen=>seen,packets_accepted=>accepted,packets_ignored=>ignored,
      itch_messages=>msgs,commands_issued=>issued,next_sequence_low=>seq,
      last_order_id_low=>last_id,last_itch_type=>msg_type,
      active_orders=>active,completed_ops=>done,rejected_ops=>rejected,
      collisions=>collisions,reused_slots=>reused,
      bbo_snapshot_valid=>bbo_strobe,bbo_symbol=>bbo_sym,
      bid_valid=>bid_valid,ask_valid=>ask_valid,
      best_bid_price=>bidp,best_bid_qty=>bidq,
      best_ask_price=>askp,best_ask_qty=>askq,
      bbo_sequence=>bbo_seq,bbo_levels=>levels,
      fifo_frames_in=>fin,fifo_frames_out=>fout,
      fifo_occupancy=>occ,fifo_high_watermark=>high);
  stimulus : process
    file passfile : text;variable ln : line;
  begin
    wait for 50 ns;wait until falling_edge(clk);rst <= '0';
    for i in 0 to 3000 loop
      wait until rising_edge(clk);exit when ready='1';
      if i=3000 then assert false report "Initialization timeout" severity failure;end if;
    end loop;
    wait until falling_edge(clk);en<='1';
    for i in 0 to 120000 loop
      wait until rising_edge(clk);
      assert fatal='0' report "Generator->parser fatal " & to_hstring(reason) severity failure;
      exit when unsigned(done)=6 and unsigned(bbo_seq)=6 and unsigned(accepted)=6;
      if i=120000 then assert false report "TX->book timeout" severity failure;end if;
    end loop;
    assert unsigned(done)=6 and unsigned(active)=0 and unsigned(accepted)=6
      report "Six real-format Ethernet frames did not commit 3 add/delete pairs" severity failure;
    assert unsigned(seq)=7 and unsigned(issued)=6 and unsigned(rejected)=0
      report "Generated MoldUDP64 sequence or order commands wrong" severity failure;
    assert unsigned(frames)>=6 report "TX frame counter not advancing" severity failure;
    assert unsigned(bbo_seq)=6 and unsigned(levels)=0 and
           bid_valid='0' and ask_valid='0'
      report "BBO did not atomically commit all six A/D orders" severity failure;
    assert unsigned(fin)>=6 and unsigned(fout)>=6 and unsigned(high)>0
      report "Frame FIFO did not capture/replay packets" severity failure;
    file_open(passfile,"HFT_V043_FEED_BBO_PASS.flag",write_mode);
    write(ln,string'("PASS tb_hft_v043_feed_to_bbo: six physical-format packets / six committed ITCH events"));
    writeline(passfile,ln);file_close(passfile);
    report "PASS tb_hft_v043_feed_to_bbo" severity note;
    finish;
  end process;
end architecture;
