-- SPDX-License-Identifier: MIT
-- Complete-frame preservation, drain, overflow, MAC error, reset tests.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use std.env.all;
entity tb_hft_v043_frame_fifo is end entity;
architecture sim of tb_hft_v043_frame_fifo is
  signal clk : std_logic := '0'; signal rst : std_logic := '1';
  signal din,dout:std_logic_vector(7 downto 0) := (others=>'0');
  signal vin,lin,uin,ready,vout,lout,uout,fatal:std_logic:='0';
  signal reason:std_logic_vector(3 downto 0);
  signal fin,fout:std_logic_vector(31 downto 0);
  signal occ,high:std_logic_vector(7 downto 0);
begin
  -- Independent, finite simulation watchdog. Reached only on hang/deadlock.
  watchdog : process
  begin
    wait for 1 ms;
    assert false report "HFT_V043_WATCHDOG_FAIL tb_hft_v043_frame_fifo after 1 ms" severity failure;
    finish;
  end process;
  clk<=not clk after 4 ns;
  dut:entity work.hft_v043_frame_fifo generic map(G_FRAME_BYTES=>64,G_SLOT_BITS=>2)
    port map(clk=>clk,rst=>rst,rx_data=>din,rx_valid=>vin,rx_last=>lin,rx_user=>uin,
      parser_ready=>ready,out_data=>dout,out_valid=>vout,out_last=>lout,out_user=>uout,
      fatal=>fatal,fatal_reason=>reason,frames_in=>fin,frames_out=>fout,
      occupancy=>occ,high_watermark=>high);
  stimulus:process
    procedure send_frame(constant id:natural) is
    begin
      for k in 0 to 3 loop
        wait until falling_edge(clk);
        vin<='1'; din<=std_logic_vector(to_unsigned(id*16+k,8));
        if k=3 then lin<='1'; else lin<='0';end if;
      end loop;
      wait until falling_edge(clk);vin<='0';lin<='0';
    end procedure;
    file f:text;variable l:line;
    variable count: natural;
  begin
    wait for 40 ns;wait until falling_edge(clk);rst<='0';
    send_frame(1);send_frame(2);send_frame(3);send_frame(4);
    wait for 1 ns;
    assert unsigned(occ)=4 and unsigned(high)=4 and unsigned(fin)=4
      report "Four queued frames not retained" severity failure;
    ready<='1';count:=0;
    for cyc in 0 to 100 loop
      wait until falling_edge(clk);
      if vout='1' then
        assert dout=std_logic_vector(to_unsigned(16*(1+count/4)+count mod 4,8))
          report "FIFO replay data or order incorrect" severity failure;
        assert uout='0' report "Unexpected MAC error on FIFO replay" severity failure;
        if count mod 4=3 then
          assert lout='1' report "Missing replay TLAST" severity failure;
        else
          assert lout='0' report "Early replay TLAST" severity failure;
        end if;
        count:=count+1;
        if count=16 then exit;end if;
      end if;
    end loop;
    assert count=16 report "Failed to replay four queued frames" severity failure;
    wait for 20 ns;
    assert unsigned(fout)=4 and unsigned(occ)=0 and fatal='0'
      report "FIFO did not drain cleanly" severity failure;
    ready<='0';
    send_frame(1);send_frame(2);send_frame(3);send_frame(4);send_frame(5);
    wait for 15 ns;
    assert fatal='1' and reason=x"1" report "FIFO overflow must poison" severity failure;
    for i in 1 to 5 loop wait until rising_edge(clk); end loop;
    assert fatal='1' and vout='0'
      report "FIFO full-queue poison failed to remain latched" severity failure;
    wait until falling_edge(clk);rst<='1';
    wait until falling_edge(clk);rst<='0';
    wait until falling_edge(clk);vin<='1';lin<='1';uin<='1';din<=x"42";
    wait until falling_edge(clk);vin<='0';lin<='0';uin<='0';
    wait for 1 ns;
    assert fatal='1' and reason=x"3" report "Bad MAC frame must poison" severity failure;
    for i in 1 to 5 loop wait until rising_edge(clk); end loop;
    assert fatal='1' and vout='0'
      report "FIFO MAC-error poison failed to remain latched" severity failure;
    file_open(f,"HFT_V043_FIFO_PASS.flag",write_mode);
    write(l,string'("PASS tb_hft_v043_frame_fifo cases=drain,order,overflow,bad_mac"));
    writeline(f,l);file_close(f);
    report "PASS tb_hft_v043_frame_fifo" severity note;
    finish;
  end process;
end architecture;
