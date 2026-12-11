-- SPDX-License-Identifier: MIT
-- Fatal resource-exhaustion and aggregate-quantity overflow test.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;
use std.textio.all;
entity tb_hft_v043_bbo_limits is end entity;
architecture sim of tb_hft_v043_bbo_limits is
  signal clk:std_logic:='0';signal rst:std_logic:='1';
  signal inv,ready,init,done,bad,fatal,snap,bv,av:std_logic:='0';
  signal reason:std_logic_vector(3 downto 0);
  signal price,qty,bp,bq,ap,aq,seq,occ:std_logic_vector(31 downto 0):=(others=>'0');
  signal sym:std_logic_vector(15 downto 0):=(others=>'0');
begin
  -- Independent, finite simulation watchdog. Reached only on hang/deadlock.
  watchdog : process
  begin
    wait for 1 ms;
    assert false report "HFT_V043_WATCHDOG_FAIL tb_hft_v043_bbo_limits after 1 ms" severity failure;
    finish;
  end process;
  clk<=not clk after 4 ns;
  dut:entity work.hft_v043_level_book generic map(G_LEVEL_BITS=>2)
    port map(clk=>clk,rst=>rst,init_done=>init,
      in_valid=>inv,in_ready=>ready,in_error=>'0',in_symbol=>x"0001",in_side=>'0',
      in_remove=>'0',in_remove_price=>x"00000000",in_remove_qty=>x"00000000",in_remove_order=>'0',
      in_add=>'1',in_add_price=>price,in_add_qty=>qty,in_add_order=>'1',
      done_valid=>done,done_error=>bad,fatal=>fatal,fatal_reason=>reason,
      bbo_snapshot_valid=>snap,bbo_symbol=>sym,bid_valid=>bv,ask_valid=>av,
      best_bid_price=>bp,best_bid_qty=>bq,best_ask_price=>ap,best_ask_qty=>aq,
      snapshot_sequence=>seq,occupied_levels=>occ);
  process
    procedure add_one (constant p: natural; constant q: std_logic_vector(31 downto 0);
                       constant want_fail:boolean) is
      variable finished:boolean:=false;
    begin
      wait until falling_edge(clk);
      assert ready='1' report "Limit test level engine not ready" severity failure;
      price<=std_logic_vector(to_unsigned(p,32));qty<=q;inv<='1';
      wait until falling_edge(clk);inv<='0';
      for i in 0 to 80 loop
        wait until rising_edge(clk);wait for 1 ns;
        if done='1' then finished:=true;exit;end if;
      end loop;
      assert finished report "Limit test commit timeout" severity failure;
      if want_fail then
        assert bad='1' and fatal='1' and reason=x"2" and snap='0'
          report "Capacity/quantity overflow did not fail closed" severity failure;
      else
        assert bad='0' and fatal='0' and snap='1'
          report "Valid level add rejected" severity failure;
      end if;
    end procedure;
    file f:text;variable l:line;
  begin
    wait for 32 ns;wait until falling_edge(clk);rst<='0';
    for i in 0 to 10 loop wait until falling_edge(clk);exit when init='1';end loop;
    assert init='1' report "Limit engine did not initialize" severity failure;
    for k in 1 to 4 loop add_one(100+k,x"00000001",false);end loop;
    assert unsigned(occ)=4 and unsigned(seq)=4 severity failure;
    add_one(105,x"00000001",true);
    for i in 1 to 5 loop wait until rising_edge(clk); end loop;
    assert fatal='1' and done='0' and snap='0'
      report "Fatal capacity failure did not remain latched" severity failure;
    assert unsigned(seq)=4 report "Fatal transaction emitted invalid quote" severity failure;
    wait until falling_edge(clk);rst<='1';
    wait until falling_edge(clk);rst<='0';
    for i in 0 to 10 loop wait until falling_edge(clk);exit when init='1';end loop;
    assert init='1' report "Limit engine failed to reinitialize after reset" severity failure;
    add_one(200,x"FFFFFFFE",false);
    add_one(200,x"00000003",true);
    assert unsigned(seq)=1 report "Overflow transaction was published" severity failure;
    file_open(f,"HFT_V043_BBO_LIMITS_PASS.flag",write_mode);
    write(l,string'("PASS tb_hft_v043_bbo_limits cases=capacity,qty_overflow"));
    writeline(f,l);file_close(f);
    report "PASS tb_hft_v043_bbo_limits" severity note;
    finish;
  end process;
end architecture;
