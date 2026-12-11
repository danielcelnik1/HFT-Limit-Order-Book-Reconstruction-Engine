-- SPDX-License-Identifier: MIT
-- Finite latency monitor self-test, including order, simultaneous push/pop,
-- underflow, depth overflow and reset recovery. VHDL-2008.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;
use std.textio.all;
entity tb_hft_v044_latency_monitor is end entity;
architecture sim of tb_hft_v044_latency_monitor is
  signal clk : std_logic := '0';
  signal rst : std_logic := '1';
  signal frame_end,quote_commit : std_logic := '0';
  signal last_cycles,min_cycles,max_cycles,measured,received : std_logic_vector(31 downto 0);
  signal pending,peak : std_logic_vector(7 downto 0);
  signal ov,uv : std_logic;
begin
  clk<=not clk after 4 ns;
  dut:entity work.hft_v044_latency_monitor
    generic map(G_PENDING_BITS=>2)
    port map(clk=>clk,rst=>rst,frame_end=>frame_end,quote_commit=>quote_commit,
      last_cycles=>last_cycles,min_cycles=>min_cycles,max_cycles=>max_cycles,
      measured_count=>measured,rx_frame_count=>received,
      pending_count=>pending,pending_peak=>peak,
      overflow_sticky=>ov,underflow_sticky=>uv);
  watchdog:process
  begin
    wait for 2 us;
    assert false report "HFT_V044_WATCHDOG_FAIL latency monitor" severity failure;
    finish;
  end process;
  stimulus:process
    file passfile:text;
    variable ln:line;
    procedure cycle(constant f,c:std_logic) is
    begin
      wait until falling_edge(clk);
      frame_end<=f;quote_commit<=c;
      wait until rising_edge(clk);
      wait for 1 ns;
    end procedure;
  begin
    cycle('0','0');cycle('0','0');
    rst<='0';
    cycle('1','0'); -- frame A
    cycle('1','0'); -- frame B
    cycle('0','0');
    cycle('0','1'); -- retire A, 3 cycles after arrival
    assert unsigned(last_cycles)=3 and unsigned(measured)=1 and
           unsigned(pending)=1 and unsigned(received)=2
      report "First latency correlation wrong" severity failure;
    cycle('1','1'); -- retire B and accept C, same cycle
    assert unsigned(last_cycles)=3 and unsigned(measured)=2 and
           unsigned(pending)=1 and unsigned(received)=3
      report "Simultaneous RX and commit accounting wrong" severity failure;
    cycle('0','1'); -- retire C, 1 cycle latency
    assert unsigned(last_cycles)=1 and unsigned(min_cycles)=1 and
           unsigned(max_cycles)=3 and unsigned(measured)=3 and unsigned(pending)=0
      report "Min/max or simultaneous sequence wrong" severity failure;
    cycle('0','1');
    assert uv='1' report "Missing sticky underflow detection" severity failure;
    rst<='1';cycle('0','0');rst<='0';
    assert uv='0' and ov='0' and unsigned(pending)=0
      report "Sticky reset recovery failed" severity failure;
    for i in 1 to 4 loop cycle('1','0'); end loop;
    assert unsigned(pending)=4 and unsigned(peak)=4
      report "Depth=4 should hold exactly four pending records" severity failure;
    cycle('1','0');
    assert ov='1' and unsigned(pending)=4
      report "Fifth push did not flag overflow or damaged existing entries" severity failure;
    rst<='1';cycle('0','0');rst<='0';
    assert ov='0' and unsigned(measured)=0 and unsigned(received)=0
      report "Overflow recovery via reset failed" severity failure;
    file_open(passfile,"HFT_V044_LATENCY_PASS.flag",write_mode);
    write(ln,string'("PASS tb_hft_v044_latency_monitor ordered min/max, simultaneous push/pop, sticky errors, reset recovery"));
    writeline(passfile,ln);file_close(passfile);
    report "PASS tb_hft_v044_latency_monitor" severity note;
    finish;
  end process;
end architecture;
