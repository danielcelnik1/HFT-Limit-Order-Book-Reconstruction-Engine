-- SPDX-License-Identifier: MIT
-- v0.4.8 256-slot real-speed index / BBO cache / tombstone / alias tests.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;
use std.textio.all;
entity tb_hft_v048r2_fastpath is end;
architecture sim of tb_hft_v048r2_fastpath is
  signal clk:std_logic:='0'; signal rst:std_logic:='1';
  signal inv:std_logic:='0'; signal ready,done,bad,fatal,init,snap:std_logic;
  signal sym,bsym:std_logic_vector(15 downto 0):=(others=>'0');
  signal side,remove_req,close_old,add:std_logic:='0';
  signal rp,rq,ap,aq,bp,bq,sp,sq,seq,occ:std_logic_vector(31 downto 0):=(others=>'0');
  signal bv,av:std_logic; signal reason:std_logic_vector(3 downto 0);
  signal class_valid, class_fast, class_fallback : std_logic;
  signal fast_checked:natural:=0; signal fallback_checked:natural:=0;
begin
  clk<=not clk after 4 ns;
  dut:entity work.hft_v048r2_level_book generic map(G_LEVEL_BITS=>8)
  port map(clk=>clk,rst=>rst,init_done=>init,in_valid=>inv,in_ready=>ready,
    in_error=>'0',in_symbol=>sym,in_side=>side,in_remove=>remove_req,
    in_remove_price=>rp,in_remove_qty=>rq,in_remove_order=>close_old,
    in_add=>add,in_add_price=>ap,in_add_qty=>aq,in_add_order=>add,
    done_valid=>done,done_error=>bad,fatal=>fatal,fatal_reason=>reason,
    bbo_snapshot_valid=>snap,bbo_symbol=>bsym,bid_valid=>bv,ask_valid=>av,
    best_bid_price=>bp,best_bid_qty=>bq,best_ask_price=>sp,best_ask_qty=>sq,
    snapshot_sequence=>seq,occupied_levels=>occ,
    perf_path_valid=>class_valid,perf_path_fast=>class_fast,
    perf_path_fallback=>class_fallback);
  watchdog:process begin wait for 4 ms;
    assert false report "v048 fastpath watchdog" severity failure; finish; end process;
  stimulus:process
    procedure trade(constant stock:natural;constant s:std_logic;
      constant r:std_logic;constant rprice,rqty:natural;
      constant close_it:std_logic;constant a:std_logic;
      constant aprice,aqty:natural;
      constant want_bv,want_av:std_logic;
      constant want_bp,want_bq,want_ap,want_aq,want_levels:natural;
      constant max_cycles:natural;constant fast_case:boolean) is
      variable found:boolean:=false;
    begin
      wait until falling_edge(clk);
      assert ready='1' report "Not ready" severity failure;
      sym<=std_logic_vector(to_unsigned(stock,16));side<=s;
      remove_req<=r;close_old<=close_it;
      rp<=std_logic_vector(to_unsigned(rprice,32));rq<=std_logic_vector(to_unsigned(rqty,32));
      add<=a;ap<=std_logic_vector(to_unsigned(aprice,32));aq<=std_logic_vector(to_unsigned(aqty,32));
      inv<='1';wait until falling_edge(clk);inv<='0';
      for k in 0 to max_cycles loop
        wait until rising_edge(clk);wait for 1 ns;
        assert fatal='0' and bad='0' report "Unexpected indexed book poison" severity failure;
        if done='1' then found:=true;exit;end if;
      end loop;
      assert found report "Indexed BBO latency exceeded bound" severity failure;
      assert class_valid='1' report "Missing path classification strobe" severity failure;
      if fast_case then
        assert class_fast='1' and class_fallback='0' report "Wrong FAST classification" severity failure;
      else
        assert class_fast='0' and class_fallback='1' report "Wrong FALLBACK classification" severity failure;
      end if;
      assert snap='1' and bsym=std_logic_vector(to_unsigned(stock,16))
        report "Missing/wrong BBO commit" severity failure;
      assert bv=want_bv and av=want_av report "BBO validity wrong" severity failure;
      if want_bv='1' then
        assert unsigned(bp)=to_unsigned(want_bp,32) and unsigned(bq)=to_unsigned(want_bq,32)
          report "Wrong best bid" severity failure;
      end if;
      if want_av='1' then
        assert unsigned(sp)=to_unsigned(want_ap,32) and unsigned(sq)=to_unsigned(want_aq,32)
          report "Wrong best ask" severity failure;
      end if;
      assert unsigned(occ)=to_unsigned(want_levels,32) report "Wrong level occupancy" severity failure;
      if fast_case then fast_checked<=fast_checked+1;
      else fallback_checked<=fallback_checked+1;end if;
    end procedure;
    file f:text;variable l:line;
  begin
    wait for 30 ns;wait until falling_edge(clk);rst<='0';
    for i in 0 to 300 loop wait until falling_edge(clk);exit when init='1';end loop;
    assert init='1' report "Init failed" severity failure;
    trade(66,'0','0',0,0,'0','1',1000,10,'1','0',1000,10,0,0,1,600,false);
    trade(66,'0','0',0,0,'0','1',1100,8,'1','0',1100,8,0,0,2,80,true);
    trade(66,'0','0',0,0,'0','1',900,7,'1','0',1100,8,0,0,3,80,true);
    trade(66,'0','0',0,0,'0','1',1100,4,'1','0',1100,12,0,0,3,80,true);
    trade(66,'0','1',1100,4,'1','0',0,0,'1','0',1100,8,0,0,3,80,true);
    trade(66,'0','1',1100,8,'1','0',0,0,'1','0',1000,10,0,0,2,600,false);
    trade(66,'0','0',0,0,'0','1',1200,5,'1','0',1200,5,0,0,3,80,true);
    trade(66,'0','1',1200,2,'0','0',0,0,'1','0',1200,3,0,0,3,80,true);
    trade(66,'0','1',1200,3,'1','1',950,3,'1','0',1000,10,0,0,3,600,false);
    -- Stock 130 has the SAME cache index as 66: require tag verification.
    trade(130,'0','0',0,0,'0','1',2000,2,'1','0',2000,2,0,0,4,600,false);
    trade(66,'0','0',0,0,'0','1',1300,1,'1','0',1300,1,0,0,5,600,false);
    trade(66,'1','0',0,0,'0','1',1600,11,'1','1',1300,1,1600,11,6,80,true);
    trade(66,'1','0',0,0,'0','1',1500,9,'1','1',1300,1,1500,9,7,80,true);
    trade(66,'1','1',1500,9,'1','1',1500,7,'1','1',1300,1,1500,7,7,80,true);
    wait until falling_edge(clk);
    assert fast_checked=9 and fallback_checked=5 report "Expected fast/fallback coverage" severity failure;
    assert unsigned(seq)=to_unsigned(14,32) report "Unexpected commit sequence" severity failure;
    file_open(f,"HFT_V048R2_FASTPATH_PASS.flag",write_mode);
    write(l,string'("PASS tb_hft_v048r2_fastpath cases=14 fast=9 fallback=5"));
    writeline(f,l);file_close(f);
    report "PASS tb_hft_v048r2_fastpath cases=14" severity note;finish;
  end process;
end architecture;
