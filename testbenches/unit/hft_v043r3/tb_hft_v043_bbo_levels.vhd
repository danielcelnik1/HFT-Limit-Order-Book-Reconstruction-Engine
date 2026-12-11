-- SPDX-License-Identifier: MIT
-- Directed atomic price-level and BBO multi-symbol accounting VHDL-2008.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;
use std.textio.all;
entity tb_hft_v043_bbo_levels is end entity;
architecture sim of tb_hft_v043_bbo_levels is
  signal clk : std_logic := '0';
  signal rst, inv : std_logic := '1';
  signal ready, done, bad, fatal, init, snap : std_logic;
  signal err : std_logic_vector(3 downto 0);
  signal sym, b_sym : std_logic_vector(15 downto 0) := (others=>'0');
  signal side, remove_req, rem_order, add, add_order, b_valid, a_valid : std_logic := '0';
  signal rp,rq,ap,aq,bp,bq,sp,sq,seq,occ : std_logic_vector(31 downto 0) := (others=>'0');
  signal tested : natural := 0;
begin
  -- Independent, finite simulation watchdog. Reached only on hang/deadlock.
  watchdog : process
  begin
    wait for 1 ms;
    assert false report "HFT_V043_WATCHDOG_FAIL tb_hft_v043_bbo_levels after 1 ms" severity failure;
    finish;
  end process;
  clk <= not clk after 4 ns;
  dut:entity work.hft_v043_level_book generic map(G_LEVEL_BITS=>3)
    port map(clk=>clk,rst=>rst,init_done=>init,
      in_valid=>inv,in_ready=>ready,in_error=>'0',in_symbol=>sym,in_side=>side,
      in_remove=>remove_req,in_remove_price=>rp,in_remove_qty=>rq,in_remove_order=>rem_order,
      in_add=>add,in_add_price=>ap,in_add_qty=>aq,in_add_order=>add_order,
      done_valid=>done,done_error=>bad,fatal=>fatal,fatal_reason=>err,
      bbo_snapshot_valid=>snap,bbo_symbol=>b_sym,
      bid_valid=>b_valid,ask_valid=>a_valid,
      best_bid_price=>bp,best_bid_qty=>bq,best_ask_price=>sp,best_ask_qty=>sq,
      snapshot_sequence=>seq,occupied_levels=>occ);
  stimulus:process
    procedure trade (constant symbol_id : natural; constant s : std_logic;
      constant do_rem, close_old : std_logic; constant old_price, old_qty : natural;
      constant do_add : std_logic; constant new_price, new_qty : natural;
      constant want_bvalid, want_avalid : std_logic;
      constant want_bp, want_bq, want_ap, want_aq, want_occupancy : natural) is
      variable committed : boolean := false;
    begin
      wait until falling_edge(clk);
      assert ready='1' report "Level engine busy before transaction" severity failure;
      sym<=std_logic_vector(to_unsigned(symbol_id,16)); side<=s;
      remove_req<=do_rem; rem_order<=close_old;
      rp<=std_logic_vector(to_unsigned(old_price,32));rq<=std_logic_vector(to_unsigned(old_qty,32));
      add<=do_add; add_order<=do_add;
      ap<=std_logic_vector(to_unsigned(new_price,32));aq<=std_logic_vector(to_unsigned(new_qty,32));
      inv<='1';
      wait until falling_edge(clk); inv<='0';
      for i in 0 to 250 loop
        wait until rising_edge(clk); wait for 1 ns;
        assert fatal='0' and bad='0' report "Unexpected level failure " & to_hstring(err) severity failure;
        if done='1' then
          assert snap='1' report "Missing atomic quote pulse" severity failure;
          committed:=true; exit;
        end if;
      end loop;
      assert committed report "Level commit timed out" severity failure;
      assert b_sym=std_logic_vector(to_unsigned(symbol_id,16)) report "Wrong quote symbol" severity failure;
      assert b_valid=want_bvalid and a_valid=want_avalid report "Wrong quote side-valid flags" severity failure;
      if want_bvalid='0' then
        assert bp=x"00000000" and bq=x"00000000"
          report "Invalid bid side retains a nonzero stale quote" severity failure;
      end if;
      if want_avalid='0' then
        assert sp=x"00000000" and sq=x"00000000"
          report "Invalid ask side retains a nonzero stale quote" severity failure;
      end if;
      if want_bvalid='1' then
        assert unsigned(bp)=to_unsigned(want_bp,32) and unsigned(bq)=to_unsigned(want_bq,32)
          report "Wrong best bid/aggregate qty" severity failure;
      end if;
      if want_avalid='1' then
        assert unsigned(sp)=to_unsigned(want_ap,32) and unsigned(sq)=to_unsigned(want_aq,32)
          report "Wrong best ask/aggregate qty" severity failure;
      end if;
      assert unsigned(occ)=to_unsigned(want_occupancy,32) report "Wrong occupied-level count" severity failure;
      assert unsigned(seq)=to_unsigned(tested+1,32)
        report "BBO sequence incremented zero/multiple times" severity failure;
      tested<=tested+1;
      wait until falling_edge(clk);
    end procedure;
    file f:text;variable l:line;
  begin
    inv<='0'; wait for 30 ns; wait until falling_edge(clk);rst<='0';
    for i in 0 to 20 loop wait until falling_edge(clk);exit when init='1';end loop;
    assert init='1' report "BRAM reset initialization timeout" severity failure;
    trade(1,'0','0','0',0,0,'1',100,10,'1','0',100,10,0,0,1);
    trade(1,'0','0','0',0,0,'1',101,20,'1','0',101,20,0,0,2);
    trade(1,'0','0','0',0,0,'1',101,30,'1','0',101,50,0,0,2);
    trade(1,'1','0','0',0,0,'1',105,12,'1','1',101,50,105,12,3);
    trade(1,'1','0','0',0,0,'1',104,8,'1','1',101,50,104,8,4);
    trade(1,'0','1','0',101,15,'0',0,0,'1','1',101,35,104,8,4);
    trade(1,'0','1','1',101,5,'0',0,0,'1','1',101,30,104,8,4);
    trade(1,'0','1','1',101,30,'0',0,0,'1','1',100,10,104,8,3);
    trade(1,'1','1','1',105,12,'1',103,9,'1','1',100,10,103,9,3);
    trade(1,'1','1','1',104,8,'1',104,7,'1','1',100,10,103,9,3);
    trade(2,'0','0','0',0,0,'1',200,4,'1','0',200,4,0,0,4);
    trade(1,'1','1','1',103,9,'0',0,0,'1','1',100,10,104,7,3);
    trade(1,'1','1','1',104,7,'0',0,0,'1','0',100,10,0,0,2);
    trade(1,'0','1','1',100,10,'0',0,0,'0','0',0,0,0,0,1);
    trade(2,'0','1','1',200,4,'0',0,0,'0','0',0,0,0,0,0);
    assert tested=15 report "Not all BBO cases exercised" severity failure;
    assert unsigned(seq)=to_unsigned(15,32) report "Quote sequence not continuous" severity failure;
    file_open(f,"HFT_V043_BBO_LEVELS_PASS.flag",write_mode);
    write(l,string'("PASS tb_hft_v043_bbo_levels cases=15"));writeline(f,l);file_close(f);
    report "PASS tb_hft_v043_bbo_levels cases=15" severity note;
    finish;
  end process;
end architecture;
