-- SPDX-License-Identifier: MIT
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use std.env.all;

entity tb_hft_v040_order_index is end entity;
architecture sim of tb_hft_v040_order_index is
  signal clk : std_logic := '0';
  signal rst : std_logic := '1';
  signal init_done, cmd_valid, cmd_ready, rsp_valid : std_logic;
  signal rsp_ready : std_logic := '1';
  signal cmd_opcode, rsp_status : std_logic_vector(2 downto 0) := (others => '0');
  signal cmd_order_id, cmd_new_id : std_logic_vector(63 downto 0) := (others => '0');
  signal cmd_symbol : std_logic_vector(15 downto 0) := (others => '0');
  signal cmd_side : std_logic := '0';
  signal cmd_price, cmd_qty : std_logic_vector(31 downto 0) := (others => '0');
  signal rsp_slot : std_logic_vector(2 downto 0);
  signal rsp_symbol : std_logic_vector(15 downto 0);
  signal rsp_side : std_logic;
  signal rsp_old_price, rsp_old_qty, rsp_new_price, rsp_new_qty : std_logic_vector(31 downto 0);
  signal active_orders, completed_ops, rejected_ops, key_collisions, reused_slots : std_logic_vector(31 downto 0);
begin
  clk <= not clk after 5 ns;
  u_dut : entity work.hft_v040_order_index
    generic map(G_BUCKET_BITS => 2, G_RECORD_BITS => 3)
    port map(
      clk => clk, rst => rst, init_done => init_done,
      cmd_valid => cmd_valid, cmd_ready => cmd_ready,
      cmd_opcode => cmd_opcode, cmd_order_id => cmd_order_id,
      cmd_new_id => cmd_new_id, cmd_symbol => cmd_symbol,
      cmd_side => cmd_side, cmd_price => cmd_price, cmd_qty => cmd_qty,
      rsp_valid => rsp_valid, rsp_ready => rsp_ready,
      rsp_status => rsp_status, rsp_slot => rsp_slot,
      rsp_symbol => rsp_symbol, rsp_side => rsp_side,
      rsp_old_price => rsp_old_price, rsp_old_qty => rsp_old_qty,
      rsp_new_price => rsp_new_price, rsp_new_qty => rsp_new_qty,
      active_orders => active_orders, completed_ops => completed_ops,
      rejected_ops => rejected_ops, key_collisions => key_collisions,
      reused_slots => reused_slots
    );

  stimulus : process
    file passed : text open write_mode is "HFT_V040_ORDER_INDEX_PASS.flag";
    variable linebuf : line;
    variable seen : boolean;
    variable ncmd : natural := 0;
    procedure transaction(
      constant op : in natural; constant k : in natural;
      constant q : in natural; constant p : in natural;
      constant expected_status : in natural; constant expected_active : in natural;
      constant old_q : in natural := 0; constant new_q : in natural := 0;
      constant replacement : in natural := 0;
      constant sym : in natural := 9; constant side : in std_logic := '0'
    ) is
    begin
      wait until falling_edge(clk);
      cmd_opcode <= std_logic_vector(to_unsigned(op, 3));
      cmd_order_id <= std_logic_vector(to_unsigned(k, 64));
      cmd_new_id <= std_logic_vector(to_unsigned(replacement, 64));
      cmd_symbol <= std_logic_vector(to_unsigned(sym, 16));
      cmd_side <= side;
      cmd_price <= std_logic_vector(to_unsigned(p, 32));
      cmd_qty <= std_logic_vector(to_unsigned(q, 32));
      cmd_valid <= '1';
      seen := false;
      for cyc in 0 to 20 loop
        wait until rising_edge(clk);
        if cmd_ready = '1' then
          seen := true;
          exit;
        end if;
      end loop;
      assert seen report "Command not accepted / deadlocked" severity failure;
      wait until falling_edge(clk);
      cmd_valid <= '0';
      seen := false;
      for cyc in 0 to 200 loop
        wait until rising_edge(clk);
        if rsp_valid = '1' then
          seen := true;
          assert to_integer(unsigned(rsp_status)) = expected_status
            report "Status mismatch operation=" & integer'image(op) &
                   " key=" & integer'image(k) severity failure;
          assert to_integer(unsigned(active_orders)) = expected_active
            report "Active count mismatch operation=" & integer'image(op) &
                   " key=" & integer'image(k) severity failure;
          if expected_status = 0 then
            assert to_integer(unsigned(rsp_old_qty)) = old_q
              report "Old quantity mismatch" severity failure;
            assert to_integer(unsigned(rsp_new_qty)) = new_q
              report "New quantity mismatch" severity failure;
          end if;
          exit;
        end if;
      end loop;
      assert seen report "Response timeout / collision-loop detected" severity failure;
      ncmd := ncmd + 1;
    end procedure;
  begin
    cmd_valid <= '0';
    rst <= '1';
    wait for 45 ns;
    wait until falling_edge(clk);
    rst <= '0';
    wait until init_done = '1' for 300 ns;
    assert init_done = '1' report "Bucket initialization failed" severity failure;

    -- IDs 1,16,256 and 4096 collide with two bucket-address bits.
    transaction(0, 1,   100, 1000, 0, 1, 0, 100);
    assert rsp_slot = "000" report "First allocation not slot zero" severity failure;
    transaction(0, 16,   80, 2000, 0, 2, 0, 80, 0, 9, '1');
    transaction(1, 256,  25, 3000, 0, 3, 0, 25);
    transaction(0, 16,   99, 1234, 1, 3); -- full-ID duplicate
    transaction(2, 16,   30,    0, 0, 3, 80, 50);
    transaction(4, 1,   100,    0, 0, 2, 100, 0); -- auto-delete
    transaction(0, 4096, 40, 4000, 0, 3, 0, 40);
    assert rsp_slot = "000" report "Free-list failed to recycle slot zero" severity failure;
    transaction(6, 16,   50, 2500, 0, 3, 50, 50, 65536); -- same bucket U
    assert rsp_symbol = std_logic_vector(to_unsigned(9,16)) and rsp_side = '1' and
           unsigned(rsp_old_price) = 2000 and unsigned(rsp_new_price) = 2500
      report "Replacement lost original symbol/side or price metadata" severity failure;
    transaction(2, 16,    1,    0, 2, 3); -- old ID removed
    transaction(4, 65536, 60,   0, 4, 3); -- cannot overcancel
    transaction(5, 256,   0,   0, 0, 2, 25, 0); -- unlink middle / head
    transaction(6, 65536, 10, 1900, 5, 2, 0, 0, 4096); -- new ID exists
    transaction(6, 65536, 12, 1900, 0, 2, 50, 12, 17); -- cross-bucket U
    transaction(5, 17,    0,    0, 0, 1, 12, 0);
    transaction(3, 4096, 40,   0, 0, 0, 40, 0); -- C executes to zero
    transaction(3, 4096,  1,   0, 2, 0); -- missing

    -- Fill all eight slots, reject overflow, then recycle a deleted slot.
    for k in 1 to 8 loop
      transaction(0, k, 1, 1100+k, 0, k, 0, 1);
    end loop;
    transaction(0, 9000, 1, 9000, 3, 8);
    transaction(5, 5,    0,    0, 0, 7, 1, 0);
    transaction(0, 9000, 1, 9000, 0, 8, 0, 1);
    transaction(5, 5,    0,    0, 2, 8);
    transaction(2, 9000, 1,    0, 0, 7, 1, 0);
    transaction(0, 9,   10, 1000, 0, 8, 0, 10);
    transaction(3, 9,    3,    0, 0, 8, 10, 7);
    assert unsigned(rsp_old_price) = 1000 and unsigned(rsp_new_price) = 1000
      report "Execute-with-price corrupted resting order price" severity failure;
    transaction(4, 9,    7,    0, 0, 7, 7, 0);
    transaction(0, 77,   0, 2000, 6, 7); -- zero shares invalid
    transaction(6, 1,   10, 2000, 6, 7, 0, 0, 1); -- U IDs equal
    transaction(7, 1,   10, 2000, 6, 7); -- unsupported opcode

    assert unsigned(key_collisions) > 0 report "Collision traversal untested" severity failure;
    assert unsigned(reused_slots) > 0 report "Free-list reuse untested" severity failure;
    assert unsigned(rejected_ops) >= 7 report "Expected errors not counted" severity failure;

    -- Result backpressure must hold the complete response stable and must
    -- prevent any further command acceptance. 7/8 slots are occupied here.
    wait until falling_edge(clk);
    rsp_ready <= '0';
    cmd_opcode <= "000";
    cmd_order_id <= std_logic_vector(to_unsigned(555, 64));
    cmd_new_id <= (others => '0');
    cmd_symbol <= std_logic_vector(to_unsigned(9, 16));
    cmd_side <= '0';
    cmd_price <= std_logic_vector(to_unsigned(1200, 32));
    cmd_qty <= std_logic_vector(to_unsigned(5, 32));
    cmd_valid <= '1';
    wait until rising_edge(clk);
    assert cmd_ready = '1' report "Backpressure test input not ready" severity failure;
    wait until falling_edge(clk);
    cmd_valid <= '0';
    wait until rsp_valid = '1' for 4000 ns;
    assert rsp_valid = '1' report "Backpressure response timeout" severity failure;
    for k in 1 to 7 loop
      wait until rising_edge(clk);
      assert rsp_valid = '1' and cmd_ready = '0' and rsp_status = "000" and
             unsigned(active_orders) = 8 and unsigned(rsp_new_qty) = 5
        report "Backpressure response changed while not ready" severity failure;
    end loop;
    wait until falling_edge(clk);
    rsp_ready <= '1';
    wait until rising_edge(clk);
    wait until falling_edge(clk);
    assert cmd_ready = '1' report "Ready did not return after response consumed" severity failure;
    transaction(5, 555, 0, 0, 0, 7, 5, 0);

    -- Reset must invalidate all index entries without resetting record RAM.
    wait until falling_edge(clk);
    rst <= '1';
    wait for 25 ns;
    wait until falling_edge(clk);
    rst <= '0';
    wait until init_done = '1' for 300 ns;
    assert init_done = '1' report "Reset reinitialization failed" severity failure;
    transaction(5, 1, 0, 0, 2, 0);
    transaction(0, 1, 7, 100, 0, 1, 0, 7);
    assert rsp_slot = "000" report "Allocator not reset" severity failure;

    write(linebuf, string'("PASS tb_hft_v040_order_index"));
    writeline(passed, linebuf);
    report "PASS tb_hft_v040_order_index: " & integer'image(ncmd) &
           " directed transactions, collisions, same/cross bucket replace, free-list, full, reset" severity note;
    stop;
    wait;
  end process;
end architecture;
