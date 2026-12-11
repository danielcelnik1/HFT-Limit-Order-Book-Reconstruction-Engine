-- SPDX-License-Identifier: MIT
-- Event log exact 64-entry retention, rollover, coherent scan and reset.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;
use std.textio.all;
entity tb_hft_v046_event_log is end entity;
architecture sim of tb_hft_v046_event_log is
 signal clk : std_logic := '0';
 signal rst,ce,bv,av : std_logic := '0';
 signal seq,bp,bq,ap,aq : std_logic_vector(31 downto 0) := (others=>'0');
 signal sym : std_logic_vector(15 downto 0) := (others=>'0');
 signal rbp,rbq,rap,raq,rs : std_logic_vector(31 downto 0);
 signal rid : std_logic_vector(15 downto 0);
 signal flags,idx : std_logic_vector(7 downto 0);
 signal count : std_logic_vector(31 downto 0);
begin
 clk <= not clk after 4 ns;
 dut : entity work.hft_v046_bbo_event_log
 generic map(G_HISTORY_BITS=>6)
 port map(clk=>clk,rst=>rst,commit_valid=>ce,commit_seq=>seq,
  commit_symbol=>sym,commit_bid_valid=>bv,commit_ask_valid=>av,
  commit_bid_price=>bp,commit_bid_qty=>bq,
  commit_ask_price=>ap,commit_ask_qty=>aq,
  scan_bid_price=>rbp,scan_bid_qty=>rbq,scan_ask_price=>rap,
  scan_ask_qty=>raq,scan_seq=>rs,scan_symbol=>rid,
  scan_flags=>flags,scan_index=>idx,event_count=>count);
 watchdog: process begin
   wait for 30 us;
   assert false report "Event-log watchdog timeout" severity failure;
   finish;
 end process;
 stimulus: process
   file pf : text;
   variable linebuf : line;
   variable k,slot,expected : natural;
   variable seen : std_logic_vector(63 downto 0);
 begin
   rst<='1';
   wait for 36 ns; wait until falling_edge(clk);rst<='0';
   for i in 1 to 80 loop
     wait until falling_edge(clk);
     ce<='1'; seq<=std_logic_vector(to_unsigned(i,32));
     sym<=std_logic_vector(to_unsigned(66+(i mod 3),16));
     bp<=std_logic_vector(to_unsigned(1000+i*10,32));
     bq<=std_logic_vector(to_unsigned(i+100,32));
     ap<=std_logic_vector(to_unsigned(2000+i*10,32));
     aq<=std_logic_vector(to_unsigned(i+200,32));
     if (i mod 2)=0 then bv<='1';av<='0'; else bv<='0';av<='1'; end if;
     wait until falling_edge(clk);ce<='0';
   end loop;
   wait until rising_edge(clk); wait for 1 ns;
   assert unsigned(count)=to_unsigned(80,32)
     report "Expected 80 retained-total events" severity failure;
   seen:=(others=>'0');
   for n in 0 to 140 loop
     wait until rising_edge(clk);wait for 1 ns;
     assert flags(7)='1' report "Full ring entry unexpectedly invalid" severity failure;
     slot:=to_integer(unsigned(idx));
     if slot < 16 then expected:=slot+65;
     else expected:=slot+1; end if;
     assert unsigned(rs)=to_unsigned(expected,32)
       report "Rollover sequence misassociated with scan slot" severity failure;
     assert unsigned(rid)=to_unsigned(66+(expected mod 3),16)
       report "Wrong stock ID at ring slot" severity failure;
     assert unsigned(rbp)=to_unsigned(1000+expected*10,32) and
            unsigned(rbq)=to_unsigned(expected+100,32) and
            unsigned(rap)=to_unsigned(2000+expected*10,32) and
            unsigned(raq)=to_unsigned(expected+200,32)
       report "Torn event record" severity failure;
     if (expected mod 2)=0 then
       assert flags(6 downto 5)="10" report "Wrong event-side flags" severity failure;
     else
       assert flags(6 downto 5)="01" report "Wrong event-side flags" severity failure;
     end if;
     seen(slot):='1';
   end loop;
   assert seen=(63 downto 0 => '1')
     report "Did not visit all 64 event rows" severity failure;
   wait until falling_edge(clk);rst<='1';
   wait until rising_edge(clk);wait for 1 ns;
   assert unsigned(count)=0 report "Counter reset failed" severity failure;
   wait until rising_edge(clk);wait for 1 ns;
   assert flags(7)='0' report "History valid after reset" severity failure;
   file_open(pf,"HFT_V046_EVENT_LOG_PASS.flag",write_mode);
   write(linebuf,string'("PASS tb_hft_v046_event_log 80 commits 64-slot wrap coherence reset"));
   writeline(pf,linebuf);file_close(pf);
   report "PASS tb_hft_v046_event_log" severity note;
   finish;
 end process;
end architecture;
