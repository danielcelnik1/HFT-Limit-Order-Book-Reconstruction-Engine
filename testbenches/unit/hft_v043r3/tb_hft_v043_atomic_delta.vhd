-- SPDX-License-Identifier: MIT
-- Standalone v0.4.3 price-delta contract test. VHDL-2008.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use std.env.all;

entity tb_hft_v043_atomic_delta is end entity;
architecture sim of tb_hft_v043_atomic_delta is
  signal clk : std_logic := '0';
  signal rst : std_logic := '1';
  signal in_valid, in_ready : std_logic := '0';
  signal in_status, in_opcode : std_logic_vector(2 downto 0) := (others => '0');
  signal in_symbol : std_logic_vector(15 downto 0) := (others => '0');
  signal in_side : std_logic := '0';
  signal in_old_price, in_old_qty, in_new_price, in_new_qty :
    std_logic_vector(31 downto 0) := (others => '0');
  signal out_valid, out_ready, out_error, out_side, out_remove, out_add : std_logic := '0';
  signal out_remove_order, out_add_order : std_logic;
  signal out_symbol : std_logic_vector(15 downto 0);
  signal out_remove_price, out_remove_qty, out_add_price, out_add_qty : std_logic_vector(31 downto 0);
  signal tested : natural := 0;
begin
  -- Independent, finite simulation watchdog. Reached only on hang/deadlock.
  watchdog : process
  begin
    wait for 1 ms;
    assert false report "HFT_V043_WATCHDOG_FAIL tb_hft_v043_atomic_delta after 1 ms" severity failure;
    finish;
  end process;
  clk <= not clk after 4 ns;
  dut : entity work.hft_v043_atomic_delta
    port map (clk=>clk, rst=>rst, in_valid=>in_valid, in_ready=>in_ready,
      in_status=>in_status, in_opcode=>in_opcode, in_symbol=>in_symbol,
      in_side=>in_side, in_old_price=>in_old_price, in_old_qty=>in_old_qty,
      in_new_price=>in_new_price, in_new_qty=>in_new_qty,
      out_valid=>out_valid, out_ready=>out_ready, out_error=>out_error,
      out_symbol=>out_symbol, out_side=>out_side,
      out_remove=>out_remove, out_remove_order=>out_remove_order, out_remove_price=>out_remove_price,
      out_remove_qty=>out_remove_qty, out_add=>out_add, out_add_order=>out_add_order,
      out_add_price=>out_add_price, out_add_qty=>out_add_qty);
  stimulus : process
    procedure check_one (
      constant op : std_logic_vector(2 downto 0);
      constant st : std_logic_vector(2 downto 0);
      constant oldp, oldq, newp, newq : natural;
      constant exp_err, exp_rem, exp_add : std_logic;
      constant exp_remp, exp_remq, exp_addp, exp_addq : natural
    ) is
    begin
      wait until falling_edge(clk);
      assert in_ready='1' report "Unexpected input stall at test start" severity failure;
      in_opcode <= op; in_status <= st;
      in_symbol <= x"0514"; in_side <= '1';
      in_old_price <= std_logic_vector(to_unsigned(oldp,32));
      in_old_qty <= std_logic_vector(to_unsigned(oldq,32));
      in_new_price <= std_logic_vector(to_unsigned(newp,32));
      in_new_qty <= std_logic_vector(to_unsigned(newq,32));
      in_valid <= '1'; out_ready <= '0';
      wait until rising_edge(clk);
      wait for 1 ns;
      assert out_valid='1' report "Lost response" severity failure;
      assert out_error=exp_err report "Wrong error flag" severity failure;
      assert out_remove=exp_rem and out_add=exp_add
        report "Wrong transaction legs" severity failure;
      if exp_err='0' then
        if exp_rem='1' and (op="101" or op="110" or newq=0) then
          assert out_remove_order='1' report "Full-order close flag missing" severity failure;
        else
          assert out_remove_order='0' report "Incorrect order close flag" severity failure;
        end if;
        assert out_add_order=exp_add report "Incorrect new-order count flag" severity failure;
      end if;
      assert out_symbol=x"0514" and out_side='1'
        report "Symbol/side corrupted" severity failure;
      if exp_rem='1' then
        assert out_remove_price=std_logic_vector(to_unsigned(exp_remp,32)) and
               out_remove_qty=std_logic_vector(to_unsigned(exp_remq,32))
          report "Wrong removal delta" severity failure;
      end if;
      if exp_add='1' then
        assert out_add_price=std_logic_vector(to_unsigned(exp_addp,32)) and
               out_add_qty=std_logic_vector(to_unsigned(exp_addq,32))
          report "Wrong addition delta" severity failure;
      end if;
      assert out_valid='1' report "Response invalid before backpressure" severity failure;
      assert in_ready='0' report "Output backpressure not propagated" severity failure;
      wait until rising_edge(clk); wait for 1 ns;
      assert out_valid='1' and in_ready='0'
        report "Response not held under backpressure" severity failure;
      wait until falling_edge(clk);
      in_valid <= '0'; out_ready <= '1';
      wait until rising_edge(clk); wait for 1 ns;
      assert out_valid='0' report "Output not drained" severity failure;
      tested <= tested + 1;
    end procedure;
    file f : text;
    variable l : line;
  begin
    wait until rising_edge(clk);
    wait until rising_edge(clk);
    rst <= '0';
    -- A/F add: no old leg, one new leg.
    check_one("000","000",0,0,100,500,'0','0','1',0,0,100,500);
    check_one("001","000",0,0,101,30,'0','0','1',0,0,101,30);
    -- E/C/X partial: subtract only executed/cancelled quantity at resting price.
    check_one("010","000",100,500,100,450,'0','1','0',100,50,0,0);
    check_one("011","000",100,450,100,200,'0','1','0',100,250,0,0);
    check_one("100","000",100,200,100,1,'0','1','0',100,199,0,0);
    -- Full execution: old quantity removed, new quantity zero.
    check_one("010","000",100,1,100,0,'0','1','0',100,1,0,0);
    -- D delete: remove all shares.
    check_one("101","000",101,30,0,0,'0','1','0',101,30,0,0);
    -- U replace: old order is removed and new quantity added atomically.
    check_one("110","000",100,500,102,700,'0','1','1',100,500,102,700);
    -- U same-price changes quantity but still produces paired legs.
    check_one("110","000",100,500,100,400,'0','1','1',100,500,100,400);
    -- Index rejection, quantity underflow, malformed replace, invalid opcode.
    check_one("000","001",0,0,100,10,'1','0','0',0,0,0,0);
    check_one("100","000",100,10,100,15,'1','0','0',0,0,0,0);
    check_one("110","000",100,10,101,0,'1','0','0',0,0,0,0);
    check_one("111","000",0,0,100,10,'1','0','0',0,0,0,0);
    wait until falling_edge(clk);
    assert tested=13 report "Incomplete test count" severity failure;
    file_open(f, "HFT_V043_ATOMIC_DELTA_PASS.flag", write_mode);
    write(l, string'("PASS tb_hft_v043_atomic_delta cases=13"));
    writeline(f,l);
    file_close(f);
    report "PASS tb_hft_v043_atomic_delta cases=13" severity note;
    finish;
  end process;
end architecture;
