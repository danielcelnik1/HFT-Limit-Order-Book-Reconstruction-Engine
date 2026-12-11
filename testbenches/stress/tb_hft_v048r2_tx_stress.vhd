-- SPDX-License-Identifier: MIT
-- 1536 compact recipes + first wrap: every packet checked on wire,
-- including 64-bit IDs, per-group prices/quantities, seq, and backpressure.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;
use std.textio.all;
entity tb_hft_v048r2_tx_stress is end;
architecture sim of tb_hft_v048r2_tx_stress is
  signal clk : std_logic := '0';signal rst : std_logic := '1';
  signal enable : std_logic := '0';signal tready : std_logic := '0';
  signal rate_code : std_logic_vector(7 downto 0) := x"A9";
  signal d : std_logic_vector(7 downto 0);
  signal v,l,u,hit,bad : std_logic;
  signal frames,bytes,seq,requests : std_logic_vector(31 downto 0);
  signal event_idx : std_logic_vector(4 downto 0);
  signal ticker : std_logic_vector(63 downto 0);
  signal locate : std_logic_vector(15 downto 0);
  signal verified : natural range 0 to 1537 := 0;
  signal did_stall : std_logic := '0';
  function price_base(s:natural) return natural is
  begin
    case s is when 0=>return 1925000;when 1=>return 3502000;
    when others=>return 1251000;end case;
  end function;
  function offset(s:natural) return natural is
  begin
    case s is when 0=>return 0;when 1=>return 1000;
    when 2=>return 500;when others=>return 800;end case;
  end function;
  function qty_base(s:natural) return natural is
  begin
    case s is when 0=>return 100;when 1=>return 150;
    when 2=>return 200;when others=>return 75;end case;
  end function;
begin
  clk<=not clk after 4 ns;
  dut: entity work.hft_v048r2_compressed_tx
    generic map(G_INTERFRAME_GAP=>1,G_GROUP_GAP=>32768)
    port map(clk=>clk,rst=>rst,enable=>enable,tready=>tready,
      rate_control_async=>rate_code,
      tdata=>d,tvalid=>v,tlast=>l,tuser=>u,
      frames_sent=>frames,bytes_sent=>bytes,next_seq_low=>seq,
      event_index=>event_idx,map_requests=>requests,
      map_last_ticker=>ticker,map_last_locate=>locate,
      map_hit=>hit,map_error=>bad);
  watchdog: process
  begin
    wait for 6 ms;
    assert false report "1537-frame compressed TX watchdog" severity failure;
    finish;
  end process;
  ready_driver: process
    variable k:natural:=0;
  begin
    wait until falling_edge(clk);
    k:=k+1;
    if rst='1' or k mod 17=0 or k mod 17=1 then tready<='0';
    else tready<='1';end if;
  end process;
  monitor: process
    variable was_stalled:boolean:=false;
    variable held_d:std_logic_vector(7 downto 0):=(others=>'0');
    variable held_l,held_u:std_logic:='0';
    variable n:natural range 0 to 1537:=0;
    variable p:natural range 0 to 100:=0;
    variable e,group_id,sym,slot,expected_len:natural;
    variable seqfield,orderfield,qtyfield,pricefield:unsigned(63 downto 0):=(others=>'0');
    variable locatefield:unsigned(15 downto 0):=(others=>'0');
  begin
    wait until rising_edge(clk);
    if rst='1' then
      was_stalled:=false;n:=0;p:=0;verified<=0;did_stall<='0';
    else
      if was_stalled then
        assert v='1' and d=held_d and l=held_l and u=held_u
          report "AXI TX data/sideband changed during stall" severity failure;
      end if;
      was_stalled:=v='1' and tready='0';
      if was_stalled then held_d:=d;held_l:=l;held_u:=u;did_stall<='1';end if;
      assert bad='0' and u='0' report "ROM/mapper unexpected fatal" severity failure;
      if v='1' and tready='1' then
        assert n<1537 report "Extra frame after stopping" severity failure;
        e:=n mod 24;group_id:=(n/24) mod 64;
        sym:=e mod 3;
        if e<12 then slot:=e/3;expected_len:=100;
        else slot:=3-(e-12)/3;expected_len:=83;end if;
        if p=0 then seqfield:=(others=>'0');orderfield:=(others=>'0');
          qtyfield:=(others=>'0');pricefield:=(others=>'0');
          locatefield:=(others=>'0');end if;
        if p>=52 and p<=59 then
          seqfield:=shift_left(seqfield,8) or resize(unsigned(d),64);
        elsif p=65 or p=66 then
          locatefield:=shift_left(locatefield,8) or resize(unsigned(d),16);
        elsif p>=75 and p<=82 then
          orderfield:=shift_left(orderfield,8) or resize(unsigned(d),64);
        elsif e<12 and p>=84 and p<=87 then
          qtyfield:=shift_left(qtyfield,8) or resize(unsigned(d),64);
        elsif e<12 and p>=96 and p<=99 then
          pricefield:=shift_left(pricefield,8) or resize(unsigned(d),64);
        end if;
        if l='1' then
          assert p+1=expected_len report "ITCH frame size mismatch" severity failure;
          assert seqfield=to_unsigned(n+1,64) report "Mold sequence gap" severity failure;
          assert locatefield=to_unsigned(66+sym,16) report "Stock locate mismatch" severity failure;
          assert orderfield=to_unsigned((n/24)*12+slot*3+sym+1,64)
            report "Order ID uniqueness failure" severity failure;
          if e<12 then
            assert qtyfield=to_unsigned(qty_base(slot)+10*sym+group_id,64)
              report "Group-encoded quantity mismatch" severity failure;
            assert pricefield=to_unsigned(price_base(sym)+offset(slot)+group_id*10,64)
              report "Group-encoded price mismatch" severity failure;
          end if;
          n:=n+1;verified<=n;p:=0;
        else
          p:=p+1;
        end if;
      end if;
    end if;
  end process;
  stimulus:process
    file f:text;variable ln:line;
  begin
    wait for 51 ns;wait until falling_edge(clk);rst<='0';enable<='1';
    for n in 0 to 650000 loop
      wait until rising_edge(clk);wait for 1 ns;
      exit when unsigned(frames)=1537 and verified=1537;
      assert n<650000 report "1537 compressed TX frame timeout" severity failure;
    end loop;
    wait until falling_edge(clk);enable<='0';
    assert verified=1537 and unsigned(requests)=1537 and
           unsigned(seq)=1538 and did_stall='1' and bad='0'
      report "ROM rollover or AXI-stream accounting failed" severity failure;
    file_open(f,"HFT_V048R2_TX_STRESS_PASS.flag",write_mode);
    write(ln,string'("PASS tb_hft_v048r2_tx_stress 1537 frames packet bytes wrap continuous sequences stall-safe"));
    writeline(f,ln);file_close(f);
    report "PASS tb_hft_v048r2_tx_stress" severity note;
    finish;
  end process;
end architecture;
