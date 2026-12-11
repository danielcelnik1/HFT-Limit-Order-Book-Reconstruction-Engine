-- SPDX-License-Identifier: MIT
-- VHDL-2008 verification of registered, coherent, per-stock diagnostic readout.
-- All stimulus changes on falling clock edges; samples taken after rising edges.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;
use std.textio.all;
entity tb_hft_v045_snapshot_bank is end entity;
architecture sim of tb_hft_v045_snapshot_bank is
  signal clk : std_logic := '0';
  signal rst : std_logic := '1';
  signal commit_valid : std_logic := '0';
  signal commit_symbol : std_logic_vector(15 downto 0) := (others=>'0');
  signal cbv,cav : std_logic := '0';
  signal cbp,cbq,cap,caq,cseq : std_logic_vector(31 downto 0) := (others=>'0');
  signal sid : std_logic_vector(15 downto 0);
  signal bp,bq,ap,aq,last_seq,updates : std_logic_vector(31 downto 0);
  signal flags : std_logic_vector(7 downto 0);
begin
  clk <= not clk after 4 ns;
  dut: entity work.hft_v045_bbo_snapshot_bank
    port map(clk=>clk,rst=>rst,commit_valid=>commit_valid,
      commit_symbol=>commit_symbol,commit_bid_valid=>cbv,commit_ask_valid=>cav,
      commit_bid_price=>cbp,commit_bid_qty=>cbq,
      commit_ask_price=>cap,commit_ask_qty=>caq,commit_seq=>cseq,
      scan_symbol=>sid,scan_bid_price=>bp,scan_bid_qty=>bq,
      scan_ask_price=>ap,scan_ask_qty=>aq,
      scan_last_seq=>last_seq,scan_updates=>updates,scan_flags=>flags);
  watchdog: process
  begin
    wait for 12 us;
    assert false report "SNAPSHOT BANK WATCHDOG" severity failure;
    finish;
  end process;
  stimulus: process
    file f : text;
    variable ln : line;
    procedure commit(
      constant id : std_logic_vector(15 downto 0);
      constant valid_b,valid_a : std_logic;
      constant p_b,q_b,p_a,q_a : natural;
      constant seq : natural) is
    begin
      wait until falling_edge(clk);
      commit_symbol<=id;cbv<=valid_b;cav<=valid_a;
      cbp<=std_logic_vector(to_unsigned(p_b,32));
      cbq<=std_logic_vector(to_unsigned(q_b,32));
      cap<=std_logic_vector(to_unsigned(p_a,32));
      caq<=std_logic_vector(to_unsigned(q_a,32));
      cseq<=std_logic_vector(to_unsigned(seq,32));
      commit_valid<='1';
      wait until falling_edge(clk);
      commit_valid<='0';
    end procedure;
    procedure expect_row(
      constant id : std_logic_vector(15 downto 0);
      constant valid_b,valid_a : std_logic;
      constant p_b,q_b,p_a,q_a : natural;
      constant seq, count : natural) is
      variable found : boolean := false;
    begin
      for n in 0 to 11 loop
        wait until rising_edge(clk);wait for 1 ns;
        if sid=id and unsigned(last_seq)=to_unsigned(seq,32) then
          assert flags(2)='1' and flags(1)=valid_b and flags(0)=valid_a
            report "Stock validity flags incorrect" severity failure;
          assert unsigned(bp)=to_unsigned(p_b,32) and
                 unsigned(bq)=to_unsigned(q_b,32) and
                 unsigned(ap)=to_unsigned(p_a,32) and
                 unsigned(aq)=to_unsigned(q_a,32)
            report "Stock-local quote torn or incorrect" severity failure;
          assert unsigned(updates)=to_unsigned(count,32)
            report "Independent per-stock update count incorrect" severity failure;
          found:=true;exit;
        end if;
      end loop;
      assert found report "Selected stock row/sequence never observed" severity failure;
    end procedure;
  begin
    wait for 45 ns;wait until falling_edge(clk);rst<='0';
    -- Interleaved, back-to-back commits. No stock may overwrite another.
    commit(x"0042",'1','0',1925000,100,0,0,1);
    commit(x"0043",'1','1',3502000,110,3503000,160,2);
    commit(x"0044",'0','1',0,0,1252000,170,3);
    commit(x"0042",'1','1',1925500,200,1926000,150,4);
    expect_row(x"0042",'1','1',1925500,200,1926000,150,4,2);
    expect_row(x"0043",'1','1',3502000,110,3503000,160,2,1);
    expect_row(x"0044",'0','1',0,0,1252000,170,3,1);
    commit(x"0042",'0','0',0,0,0,0,5);
    expect_row(x"0042",'0','0',0,0,0,0,5,3);
    expect_row(x"0043",'1','1',3502000,110,3503000,160,2,1);
    -- Unknown IDs are rejected by the monitor bank with a sticky flag.
    commit(x"BEEF",'1','0',123,1,0,0,6);
    for n in 0 to 5 loop
      wait until rising_edge(clk);wait for 1 ns;
    end loop;
    assert flags(7)='1' report "Unknown ID not sticky" severity failure;
    -- Reset recovery: no prior stock value may persist.
    wait until falling_edge(clk);rst<='1';
    wait until rising_edge(clk);wait for 1 ns;
    assert bp=x"00000000" and bq=x"00000000" and
           ap=x"00000000" and aq=x"00000000" and
           last_seq=x"00000000" and updates=x"00000000" and flags=x"00"
      report "Reset did not clear registered snapshot outputs" severity failure;
    wait until falling_edge(clk);rst<='0';
    commit(x"0044",'1','0',1251500,90,0,0,7);
    expect_row(x"0044",'1','0',1251500,90,0,0,7,1);
    file_open(f,"HFT_V045_SNAPSHOT_BANK_PASS.flag",write_mode);
    write(ln,string'("PASS tb_hft_v045_snapshot_bank interleaved coherent registered rows unknown-ID reset"));
    writeline(f,ln);file_close(f);
    report "PASS tb_hft_v045_snapshot_bank" severity note;
    finish;
  end process;
end architecture;
