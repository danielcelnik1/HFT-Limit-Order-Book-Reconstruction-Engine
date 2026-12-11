-- SPDX-License-Identifier: MIT
-- Bounded eight-frame FIFO stress, exact byte order, overflow/fail-closed,
-- MAC error, reset recovery; 125 MHz VHDL-2008 checks.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;
use std.textio.all;
entity tb_hft_v046_fifo_bram is end entity;
architecture sim of tb_hft_v046_fifo_bram is
 signal clk : std_logic := '0';
 signal rst : std_logic := '1';
 signal din : std_logic_vector(7 downto 0) := (others=>'0');
 signal vin,lin,uin : std_logic := '0';
 signal ready : std_logic := '0';
 signal dout : std_logic_vector(7 downto 0);
 signal vout,lout,uout,fatal : std_logic;
 signal reason : std_logic_vector(3 downto 0);
 signal fin,fout : std_logic_vector(31 downto 0);
 signal occ,hi : std_logic_vector(7 downto 0);
 signal observed : natural := 0;
 signal stop_check : std_logic := '0';
begin
 clk<=not clk after 4 ns;
 dut : entity work.hft_v046_frame_fifo
   generic map(G_FRAME_BYTES=>64,G_SLOT_BITS=>3)
   port map(clk=>clk,rst=>rst,rx_data=>din,rx_valid=>vin,
     rx_last=>lin,rx_user=>uin,parser_ready=>ready,
     out_data=>dout,out_valid=>vout,out_last=>lout,out_user=>uout,
     fatal=>fatal,fatal_reason=>reason,frames_in=>fin,
     frames_out=>fout,occupancy=>occ,high_watermark=>hi);
 watchdog: process begin
   wait for 300 us;
   assert false report "FIFO watchdog timeout" severity failure;
   finish;
 end process;
 monitor : process(clk)
   variable frame_i,byte_i : natural := 0;
 begin
   if rising_edge(clk) then
     if rst='1' then frame_i:=0;byte_i:=0;observed<=0;
     elsif vout='1' and stop_check='0' then
       assert uout='0' report "Replay TUSER unexpectedly asserted" severity failure;
       assert dout=std_logic_vector(to_unsigned(frame_i*8+byte_i,8))
         report "FIFO byte corruption/order violation" severity failure;
       if byte_i=3 then
         assert lout='1' report "Missing TLAST at frame boundary" severity failure;
         frame_i:=frame_i+1;byte_i:=0;observed<=frame_i;
       else
         assert lout='0' report "Early TLAST" severity failure;
         byte_i:=byte_i+1;
       end if;
     end if;
   end if;
 end process;
 stim : process
  file pf : text;
  variable ln : line;
  procedure send_frame(constant i : natural) is
  begin
    for b in 0 to 3 loop
      wait until falling_edge(clk);
      din<=std_logic_vector(to_unsigned(i*8+b,8));
      vin<='1';
      if b=3 then lin<='1'; else lin<='0'; end if;
      uin<='0';
    end loop;
    wait until falling_edge(clk);vin<='0';lin<='0';
  end procedure;
 begin
   wait for 40 ns; wait until falling_edge(clk); rst<='0';
   -- The consumer is blocked: prove all eight independent slots survive.
   for i in 0 to 7 loop send_frame(i); end loop;
   wait until rising_edge(clk);wait for 1 ns;
   assert unsigned(fin)=8 and unsigned(occ)=8 and unsigned(hi)=8
     report "FIFO did not hold exactly eight complete frames" severity failure;
   assert fatal='0' report "Unexpected fatal at legal capacity" severity failure;
   wait until falling_edge(clk);ready<='1';
   for t in 0 to 200 loop
     wait until rising_edge(clk); wait for 1 ns;
     exit when unsigned(fout)=8;
   end loop;
   assert unsigned(fout)=8 and observed=8
      report "Did not replay all eight frames" severity failure;
   assert unsigned(occ)=0 and fatal='0' and unsigned(hi)=8
      report "FIFO drain counter mismatch" severity failure;
   -- Reset and refill while blocked; ninth frame must fail CLOSED.
   wait until falling_edge(clk);rst<='1';ready<='0';
   wait until falling_edge(clk);rst<='0';stop_check<='1';
   for i in 0 to 7 loop send_frame(i); end loop;
   send_frame(0);
   wait until rising_edge(clk);wait for 1 ns;
   assert fatal='1' and reason=x"1" report "Overflow not fail-closed" severity failure;
   -- Explicit reset must clear sticky condition.
   wait until falling_edge(clk);rst<='1';
   wait until rising_edge(clk);wait for 1 ns;
   assert fatal='0' and unsigned(fin)=0 and unsigned(occ)=0
      report "Reset did not clear sticky overflow" severity failure;
   wait until falling_edge(clk);rst<='0';
   wait until falling_edge(clk);uin<='1';vin<='1';din<=x"FF";lin<='1';
   wait until falling_edge(clk);vin<='0';uin<='0';lin<='0';
   wait until rising_edge(clk);wait for 1 ns;
   assert fatal='1' and reason=x"3" report "MAC error did not poison FIFO" severity failure;
   file_open(pf,"HFT_V046_FIFO_BRAM_PASS.flag",write_mode);
   write(ln,string'("PASS tb_hft_v046_fifo_bram 8-slot queue order overflow MAC error reset"));
   writeline(pf,ln);file_close(pf);
   report "PASS tb_hft_v046_fifo_bram" severity note;
   finish;
 end process;
end architecture;
