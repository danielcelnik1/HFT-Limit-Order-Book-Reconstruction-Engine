-- SPDX-License-Identifier: MIT
-- v0.4.8 full 256 price-level slot allocation, tombstone reuse and fail closed.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;
use std.textio.all;
entity tb_hft_v048r2_full_levels is end;
architecture sim of tb_hft_v048r2_full_levels is
  signal clk:std_logic:='0';signal rst:std_logic:='1';signal inv:std_logic:='0';
  signal ready,done,bad,fatal,init,snap,bv,av:std_logic;
  signal sym,bsym:std_logic_vector(15 downto 0):=x"0042";
  signal side,remove_req,close_old,add:std_logic:='0';
  signal rp,rq,ap,aq,bp,bq,sp,sq,seq,occ:std_logic_vector(31 downto 0):=(others=>'0');
  signal class_valid, class_fast, class_fallback : std_logic;
  signal reason:std_logic_vector(3 downto 0);
begin
  clk<=not clk after 4 ns;
  dut:entity work.hft_v048r2_level_book generic map(G_LEVEL_BITS=>8)
  port map(clk=>clk,rst=>rst,init_done=>init,in_valid=>inv,in_ready=>ready,in_error=>'0',
  in_symbol=>sym,in_side=>side,in_remove=>remove_req,in_remove_price=>rp,in_remove_qty=>rq,
  in_remove_order=>close_old,in_add=>add,in_add_price=>ap,in_add_qty=>aq,
  in_add_order=>add,done_valid=>done,done_error=>bad,fatal=>fatal,fatal_reason=>reason,
  bbo_snapshot_valid=>snap,bbo_symbol=>bsym,bid_valid=>bv,ask_valid=>av,
  best_bid_price=>bp,best_bid_qty=>bq,best_ask_price=>sp,best_ask_qty=>sq,
  snapshot_sequence=>seq,occupied_levels=>occ,
  perf_path_valid=>class_valid,perf_path_fast=>class_fast,
  perf_path_fallback=>class_fallback);
  watchdog:process begin wait for 6 ms;
    assert false report "256-level capacity watchdog" severity failure; finish; end process;
  stimulus:process
    procedure update(constant r:std_logic;constant rprice:natural;
      constant a:std_logic;constant aprice:natural;
      constant expect_error:boolean) is
      variable found:boolean:=false;
    begin
      wait until falling_edge(clk);
      assert ready='1' report "Premature book not-ready" severity failure;
      remove_req<=r;close_old<=r;
      rp<=std_logic_vector(to_unsigned(rprice,32));
      rq<=std_logic_vector(to_unsigned(1,32));
      add<=a;ap<=std_logic_vector(to_unsigned(aprice,32));
      aq<=std_logic_vector(to_unsigned(1,32));inv<='1';
      wait until falling_edge(clk);inv<='0';
      for i in 0 to 2000 loop
        wait until rising_edge(clk);wait for 1 ns;
        if done='1' then found:=true;exit;end if;
      end loop;
      assert found report "Bounded hash probe did not complete" severity failure;
      if expect_error then
        assert class_valid='0' and class_fast='0' and class_fallback='0'
          report "Failed event classified as committed" severity failure;
        assert bad='1' and fatal='1' and snap='0' report "Expected fail-closed overflow" severity failure;
      else
        assert class_valid='1' and (class_fast xor class_fallback)='1'
          report "Successful event missing one-hot path pulse" severity failure;
        assert bad='0' and fatal='0' and snap='1' report "Unexpected indexed book failure" severity failure;
      end if;
    end procedure;
    file f:text;variable l:line;
  begin
    wait for 30 ns;wait until falling_edge(clk);rst<='0';
    for i in 0 to 300 loop wait until falling_edge(clk);exit when init='1';end loop;
    assert init='1' report "Init failed" severity failure;
    for i in 0 to 255 loop
      update('0',0,'1',100000+i,false);
      assert unsigned(occ)=to_unsigned(i+1,32) report "Capacity level count wrong" severity failure;
      assert bv='1' and unsigned(bp)=to_unsigned(100000+i,32)
        report "Wrong best at capacity" severity failure;
    end loop;
    update('1',100050,'0',0,false);
    assert unsigned(occ)=to_unsigned(255,32) report "Deletion did not release level" severity failure;
    update('0',0,'1',99999,false);
    assert unsigned(occ)=to_unsigned(256,32) report "Tombstone not reused" severity failure;
    assert unsigned(bp)=to_unsigned(100255,32) report "Tombstone damaged best price" severity failure;
    update('0',0,'1',200000,true);
    assert unsigned(seq)=to_unsigned(258,32) report "Overflow mutated quote sequence" severity failure;
    file_open(f,"HFT_V048R2_FULL_LEVELS_PASS.flag",write_mode);
    write(l,string'("PASS tb_hft_v048r2_full_levels levels=256 overflow=failclosed"));
    writeline(f,l);file_close(f);
    report "PASS tb_hft_v048r2_full_levels" severity note;finish;
  end process;
end architecture;
