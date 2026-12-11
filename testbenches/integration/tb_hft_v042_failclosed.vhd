-- SPDX-License-Identifier: MIT
-- Each defect starts with a fresh book/reset; never silently repairs a gap.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;
use std.textio.all;
use work.hft_v042_vectors_pkg.all;

entity tb_hft_v042_failclosed is end entity;
architecture sim of tb_hft_v042_failclosed is
  signal clk : std_logic := '0'; signal rst : std_logic := '1';
  signal data : std_logic_vector(7 downto 0) := (others => '0');
  signal valid,last,user_err : std_logic := '0';
  signal ready,fatal : std_logic; signal reason : std_logic_vector(3 downto 0);
  signal seen,accepted,ignored,msgs,issued,seq,last_id : std_logic_vector(31 downto 0);
  signal msg_type : std_logic_vector(7 downto 0);
  signal active,done,rejected,collisions,reused : std_logic_vector(31 downto 0);
begin
  clk <= not clk after 4 ns;
  dut: entity work.hft_v042_feed_book
    port map(clk=>clk,rst=>rst,rx_tdata=>data,rx_tvalid=>valid,
      rx_tlast=>last,rx_tuser=>user_err,feed_ready=>ready,
      feed_fatal=>fatal,fatal_reason=>reason,packets_seen=>seen,
      packets_accepted=>accepted,packets_ignored=>ignored,
      itch_messages=>msgs,commands_issued=>issued,next_sequence_low=>seq,
      last_order_id_low=>last_id,last_itch_type=>msg_type,
      active_orders=>active,completed_ops=>done,rejected_ops=>rejected,
      collisions=>collisions,reused_slots=>reused);
  stimulus : process
    procedure reset_book is
    begin
      wait until falling_edge(clk); rst <= '1'; valid <= '0'; last <= '0';user_err <= '0';
      for i in 1 to 5 loop wait until rising_edge(clk); end loop;
      wait until falling_edge(clk); rst <= '0';
      for i in 0 to 3000 loop
        wait until rising_edge(clk);
        exit when ready='1';
        if i=3000 then assert false report "Index reset/init timeout" severity failure;end if;
      end loop;
    end procedure;
    procedure send(constant payload: in t_bytes; constant poison_mac : in boolean := false) is
    begin
      for i in payload'range loop
        wait until falling_edge(clk);
        valid <= '1'; data <= payload(i);
        if i=payload'high then
          last <= '1';
          if poison_mac then user_err <= '1'; else user_err <= '0'; end if;
        else last <= '0'; user_err <= '0'; end if;
      end loop;
      wait until falling_edge(clk);valid<='0';last<='0';user_err<='0';
    end procedure;
    procedure expect_fail(constant code : in std_logic_vector(3 downto 0)) is
    begin
      for k in 0 to 4000 loop
        wait until rising_edge(clk);
        exit when fatal='1';
        if k=4000 then assert false report "Expected fail-closed condition not observed" severity failure;end if;
      end loop;
      assert reason = code report "Wrong reason expected=" & to_hstring(code) &
        " got=" & to_hstring(reason) severity failure;
      wait for 50 ns;
      assert ready='0' and unsigned(active)=0 report "Poisoned book not disabled" severity failure;
    end procedure;
    file passfile : text;variable ln : line;
  begin
    reset_book;send(C_PKT_BAD_IP);expect_fail(x"3");
    reset_book;send(C_PKT_BAD_UDP);expect_fail(x"4");
    reset_book;send(C_PKT_BAD_LEN);expect_fail(x"7");
    reset_book;send(C_PKT_GAP);expect_fail(x"B");
    reset_book;send(C_PKT_UNKNOWN);expect_fail(x"9");
    reset_book;send(C_PKT_A,true);expect_fail(x"1");
    -- MAC RX is unthrottled; second packet arriving while parser busy must
    -- explicitly invalidate the entire book rather than silently drop it.
    reset_book;send(C_PKT_A);send(C_PKT_X);expect_fail(x"8");
    file_open(passfile,"HFT_V042_FAILCLOSED_PASS.flag",write_mode);
    write(ln,string'("PASS tb_hft_v042_failclosed: IP/UDP checksum, Mold length/sequence, index reject, MAC error, overrun"));
    writeline(passfile,ln);file_close(passfile);
    report "PASS tb_hft_v042_failclosed" severity note;
    finish;
  end process;
end architecture;
