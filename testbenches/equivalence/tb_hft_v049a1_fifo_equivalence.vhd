-- SPDX-License-Identifier: MIT
-- Cycle-level A/B replay comparison against the V046 FIFO, VHDL-2008.
-- Test cases: variable frame lengths, grouped bursts, 1B/clk lookahead,
-- byte/last exactness, drain accounting, full FIFO fatal + reset recovery.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;
use std.textio.all;

entity tb_hft_v049a1_fifo_equivalence is end entity;
architecture test of tb_hft_v049a1_fifo_equivalence is
  constant C_N : natural := 20;
  type t_cycles is array(0 to C_N-1) of natural;
  signal clk : std_logic := '0';
  signal rst : std_logic := '1';
  signal rx_data : std_logic_vector(7 downto 0) := (others=>'0');
  signal rx_valid,rx_last,rx_user : std_logic := '0';
  signal parser_ready : std_logic := '1';
  signal orig_data,fast_data : std_logic_vector(7 downto 0);
  signal orig_valid,orig_last,orig_user,orig_fatal : std_logic;
  signal fast_valid,fast_last,fast_user,fast_fatal : std_logic;
  signal orig_reason,fast_reason : std_logic_vector(3 downto 0);
  signal orig_in,orig_out,fast_in,fast_out : std_logic_vector(31 downto 0);
  signal orig_occ,orig_hi,fast_occ,fast_hi : std_logic_vector(7 downto 0);
  signal orig_end_cycles,fast_end_cycles : t_cycles := (others=>0);
  signal orig_done,fast_done : natural range 0 to C_N := 0;
  signal test_overflow : std_logic := '0';
  signal cycle_no : natural := 0;
  function flen(i:natural) return natural is
  begin
    if i=18 then return 256; end if; -- BRAM slot stride boundary
    if i=19 then return 1; end if;  -- one-byte TLAST corner
    case i mod 4 is
      when 0 => return 64;
      when 1 => return 83;
      when 2 => return 100;
      when others => return 128;
    end case;
  end function;
  function pat(i,j:natural) return std_logic_vector is
  begin return std_logic_vector(to_unsigned((i*13+j*7+17) mod 256,8)); end function;
begin
  clk <= not clk after 4 ns;
  u_orig : entity work.hft_v046_frame_fifo
    generic map(G_FRAME_BYTES=>256,G_SLOT_BITS=>3)
    port map(clk=>clk,rst=>rst,rx_data=>rx_data,
      rx_valid=>rx_valid,rx_last=>rx_last,rx_user=>rx_user,
      parser_ready=>parser_ready,out_data=>orig_data,
      out_valid=>orig_valid,out_last=>orig_last,out_user=>orig_user,
      fatal=>orig_fatal,fatal_reason=>orig_reason,
      frames_in=>orig_in,frames_out=>orig_out,
      occupancy=>orig_occ,high_watermark=>orig_hi);
  u_fast : entity work.hft_v049a1_frame_fifo
    generic map(G_FRAME_BYTES=>256,G_SLOT_BITS=>3)
    port map(clk=>clk,rst=>rst,rx_data=>rx_data,
      rx_valid=>rx_valid,rx_last=>rx_last,rx_user=>rx_user,
      parser_ready=>parser_ready,out_data=>fast_data,
      out_valid=>fast_valid,out_last=>fast_last,out_user=>fast_user,
      fatal=>fast_fatal,fatal_reason=>fast_reason,
      frames_in=>fast_in,frames_out=>fast_out,
      occupancy=>fast_occ,high_watermark=>fast_hi);
  check_streams : process(clk)
    variable oi,fi,ob,fb:natural:=0;
    variable prior_fast_valid,prior_fast_last:std_logic:='0';
  begin
    if rising_edge(clk) then
      cycle_no <= cycle_no+1;
      if rst='1' then
        oi:=0;fi:=0;ob:=0;fb:=0;
        orig_done<=0;fast_done<=0;
        prior_fast_valid:='0';prior_fast_last:='0';
      elsif test_overflow='0' then
        assert orig_fatal='0' and fast_fatal='0'
          report "Unexpected FIFO fatal under admissible traffic" severity failure;
        if orig_valid='1' then
          assert oi<C_N and orig_data=pat(oi,ob) and
            (orig_last='1')=(ob=flen(oi)-1) and orig_user='0'
            report "Baseline FIFO emitted incorrect frame byte/last" severity failure;
          if orig_last='1' then
            orig_end_cycles(oi)<=cycle_no;
            oi:=oi+1;ob:=0;orig_done<=oi;
          else ob:=ob+1;end if;
        end if;
        if fast_valid='1' then
          assert fi<C_N and fast_data=pat(fi,fb) and
            (fast_last='1')=(fb=flen(fi)-1) and fast_user='0'
            report "Fast FIFO emitted incorrect frame byte/last" severity failure;
          if fb>0 then
            assert prior_fast_valid='1' and prior_fast_last='0'
              report "Fast FIFO inserted a bubble inside a frame" severity failure;
          end if;
          if fast_last='1' then
            fast_end_cycles(fi)<=cycle_no;
            fi:=fi+1;fb:=0;fast_done<=fi;
          else fb:=fb+1;end if;
        end if;
        prior_fast_valid:=fast_valid;prior_fast_last:=fast_last;
      end if;
    end if;
  end process;
  watchdog:process
  begin
    wait for 1 ms;
    assert false report "V049A1 FIFO equivalence watchdog" severity failure;
    finish;
  end process;
  stimulus : process
    file ff:text;
    variable ln:line;
    variable savings:natural:=0;
  begin
    wait for 50 ns;
    wait until falling_edge(clk);rst<='0';
    -- Distinct 64/83/100/128-byte packets. First 12 have idle gaps;
    -- final 8 are sent back-to-back to exercise dual-port BRAM overlap.
    for i in 0 to C_N-1 loop
      for j in 0 to flen(i)-1 loop
        wait until falling_edge(clk);
        rx_valid<='1'; rx_data<=pat(i,j);
        if j=flen(i)-1 then rx_last<='1';else rx_last<='0';end if;
      end loop;
      wait until falling_edge(clk);
      rx_valid<='0';rx_last<='0';
      if i<12 then
        for k in 1 to 310 loop wait until falling_edge(clk);end loop;
      end if;
    end loop;
    for t in 0 to 50000 loop
      wait until rising_edge(clk);
      exit when orig_done=C_N and fast_done=C_N;
      if t=50000 then assert false report "FIFO drain timeout" severity failure;end if;
    end loop;
    wait until falling_edge(clk);
    assert unsigned(orig_in)=C_N and unsigned(fast_in)=C_N and
           unsigned(orig_out)=C_N and unsigned(fast_out)=C_N and
           unsigned(orig_occ)=0 and unsigned(fast_occ)=0
      report "FIFO frame accounting or drain invariant failed" severity failure;
    file_open(ff,"HFT_V049A1_FIFO_CYCLE_COMPARE.csv",write_mode);
    write(ln,string'("frame,length,old_last_cycle,new_last_cycle,saved_cycles"));writeline(ff,ln);
    for i in 0 to C_N-1 loop
      assert orig_end_cycles(i)>=fast_end_cycles(i)
        report "Fast FIFO was slower on frame " & integer'image(i) severity failure;
      if flen(i)>1 then
        assert orig_end_cycles(i)>fast_end_cycles(i)
          report "No replay speedup on multi-byte frame " & integer'image(i) severity failure;
      end if;
      savings:=savings+(orig_end_cycles(i)-fast_end_cycles(i));
      write(ln,i);write(ln,string'(","));write(ln,flen(i));write(ln,string'(","));
      write(ln,orig_end_cycles(i));write(ln,string'(","));
      write(ln,fast_end_cycles(i));write(ln,string'(","));
      write(ln,orig_end_cycles(i)-fast_end_cycles(i));writeline(ff,ln);
    end loop;
    file_close(ff);
    report "FIFO_A_B total_saved_cycles=" & integer'image(savings) severity note;
    -- No consumer ready: 9 complete 64-byte frames must fail closed at depth 8.
    wait until falling_edge(clk);rst<='1';test_overflow<='1';parser_ready<='0';
    for k in 1 to 3 loop wait until falling_edge(clk);end loop;
    rst<='0';
    for i in 0 to 8 loop
      for j in 0 to 63 loop
        wait until falling_edge(clk);
        rx_valid<='1';rx_data<=pat(i,j);
        if j=63 then rx_last<='1';else rx_last<='0';end if;
      end loop;
      wait until falling_edge(clk);rx_valid<='0';rx_last<='0';
    end loop;
    wait until falling_edge(clk);
    assert orig_fatal='1' and fast_fatal='1' and
           orig_reason=x"1" and fast_reason=x"1"
      report "Full-FIFO fail-closed reason was not preserved" severity failure;
    wait until falling_edge(clk);rst<='1';
    for k in 1 to 3 loop wait until falling_edge(clk);end loop;
    rst<='0';
    for k in 1 to 3 loop wait until falling_edge(clk);end loop;
    assert orig_fatal='0' and fast_fatal='0' and
           unsigned(orig_occ)=0 and unsigned(fast_occ)=0
      report "FIFO failed to recover from controlled reset" severity failure;
    -- An invalid MAC frame must still poison both FIFOs with reason x3.
    wait until falling_edge(clk);rx_user<='1';rx_valid<='1';rx_last<='1';
    wait until falling_edge(clk);rx_user<='0';rx_valid<='0';rx_last<='0';
    assert orig_fatal='1' and fast_fatal='1' and
           orig_reason=x"3" and fast_reason=x"3"
      report "MAC RX user-error poison semantics changed" severity failure;
    file_open(ff,"HFT_V049A1_FIFO_EQUIVALENCE_PASS.flag",write_mode);
    write(ln,string'("PASS exact bytes, last, 1B/clock, 20 frames, FIFO overflow/reset, MAC error"));
    writeline(ff,ln);file_close(ff);
    report "PASS tb_hft_v049a1_fifo_equivalence" severity note;
    finish;
  end process;
end architecture;
