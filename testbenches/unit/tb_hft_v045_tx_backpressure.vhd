-- SPDX-License-Identifier: MIT
-- AXI-stream stall correctness: no TX byte, sideband, or sequence may change
-- while TVALID=1 and TREADY=0; six real-name ticker->ID packets verified.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;
use std.textio.all;
entity tb_hft_v045_tx_backpressure is end entity;
architecture sim of tb_hft_v045_tx_backpressure is
  signal clk : std_logic := '0';
  signal rst : std_logic := '1';
  signal enable : std_logic := '0';
  signal ready : std_logic := '0';
  signal d : std_logic_vector(7 downto 0);
  signal v,last,u : std_logic;
  signal frames,bytes,seq,requests : std_logic_vector(31 downto 0);
  signal event_index : std_logic_vector(4 downto 0);
  signal ticker : std_logic_vector(63 downto 0);
  signal locate : std_logic_vector(15 downto 0);
  signal hit,bad : std_logic;
  signal checked : natural range 0 to 6 := 0;
  signal saw_stall : std_logic := '0';
begin
  clk <= not clk after 4 ns;
  dut: entity work.hft_v045_multistock_tx
    generic map(G_INTERFRAME_GAP=>4,G_GROUP_GAP=>20)
    port map(clk=>clk,rst=>rst,enable=>enable,tready=>ready,
      tdata=>d,tvalid=>v,tlast=>last,tuser=>u,
      frames_sent=>frames,bytes_sent=>bytes,next_seq_low=>seq,
      event_index=>event_index,map_requests=>requests,
      map_last_ticker=>ticker,map_last_locate=>locate,
      map_hit=>hit,map_error=>bad);
  watchdog: process
  begin
    wait for 200 us;
    assert false report "TX backpressure watchdog" severity failure;
    finish;
  end process;
  ready_driver: process
    variable cycle : natural := 0;
  begin
    wait until falling_edge(clk);
    if rst='1' then
      ready<='0';cycle:=0;
    else
      cycle:=cycle+1;
      if (cycle mod 7)=0 or (cycle mod 7)=1 or (cycle mod 13)=0 then
        ready<='0';
      else
        ready<='1';
      end if;
    end if;
  end process;
  monitor: process
    variable was_stalled : boolean := false;
    variable held_d : std_logic_vector(7 downto 0) := (others=>'0');
    variable held_last,held_u : std_logic := '0';
    variable pos : natural range 0 to 100 := 0;
    variable frame : natural range 0 to 6 := 0;
    variable sid : unsigned(15 downto 0) := (others=>'0');
    variable seqno : unsigned(63 downto 0) := (others=>'0');
    variable name : unsigned(63 downto 0) := (others=>'0');
  begin
    wait until rising_edge(clk);
    if rst='1' then
      was_stalled:=false;frame:=0;pos:=0;checked<=0;saw_stall<='0';
    else
      if was_stalled then
        assert v='1' and d=held_d and last=held_last and u=held_u
          report "AXI byte/sideband changed during backpressure" severity failure;
      end if;
      was_stalled:=(v='1' and ready='0');
      if was_stalled then
        held_d:=d;held_last:=last;held_u:=u;saw_stall<='1';
      end if;
      assert bad='0' and u='0' report "Transmitter mapper/tuser error" severity failure;
      if v='1' and ready='1' then
        assert frame<6 report "Unexpected seventh packet before stop" severity failure;
        if pos=0 then sid:=(others=>'0');seqno:=(others=>'0');name:=(others=>'0');end if;
        if pos>=52 and pos<=59 then
          seqno:=shift_left(seqno,8) or resize(unsigned(d),64);
        elsif pos=65 or pos=66 then
          sid:=shift_left(sid,8) or resize(unsigned(d),16);
        elsif pos>=88 and pos<=95 then
          name:=shift_left(name,8) or resize(unsigned(d),64);
        end if;
        if last='1' then
          assert pos=99 report "Wrong add-frame byte length under stalls" severity failure;
          assert seqno=to_unsigned(frame+1,64) report "Mold sequence corrupted by backpressure" severity failure;
          assert sid=to_unsigned(66+(frame mod 3),16)
            report "Ticker stock-locate corrupted by stalls" severity failure;
          case frame mod 3 is
            when 0 => assert name=x"4141504C20202020" report "AAPL ticker incorrect" severity failure;
            when 1 => assert name=x"4D53465420202020" report "MSFT ticker incorrect" severity failure;
            when others => assert name=x"4E56444120202020" report "NVDA ticker incorrect" severity failure;
          end case;
          frame:=frame+1;checked<=frame;pos:=0;
        else
          pos:=pos+1;
        end if;
      end if;
    end if;
  end process;
  stimulus: process
    file f:text;
    variable ln:line;
  begin
    wait for 47 ns;wait until falling_edge(clk);rst<='0';enable<='1';
    for n in 0 to 20000 loop
      wait until rising_edge(clk);wait for 1 ns;
      exit when unsigned(frames)=6 and checked=6;
      if n=20000 then assert false report "Six stalled frames timeout" severity failure;end if;
    end loop;
    wait until falling_edge(clk);enable<='0';
    wait for 60 ns;
    assert checked=6 and unsigned(frames)=6 and
           unsigned(requests)=6 and unsigned(seq)=7 and
           unsigned(bytes)=600 and saw_stall='1' and hit='1' and bad='0'
      report "AXI stalled six-frame accounting wrong" severity failure;
    file_open(f,"HFT_V045_TX_BACKPRESSURE_PASS.flag",write_mode);
    write(ln,string'("PASS tb_hft_v045_tx_backpressure six packets stall stability and byte-level mapping"));
    writeline(f,ln);file_close(f);
    report "PASS tb_hft_v045_tx_backpressure" severity note;
    finish;
  end process;
end architecture;
