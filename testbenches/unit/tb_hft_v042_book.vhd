-- SPDX-License-Identifier: MIT
-- All seven supported ITCH order operations + multi-message MoldUDP64,
-- a non-book message, UDP checksums, heartbeat, and 1024-slot real index.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;
use std.textio.all;
use work.hft_v042_vectors_pkg.all;

entity tb_hft_v042_book is end entity;
architecture sim of tb_hft_v042_book is
  signal clk : std_logic := '0';
  signal rst : std_logic := '1';
  signal data : std_logic_vector(7 downto 0) := (others => '0');
  signal valid, last, user_err : std_logic := '0';
  signal ready, fatal : std_logic;
  signal reason : std_logic_vector(3 downto 0);
  signal seen, accepted, ignored, msgs, issued, seq, last_id : std_logic_vector(31 downto 0);
  signal msg_type : std_logic_vector(7 downto 0);
  signal active, done, rejected, collisions, reused : std_logic_vector(31 downto 0);
begin
  clk <= not clk after 4 ns;
  dut : entity work.hft_v042_feed_book
    port map(clk=>clk,rst=>rst,rx_tdata=>data,rx_tvalid=>valid,
      rx_tlast=>last,rx_tuser=>user_err,
      feed_ready=>ready,feed_fatal=>fatal,fatal_reason=>reason,
      packets_seen=>seen,packets_accepted=>accepted,packets_ignored=>ignored,
      itch_messages=>msgs,commands_issued=>issued,next_sequence_low=>seq,
      last_order_id_low=>last_id,last_itch_type=>msg_type,
      active_orders=>active,completed_ops=>done,rejected_ops=>rejected,
      collisions=>collisions,reused_slots=>reused);
  stimulus : process
    procedure send(constant payload : in t_bytes) is
    begin
      for i in payload'range loop
        wait until falling_edge(clk);
        valid <= '1'; data <= payload(i);
        if i=payload'high then last <= '1'; else last <= '0'; end if;
      end loop;
      wait until falling_edge(clk);
      valid <= '0'; last <= '0'; data <= (others => '0');
    end procedure;
    procedure expect_packet(n : natural) is
    begin
      for k in 0 to 20000 loop
        wait until rising_edge(clk);
        assert fatal = '0' report "Unexpected parser fatal reason=" & to_hstring(reason) severity failure;
        exit when unsigned(accepted) = to_unsigned(n,32);
        if k=20000 then assert false report "Parser timeout" severity failure; end if;
      end loop;
    end procedure;
    file passfile : text;
    variable ln : line;
  begin
    wait for 50 ns; wait until falling_edge(clk); rst <= '0';
    for k in 0 to 3000 loop
      wait until rising_edge(clk);
      exit when ready = '1';
      if k=3000 then assert false report "Index init timeout" severity failure; end if;
    end loop;
    send(C_PKT_A); expect_packet(1);
    assert unsigned(active)=1 and unsigned(done)=1 report "A wrong counters" severity failure;
    send(C_PKT_X); expect_packet(2);
    assert unsigned(active)=1 and unsigned(done)=2 report "X wrong counters" severity failure;
    send(C_PKT_E); expect_packet(3);
    assert unsigned(active)=0 and unsigned(done)=3 report "E wrong counters" severity failure;
    send(C_PKT_A2); expect_packet(4);
    send(C_PKT_U); expect_packet(5);
    send(C_PKT_D); expect_packet(6);
    assert unsigned(active)=0 report "Replace/delete left an order" severity failure;
    send(C_PKT_F); expect_packet(7);
    send(C_PKT_C); expect_packet(8);
    assert unsigned(active)=0 report "Full price-exec failed" severity failure;
    send(C_PKT_MULTI); expect_packet(9);
    assert unsigned(active)=0 report "Two-message packet left an order" severity failure;
    send(C_PKT_NONBOOK); expect_packet(10);
    send(C_PKT_HEARTBEAT); expect_packet(11);
    assert unsigned(msgs)=11 and unsigned(issued)=10 and unsigned(done)=10
      report "ITCH message/command counts incorrect" severity failure;
    assert unsigned(seq)=12 and unsigned(active)=0 and unsigned(rejected)=0
      report "Final order-index or Mold sequencing incorrect" severity failure;
    assert unsigned(seen)=11 and unsigned(accepted)=11 and unsigned(ignored)=0
      report "Packet counters incorrect" severity failure;
    assert unsigned(reused)>0 report "Expected record slot recycling" severity failure;
    assert fatal='0' report "Unexpected fatal at finish" severity failure;
    file_open(passfile,"HFT_V042_BOOK_PASS.flag",write_mode);
    write(ln,string'("PASS tb_hft_v042_book 11 packets 11 ITCH messages 10 commits, BBO not implemented"));
    writeline(passfile,ln); file_close(passfile);
    report "PASS tb_hft_v042_book" severity note;
    finish;
  end process;
end architecture;
