-- SPDX-License-Identifier: MIT
-- RX predecoder self-test: valid, IPv4 checksum corruption, ignored port,
-- protocol violation, and forbidden MoldUDP64 count. No index/book writes.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;
use std.textio.all;
entity tb_hft_v049a2_predecode is end entity;
architecture test of tb_hft_v049a2_predecode is
  signal clk:std_logic:='0';
  signal rst,enable:std_logic:='1';
  signal tx_data,wire_data:std_logic_vector(7 downto 0);
  signal valid,last,usererr,hit,err:std_logic;
  signal frames,bytes,seq,maps:std_logic_vector(31 downto 0);
  signal idx:std_logic_vector(4 downto 0);
  signal ticker:std_logic_vector(63 downto 0);
  signal locate:std_logic_vector(15 downto 0);
  signal consume,head_valid,fatal:std_logic:='0';
  signal status:std_logic_vector(1 downto 0);
  signal why,reason:std_logic_vector(3 downto 0);
  signal session:std_logic_vector(79 downto 0);
  signal mold_sequence:std_logic_vector(63 downto 0);
  signal count:std_logic_vector(15 downto 0);
  signal pend:std_logic_vector(12 downto 0);
  signal frame_idx:natural range 0 to 100:=0;
  signal pos:natural range 0 to 1536:=0;
  signal verified:natural range 0 to 48:=0;
begin
  clk<=not clk after 4 ns;
  u_tx:entity work.hft_v048r2_compressed_tx
    generic map(G_INTERFRAME_GAP=>16,G_GROUP_GAP=>32768)
    port map(clk=>clk,rst=>rst,rate_control_async=>x"00",
      enable=>enable,tready=>'1',tdata=>tx_data,tvalid=>valid,
      tlast=>last,tuser=>usererr,frames_sent=>frames,bytes_sent=>bytes,
      next_seq_low=>seq,event_index=>idx,map_requests=>maps,
      map_last_ticker=>ticker,map_last_locate=>locate,
      map_hit=>hit,map_error=>err);
  -- One invalid IPv4 checksum, one ignored UDP destination port,
  -- one invalid IPv4 protocol, and one forbidden Mold message-count.
  wire_data <= tx_data xor x"01" when
      (frame_idx=7 and pos=24) or
      (frame_idx=19 and pos=37) or
      (frame_idx=31 and pos=23) else
      x"FF" when frame_idx=43 and (pos=60 or pos=61) else
      tx_data;
  u_pre:entity work.hft_v049a2_stream_predecode
    port map(clk=>clk,rst=>rst,rx_data=>wire_data,
      rx_valid=>valid,rx_last=>last,rx_user=>usererr,
      consume=>consume,head_valid=>head_valid,
      head_status=>status,head_reason=>why,
      head_session=>session,head_sequence=>mold_sequence,
      head_count=>count,head_payload_end=>pend,
      fatal=>fatal,fatal_reason=>reason);
  wire_count:process(clk)
  begin
    if rising_edge(clk) then
      if rst='1' then frame_idx<=0;pos<=0;
      elsif valid='1' then
        if last='1' then frame_idx<=frame_idx+1;pos<=0;
        else pos<=pos+1;end if;
      end if;
    end if;
  end process;
  scoreboard:process(clk)
    variable k:natural;
    variable expected_len:natural;
  begin
    if rising_edge(clk) then
      if rst='1' then verified<=0;consume<='0';
      else
        consume<='0';
        if head_valid='1' and consume='0' then
          k:=verified;
          assert k<48 report "unexpected extra predecoder metadata" severity failure;
          expected_len:=100;
          if (k mod 24)>=12 then expected_len:=83;end if;
          assert unsigned(mold_sequence)=to_unsigned(k+1,64)
            report "predecoder Mold sequence misaligned" severity failure;
          assert unsigned(pend)=to_unsigned(expected_len,13)
            report "predecoder UDP payload end misaligned" severity failure;
          if k=7 then
            assert status="10" and why=x"3"
              report "bad IPv4 checksum not rejected" severity failure;
          elsif k=19 then
            assert status="01" report "wrong UDP port not ignored" severity failure;
          elsif k=31 then
            assert status="10" and why=x"2"
              report "wrong IP protocol not rejected" severity failure;
          elsif k=43 then
            assert status="10" and why=x"A"
              report "Mold 65535 message count not rejected" severity failure;
          else
            assert status="00" and unsigned(count)=to_unsigned(1,16)
              report "valid packet incorrectly rejected" severity failure;
          end if;
          verified<=verified+1;
          consume<='1';
        end if;
      end if;
    end if;
  end process;
  watchdog:process begin
    wait for 10 ms;
    assert false report "V049A2 predecoder timed out" severity failure;
    finish;
  end process;
  stimulus:process
    file f:text;variable l:line;
  begin
    rst<='1';enable<='0';
    wait for 51 ns;wait until falling_edge(clk);rst<='0';enable<='1';
    for n in 0 to 1150000 loop
      wait until rising_edge(clk);wait for 1 ns;
      exit when verified=48;
    end loop;
    wait until falling_edge(clk);enable<='0';
    assert verified=48 and unsigned(frames)=48 and err='0' and fatal='0'
      report "predecoder packet suite did not complete" severity failure;
    file_open(f,"HFT_V049A2_PREDECODE_PASS.flag",write_mode);
    write(l,string'("PASS 48 frames; IPv4 checksum, ignored port, protocol, Mold count negatives"));
    writeline(f,l);file_close(f);
    report "PASS tb_hft_v049a2_predecode 48 frames 4 negative checks" severity note;
    finish;
  end process;
end architecture;
