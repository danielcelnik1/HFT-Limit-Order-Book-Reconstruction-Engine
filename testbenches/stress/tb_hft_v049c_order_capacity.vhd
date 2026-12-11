-- SPDX-License-Identifier: MIT
-- Exhaustive 4,096-slot UltraRAM order-index behavioral capacity test.
-- Exercises collisions, rejection, release/reuse and all 7 opcodes.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;
use std.textio.all;
entity tb_hft_v049c_order_capacity is end;
architecture sim of tb_hft_v049c_order_capacity is
  signal clk : std_logic := '0';
  signal rst : std_logic := '1';
  signal initialized, req, rdy, response : std_logic := '0';
  signal op : std_logic_vector(2 downto 0) := (others=>'0');
  signal oid, nid : std_logic_vector(63 downto 0) := (others=>'0');
  signal sym : std_logic_vector(15 downto 0) := x"0042";
  signal side : std_logic := '0';
  signal price, qty : std_logic_vector(31 downto 0) := (others=>'0');
  signal status : std_logic_vector(2 downto 0);
  signal slot : std_logic_vector(11 downto 0);
  signal rsym : std_logic_vector(15 downto 0);
  signal rside : std_logic;
  signal old_price, old_qty, new_price, new_qty : std_logic_vector(31 downto 0);
  signal active, completed, rejected, collisions, reused : std_logic_vector(31 downto 0);
begin
  clk<=not clk after 4 ns;
  dut: entity work.hft_v049c_order_index
    generic map(G_BUCKET_BITS=>12,G_RECORD_BITS=>12)
    port map(clk=>clk,rst=>rst,init_done=>initialized,
      cmd_valid=>req,cmd_ready=>rdy,cmd_opcode=>op,
      cmd_order_id=>oid,cmd_new_id=>nid,cmd_symbol=>sym,
      cmd_side=>side,cmd_price=>price,cmd_qty=>qty,
      rsp_valid=>response,rsp_ready=>'1',rsp_status=>status,
      rsp_slot=>slot,rsp_symbol=>rsym,rsp_side=>rside,
      rsp_old_price=>old_price,rsp_old_qty=>old_qty,
      rsp_new_price=>new_price,rsp_new_qty=>new_qty,
      active_orders=>active,completed_ops=>completed,
      rejected_ops=>rejected,key_collisions=>collisions,reused_slots=>reused);
  watchdog: process
  begin
    wait for 6 ms;
    assert false report "4096-order UltraRAM watchdog" severity failure;
    finish;
  end process;
  stimulus: process
    file f:text;variable ln:line;
    procedure transact(opcode : std_logic_vector(2 downto 0);
             order_key, new_key : natural; quantity, limit_price : natural;
             expected : std_logic_vector(2 downto 0)) is
      variable got : boolean := false;
    begin
      for n in 0 to 10000 loop
        wait until falling_edge(clk);
        exit when rdy='1';
        assert n<10000 report "order-index command-ready timeout" severity failure;
      end loop;
      op<=opcode;oid<=std_logic_vector(to_unsigned(order_key,64));
      nid<=std_logic_vector(to_unsigned(new_key,64));
      qty<=std_logic_vector(to_unsigned(quantity,32));
      price<=std_logic_vector(to_unsigned(limit_price,32));
      req<='1';
      wait until rising_edge(clk);wait until falling_edge(clk);req<='0';
      for n in 0 to 10000 loop
        wait until rising_edge(clk);
        if response='1' then got:=true;exit;end if;
      end loop;
      assert got report "order-index response timeout" severity failure;
      assert status=expected report "order-index operation status mismatch for ID " & integer'image(order_key) severity failure;
      wait until falling_edge(clk);
    end procedure;
  begin
    wait for 45 ns;wait until falling_edge(clk);rst<='0';
    for n in 0 to 9000 loop
      wait until rising_edge(clk);
      exit when initialized='1';
      assert n<9000 report "4096-bucket initialization timeout" severity failure;
    end loop;
    assert initialized='1' report "Index did not initialize" severity failure;
    for i in 1 to 4096 loop
      transact("000", 100000+i, 0, 100+i mod 7, 1925000+i mod 4, "000");
    end loop;
    assert unsigned(active)=4096 and unsigned(completed)=4096
      report "Did not store all 4096 orders" severity failure;
    transact("000", 999999, 0, 100, 1925000, "011"); -- full
    transact("000", 100002, 0, 100, 1925000, "001"); -- duplicate
    transact("101", 100001, 0, 0, 0, "000"); -- delete
    assert unsigned(active)=4095 report "Delete did not release slot" severity failure;
    -- IDs 100001 and 104096 share one XOR-fold hash bucket at 12 bits.
    -- Removing 100001 must not break the surviving collision-chain member.
    transact("100", 104096, 0, 1, 0, "000");
    assert unsigned(new_qty)=100 and unsigned(new_price)=1925000
      report "URAM hash-chain survivor corrupted after unlink" severity failure;
    transact("000", 500000, 0, 250, 1925200, "000"); -- free-slot reuse
    assert unsigned(active)=4096 and unsigned(reused)>=1
      report "Freelist did not recycle UltraRAM order slot" severity failure;
    transact("110", 100002, 900002, 300, 1925555, "000"); -- replace ID
    assert unsigned(active)=4096 report "Replace altered order count" severity failure;
    transact("101", 100002, 0, 0, 0, "010"); -- old ID now absent
    transact("100", 900002, 0, 100, 0, "000"); -- partial cancel
    assert unsigned(new_qty)=200 and unsigned(new_price)=1925555
      report "UltraRAM partial cancel incorrect" severity failure;
    transact("101", 900002, 0, 0, 0, "000");
    assert unsigned(active)=4095 report "Final deletion order count incorrect" severity failure;
    -- Cover every supported opcode against the NEW UltraRAM record path:
    -- F (attributed add), E (execution), C (execution with trade price),
    -- X (cancel), and invalid opcode (rejection) after capacity pressure.
    transact("001", 600000, 0, 400, 1926000, "000");
    assert unsigned(active)=4096 report "Attributed add failed" severity failure;
    transact("010", 600000, 0, 100, 0, "000");
    assert unsigned(new_qty)=300 and unsigned(new_price)=1926000
      report "ITCH E partial execution failed / price not resting price" severity failure;
    transact("011", 600000, 0, 100, 1933000, "000");
    assert unsigned(new_qty)=200 and unsigned(new_price)=1926000
      report "ITCH C execution incorrectly used trade price" severity failure;
    transact("100", 600000, 0, 200, 0, "000");
    assert unsigned(active)=4095 report "Full cancel did not free order" severity failure;
    transact("111", 0, 0, 1, 1926000, "110");
    assert unsigned(rejected)>=4 report "Invalid operation was not rejected" severity failure;
    assert unsigned(rejected)>=3 report "Rejection accounting incorrect" severity failure;
    file_open(f,"HFT_V049C_ORDER_CAPACITY_PASS.flag",write_mode);
    write(ln,string'("PASS tb_hft_v049c_order_capacity 4096 slots full duplicate collision recycle A/F/E/C/X/D/U replacement"));
    writeline(f,ln);file_close(f);
    report "PASS tb_hft_v049c_order_capacity" severity note;
    finish;
  end process;
end architecture;
