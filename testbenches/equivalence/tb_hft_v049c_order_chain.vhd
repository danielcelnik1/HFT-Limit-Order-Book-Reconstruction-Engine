-- SPDX-License-Identifier: MIT
-- V049C direct order-index read-ahead equivalence.
-- Each transaction is issued to the same-clock original and new index,
-- and held responses are compared regardless of differing completion cycles.
-- Covers deep collision chains, updates, delete, replace, free-list reuse,
-- invalid/duplicate/missing commands and response backpressure.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use std.env.all;
entity tb_hft_v049c_order_chain is end entity;
architecture test of tb_hft_v049c_order_chain is
  signal clk : std_logic := '0';
  signal rst : std_logic := '1';
  signal cmd_valid : std_logic := '0';
  signal opcode : std_logic_vector(2 downto 0) := (others => '0');
  signal oid, new_id : std_logic_vector(63 downto 0) := (others => '0');
  signal symbol_id : std_logic_vector(15 downto 0) := x"0042";
  signal side : std_logic := '0';
  signal price, qty : std_logic_vector(31 downto 0) := (others => '0');
  signal rsp_ready : std_logic := '0';
  signal init_ref, init_opt, ready_ref, ready_opt : std_logic;
  signal valid_ref, valid_opt : std_logic;
  signal status_ref, status_opt : std_logic_vector(2 downto 0);
  signal slot_ref, slot_opt : std_logic_vector(3 downto 0);
  signal sym_ref, sym_opt : std_logic_vector(15 downto 0);
  signal side_ref, side_opt : std_logic;
  signal op_ref, oq_ref, np_ref, nq_ref : std_logic_vector(31 downto 0);
  signal op_opt, oq_opt, np_opt, nq_opt : std_logic_vector(31 downto 0);
  signal active_ref, complete_ref, reject_ref, collision_ref, reuse_ref : std_logic_vector(31 downto 0);
  signal active_opt, complete_opt, reject_opt, collision_opt, reuse_opt : std_logic_vector(31 downto 0);
begin
  clk <= not clk after 4 ns;
  original_index: entity work.hft_v047_order_index
    generic map(G_BUCKET_BITS=>2,G_RECORD_BITS=>4)
    port map(clk=>clk,rst=>rst,init_done=>init_ref,
      cmd_valid=>cmd_valid,cmd_ready=>ready_ref,
      cmd_opcode=>opcode,cmd_order_id=>oid,cmd_new_id=>new_id,
      cmd_symbol=>symbol_id,cmd_side=>side,cmd_price=>price,cmd_qty=>qty,
      rsp_valid=>valid_ref,rsp_ready=>rsp_ready,
      rsp_status=>status_ref,rsp_slot=>slot_ref,
      rsp_symbol=>sym_ref,rsp_side=>side_ref,
      rsp_old_price=>op_ref,rsp_old_qty=>oq_ref,
      rsp_new_price=>np_ref,rsp_new_qty=>nq_ref,
      active_orders=>active_ref,completed_ops=>complete_ref,
      rejected_ops=>reject_ref,key_collisions=>collision_ref,
      reused_slots=>reuse_ref);
  optimized_index: entity work.hft_v049c_order_index
    generic map(G_BUCKET_BITS=>2,G_RECORD_BITS=>4)
    port map(clk=>clk,rst=>rst,init_done=>init_opt,
      cmd_valid=>cmd_valid,cmd_ready=>ready_opt,
      cmd_opcode=>opcode,cmd_order_id=>oid,cmd_new_id=>new_id,
      cmd_symbol=>symbol_id,cmd_side=>side,cmd_price=>price,cmd_qty=>qty,
      rsp_valid=>valid_opt,rsp_ready=>rsp_ready,
      rsp_status=>status_opt,rsp_slot=>slot_opt,
      rsp_symbol=>sym_opt,rsp_side=>side_opt,
      rsp_old_price=>op_opt,rsp_old_qty=>oq_opt,
      rsp_new_price=>np_opt,rsp_new_qty=>nq_opt,
      active_orders=>active_opt,completed_ops=>complete_opt,
      rejected_ops=>reject_opt,key_collisions=>collision_opt,
      reused_slots=>reuse_opt);
  watchdog:process begin
    wait for 2 ms;
    assert false report "V049C order-chain compare watchdog" severity failure;
    finish;
  end process;
  stimulus:process
    file result_file:text;
    variable ln:line;
    variable transactions : natural:=0;
    variable saved_clocks : integer:=0;
    variable benefited : natural:=0;
    procedure exchange(
      constant this_op:natural;
      constant order_key:natural;
      constant new_key:natural;
      constant quantity:natural;
      constant limit_price:natural;
      constant expected_status:natural;
      constant expect_chain_gain:boolean:=false
    ) is
      variable ref_latency, opt_latency:integer:=-1;
    begin
      for n in 0 to 100 loop
        wait until falling_edge(clk);
        exit when ready_ref='1' and ready_opt='1';
        assert n<100 report "Index readiness timeout" severity failure;
      end loop;
      assert ready_ref='1' and ready_opt='1' report "Unequal index readiness" severity failure;
      opcode<=std_logic_vector(to_unsigned(this_op,3));
      oid<=std_logic_vector(to_unsigned(order_key,64));
      new_id<=std_logic_vector(to_unsigned(new_key,64));
      price<=std_logic_vector(to_unsigned(limit_price,32));
      qty<=std_logic_vector(to_unsigned(quantity,32));
      cmd_valid<='1';
      wait until falling_edge(clk);
      cmd_valid<='0';
      for cycle_id in 0 to 2000 loop
        wait until rising_edge(clk);
        wait for 1 ns;
        if valid_ref='1' and ref_latency<0 then ref_latency:=cycle_id;end if;
        if valid_opt='1' and opt_latency<0 then opt_latency:=cycle_id;end if;
        exit when valid_ref='1' and valid_opt='1';
      end loop;
      assert ref_latency>=0 and opt_latency>=0
        report "Missing index response for key " & integer'image(order_key) severity failure;
      assert opt_latency<=ref_latency
        report "Read-ahead made index command slower for key " & integer'image(order_key) severity failure;
      if expect_chain_gain then
        assert opt_latency<ref_latency
          report "Expected collision-chain read-ahead latency improvement" severity failure;
      end if;
      saved_clocks:=saved_clocks+ref_latency-opt_latency;
      if opt_latency<ref_latency then benefited:=benefited+1;end if;
      assert status_ref=status_opt and unsigned(status_ref)=to_unsigned(expected_status,3)
        report "Status mismatch for key " & integer'image(order_key) severity failure;
      assert slot_ref=slot_opt and sym_ref=sym_opt and side_ref=side_opt
        report "Order metadata mismatch" severity failure;
      assert op_ref=op_opt and oq_ref=oq_opt and np_ref=np_opt and nq_ref=nq_opt
        report "Order price/quantity response mismatch" severity failure;
      assert active_ref=active_opt and complete_ref=complete_opt and
             reject_ref=reject_opt and collision_ref=collision_opt and reuse_ref=reuse_opt
        report "Order accounting mismatch" severity failure;
      for hold_cycles in 1 to 4 loop
        wait until rising_edge(clk);wait for 1 ns;
        assert valid_ref='1' and valid_opt='1' and ready_ref='0' and ready_opt='0'
          report "Response backpressure was not honored" severity failure;
        assert status_ref=status_opt and op_ref=op_opt and oq_ref=oq_opt and
               np_ref=np_opt and nq_ref=nq_opt
          report "Response mutated while stalled" severity failure;
      end loop;
      wait until falling_edge(clk);rsp_ready<='1';
      wait until rising_edge(clk);wait for 1 ns;
      wait until falling_edge(clk);rsp_ready<='0';
      transactions:=transactions+1;
    end procedure;
  begin
    wait for 51 ns;wait until falling_edge(clk);rst<='0';
    for k in 0 to 100 loop
      wait until rising_edge(clk);wait for 1 ns;
      exit when init_ref='1' and init_opt='1';
      assert k<100 report "Index reset/clear timeout" severity failure;
    end loop;
    exchange(0,1,0,100,1000,0);
    exchange(0,16,0,80,2000,0);
    exchange(1,256,0,25,3000,0);
    exchange(0,4096,0,40,4000,0);
    exchange(0,1,0,99,5000,1,true); -- duplicate at deep chain tail
    exchange(2,1,0,30,0,0,true);    -- partial execution at deep chain tail
    exchange(4,4096,0,10,0,0);     -- partial cancellation at chain head
    exchange(6,16,65536,50,2500,0,true); -- same-bucket replace
    exchange(5,16,0,0,0,2,true);   -- old ID removed
    exchange(4,65536,0,1,0,0);    -- new ID present
    exchange(6,256,4096,40,8000,5); -- replacement target exists
    exchange(5,256,0,0,0,0); -- delete in collision chain
    exchange(0,32,0,22,2200,0); -- recycled free slot
    exchange(3,1,0,70,0,0); -- full execution with resting price
    exchange(5,1,0,0,0,2); -- missing
    exchange(0,101,0,0,2500,6); -- zero quantity invalid
    exchange(7,101,0,1,2500,6); -- unsupported opcode
    exchange(5,65536,0,0,0,0); -- delete replacement
    exchange(5,4096,0,0,0,0); -- delete old head
    exchange(5,32,0,0,0,0); -- delete recycled slot
    -- Additional collision chains with low-bit XOR-fold bucket mapping.
    for j in 1 to 8 loop
      exchange(0,16384*j,0,2+j,1000+j,0);
    end loop;
    exchange(5,16384,0,0,0,0,true);
    exchange(0,12345,0,100,1200,0);
    assert saved_clocks>0 and benefited>0
      report "No read-ahead performance improvement observed" severity failure;
    assert unsigned(complete_ref)=unsigned(complete_opt)
      report "Final committed count mismatch" severity failure;
    file_open(result_file,"HFT_V049C_ORDER_CHAIN_LATENCY.csv",write_mode);
    write(ln,string'("transactions,cycles_saved,commands_accelerated"));writeline(result_file,ln);
    write(ln,transactions);write(ln,string'(","));write(ln,saved_clocks);
    write(ln,string'(","));write(ln,benefited);writeline(result_file,ln);
    file_close(result_file);
    file_open(result_file,"HFT_V049C_ORDER_CHAIN_PASS.flag",write_mode);
    write(ln,string'("PASS V049C read-ahead equals V047 semantics with collision/recycle/backpressure coverage"));
    writeline(result_file,ln);file_close(result_file);
    report "PASS V049C read-ahead equivalence" severity note;
    finish;
  end process;
end architecture;
