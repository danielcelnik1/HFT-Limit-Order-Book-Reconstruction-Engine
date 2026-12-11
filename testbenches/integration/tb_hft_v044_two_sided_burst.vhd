-- SPDX-License-Identifier: MIT
-- Finite complete-frame two-sided Ethernet/IPv4/UDP/MoldUDP64/ITCH
-- regression, including both BBO legs, FIFO burst/high-water and latency.
-- No physical Ethernet/IP models; exercises verified byte-level MAC AXIS.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;
use std.textio.all;
entity tb_hft_v044_two_sided_burst is end entity;
architecture sim of tb_hft_v044_two_sided_burst is
  signal clk : std_logic := '0';
  signal rst : std_logic := '1';
  signal en : std_logic := '0';
  signal tready : std_logic := '1';
  signal data : std_logic_vector(7 downto 0);
  signal valid, last, user_err : std_logic;
  signal tx_frames, tx_bytes, tx_seq : std_logic_vector(31 downto 0);
  signal event_index : std_logic_vector(2 downto 0);
  signal ready, fatal : std_logic;
  signal reason : std_logic_vector(3 downto 0);
  signal seen, accepted, ignored, msgs, issued, seq, last_id : std_logic_vector(31 downto 0);
  signal msg_type : std_logic_vector(7 downto 0);
  signal active, done, rejected, collisions, reused : std_logic_vector(31 downto 0);
  signal bbo_strobe, bid_valid, ask_valid : std_logic;
  signal bbo_sym : std_logic_vector(15 downto 0);
  signal bidp, bidq, askp, askq, bbo_seq, levels, fin, fout : std_logic_vector(31 downto 0);
  signal occ, high : std_logic_vector(7 downto 0);
  signal observed : natural range 0 to 16 := 0;
  signal prev_pulse : std_logic := '0';
  signal lat_last, lat_min, lat_max, lat_count, lat_rx_count : std_logic_vector(31 downto 0);
  signal pending, pending_peak : std_logic_vector(7 downto 0);
  signal lat_overflow, lat_underflow : std_logic;
  signal prev_frame_valid : std_logic := '0';
  signal tx_frame_length : natural range 0 to 100 := 0;
  signal tx_frame_idx : natural range 0 to 16 := 0;
  signal tx_mon_seq : natural range 1 to 17 := 1;
  signal tx_mold_byte0, tx_mold_byte1, tx_mold_byte2, tx_mold_byte3 : std_logic_vector(7 downto 0);
  signal tx_last_side : std_logic_vector(7 downto 0);
begin
  clk <= not clk after 4 ns;
  watchdog:process
  begin
    wait for 5 ms;
    assert false report "HFT_V044_WATCHDOG_FAIL two-sided burst test" severity failure;
    finish;
  end process;

  u_tx : entity work.hft_v044_two_sided_tx
    generic map(G_INTERFRAME_GAP=>16, G_GROUP_GAP=>32768)
    port map(clk=>clk,rst=>rst,enable=>en,tready=>tready,
      tdata=>data,tvalid=>valid,tlast=>last,tuser=>user_err,
      frames_sent=>tx_frames,bytes_sent=>tx_bytes,next_seq_low=>tx_seq,
      event_index=>event_index);
  u_book : entity work.hft_v043_feed_book
    port map(clk=>clk,rst=>rst,rx_tdata=>data,
      rx_tvalid=>(valid and tready),rx_tlast=>last,rx_tuser=>user_err,
      feed_ready=>ready,feed_fatal=>fatal,fatal_reason=>reason,
      packets_seen=>seen,packets_accepted=>accepted,packets_ignored=>ignored,
      itch_messages=>msgs,commands_issued=>issued,next_sequence_low=>seq,
      last_order_id_low=>last_id,last_itch_type=>msg_type,
      active_orders=>active,completed_ops=>done,rejected_ops=>rejected,
      collisions=>collisions,reused_slots=>reused,
      bbo_snapshot_valid=>bbo_strobe,bbo_symbol=>bbo_sym,
      bid_valid=>bid_valid,ask_valid=>ask_valid,
      best_bid_price=>bidp,best_bid_qty=>bidq,
      best_ask_price=>askp,best_ask_qty=>askq,
      bbo_sequence=>bbo_seq,bbo_levels=>levels,
      fifo_frames_in=>fin,fifo_frames_out=>fout,
      fifo_occupancy=>occ,fifo_high_watermark=>high);
  u_latency : entity work.hft_v044_latency_monitor
    port map(clk=>clk,rst=>rst,
      frame_end=>(valid and tready and last),quote_commit=>bbo_strobe,
      last_cycles=>lat_last,min_cycles=>lat_min,max_cycles=>lat_max,
      measured_count=>lat_count,rx_frame_count=>lat_rx_count,
      pending_count=>pending,pending_peak=>pending_peak,
      overflow_sticky=>lat_overflow,underflow_sticky=>lat_underflow);

  -- Every publication is checked, including intermediate two-sided quotes.
  monitor_quotes : process
    variable e : natural;
    variable b_v, a_v : std_logic;
    variable bp,bq,ap,aq : std_logic_vector(31 downto 0);
    variable nlevels : natural;
  begin
    wait until rising_edge(clk);
    wait for 1 ns;
    if rst='1' then
      observed<=0; prev_pulse<='0';
    else
      if bbo_strobe='1' then
        assert prev_pulse='0' report "BBO snapshot pulse wider than one clock" severity failure;
        assert observed<16 report "Unexpected extra BBO commit" severity failure;
        assert unsigned(bbo_seq)=to_unsigned(observed+1,32)
          report "Missing/duplicate quote sequence" severity failure;
        assert bbo_sym=x"0042" report "Incorrect stock locate" severity failure;
        e:=observed mod 8;
        case e is
          when 0 => b_v:='1';a_v:='0';bp:=x"001D5F88";bq:=x"00000064";ap:=(others=>'0');aq:=(others=>'0');nlevels:=1;
          when 1 => b_v:='1';a_v:='1';bp:=x"001D5F88";bq:=x"00000064";ap:=x"001D6370";aq:=x"00000096";nlevels:=2;
          when 2 => b_v:='1';a_v:='1';bp:=x"001D617C";bq:=x"000000C8";ap:=x"001D6370";aq:=x"00000096";nlevels:=3;
          when 3 => b_v:='1';a_v:='1';bp:=x"001D617C";bq:=x"000000C8";ap:=x"001D62A8";aq:=x"0000004B";nlevels:=4;
          when 4 => b_v:='1';a_v:='1';bp:=x"001D617C";bq:=x"000000C8";ap:=x"001D6370";aq:=x"00000096";nlevels:=3;
          when 5 => b_v:='1';a_v:='1';bp:=x"001D5F88";bq:=x"00000064";ap:=x"001D6370";aq:=x"00000096";nlevels:=2;
          when 6 => b_v:='1';a_v:='0';bp:=x"001D5F88";bq:=x"00000064";ap:=(others=>'0');aq:=(others=>'0');nlevels:=1;
          when others => b_v:='0';a_v:='0';bp:=(others=>'0');bq:=(others=>'0');ap:=(others=>'0');aq:=(others=>'0');nlevels:=0;
        end case;
        assert bid_valid=b_v and ask_valid=a_v
          report "Bid/ask validity incorrect after atomic commit" severity failure;
        assert bidp=bp and bidq=bq and askp=ap and askq=aq
          report "BBO numeric price/quantity mismatch" severity failure;
        assert unsigned(levels)=to_unsigned(nlevels,32)
          report "Price-level count mismatch" severity failure;
        assert unsigned(active)=to_unsigned(nlevels,32)
          report "L3 resting-order count mismatch" severity failure;
        assert fatal='0' report "Feed fatal during quote update" severity failure;
        observed<=observed+1;
      end if;
      prev_pulse<=bbo_strobe;
    end if;
  end process;

  stimulus : process
    file passfile : text;
    file diagfile : text;
    variable ln, dl : line;
    procedure snapshot(constant label_text : string) is
    begin
      write(dl,label_text);write(dl,string'(","));
      write(dl,now/1 ns);write(dl,string'(","));
      write(dl,to_integer(unsigned(tx_frames)));write(dl,string'(","));
      write(dl,to_integer(unsigned(fin)));write(dl,string'(","));
      write(dl,to_integer(unsigned(fout)));write(dl,string'(","));
      write(dl,to_integer(unsigned(high)));write(dl,string'(","));
      write(dl,to_integer(unsigned(accepted)));write(dl,string'(","));
      write(dl,to_integer(unsigned(done)));write(dl,string'(","));
      write(dl,to_integer(unsigned(bbo_seq)));write(dl,string'(","));
      write(dl,to_integer(unsigned(lat_count)));write(dl,string'(","));
      write(dl,to_integer(unsigned(lat_min)));write(dl,string'(","));
      write(dl,to_integer(unsigned(lat_max)));write(dl,string'(","));
      write(dl,to_integer(unsigned(pending)));write(dl,string'(","));
      write(dl,to_hstring(reason));
      writeline(diagfile,dl);
    end procedure;
  begin
    file_open(diagfile,"HFT_V044_TWO_SIDED_DIAG.csv",write_mode);
    write(dl,string'("phase,time_ns,tx_frames,fifo_in,fifo_out,fifo_peak,accepted,completed,bbo_seq,latency_count,min_cycles,max_cycles,pending,fatal_reason"));
    writeline(diagfile,dl);
    wait for 50 ns;
    wait until falling_edge(clk);rst<='0';
    for i in 0 to 4000 loop
      wait until rising_edge(clk);
      exit when ready='1';
      if i=4000 then
        snapshot("INIT_TIMEOUT");file_close(diagfile);
        assert false report "Level/order initialization timeout" severity failure;
      end if;
    end loop;
    assert fatal='0' report "Fatal before sending" severity failure;
    wait until falling_edge(clk);en<='1';
    for i in 0 to 150000 loop
      wait until rising_edge(clk);
      if i mod 4096=0 then snapshot("TRANSMIT"); end if;
      if fatal='1' then
        snapshot("FATAL_WHILE_TX");file_close(diagfile);
        assert false report "Two-sided burst triggered fatal reason=" & to_hstring(reason) severity failure;
      end if;
      exit when unsigned(tx_frames)=16;
      if i=150000 then
        snapshot("TX_TIMEOUT");file_close(diagfile);
        assert false report "16 real-format packets not transmitted" severity failure;
      end if;
    end loop;
    wait until falling_edge(clk);en<='0';
    snapshot("TX_HALTED");
    for i in 0 to 130000 loop
      wait until rising_edge(clk);
      if i mod 4096=0 then snapshot("DRAIN"); end if;
      if fatal='1' then
        snapshot("FATAL_DURING_DRAIN");file_close(diagfile);
        assert false report "Parser/index/level failure during drain reason=" & to_hstring(reason) severity failure;
      end if;
      exit when unsigned(accepted)=16 and unsigned(done)=16 and
                unsigned(bbo_seq)=16 and observed=16 and
                unsigned(fout)=16 and unsigned(lat_count)=16;
      if i=130000 then
        snapshot("DRAIN_TIMEOUT");file_close(diagfile);
        assert false report "16-frame burst drain timeout" severity failure;
      end if;
    end loop;
    wait until falling_edge(clk);
    snapshot("FINAL");
    assert unsigned(tx_frames)=16 and unsigned(tx_seq)=17
      report "TX did not stop after exactly 16 sequential packets" severity failure;
    assert unsigned(fin)=16 and unsigned(fout)=16 and
           unsigned(occ)=0 and unsigned(high)>=2
      report "Burst FIFO failed framing/ordering/high-water gate" severity failure;
    assert unsigned(seen)=16 and unsigned(accepted)=16 and
           unsigned(msgs)=16 and unsigned(issued)=16 and unsigned(done)=16
      report "MoldUDP64/ITCH reception/accounting not exactly 16" severity failure;
    assert unsigned(seq)=17 and unsigned(ignored)=0 and
           unsigned(rejected)=0 and unsigned(collisions)=0 and
           unsigned(active)=0 and unsigned(levels)=0
      report "Sequence, rejection or resting order state incorrect" severity failure;
    assert observed=16 and unsigned(bbo_seq)=16 and
           bid_valid='0' and ask_valid='0'
      report "Two-sided book did not return to empty after two scenarios" severity failure;
    assert unsigned(lat_count)=16 and unsigned(lat_rx_count)=16 and
           unsigned(pending)=0 and unsigned(pending_peak)>=2 and
           unsigned(lat_min)>0 and unsigned(lat_max)>=unsigned(lat_min)
      report "Latency interval tracker missed or corrupted frame pairing" severity failure;
    assert lat_overflow='0' and lat_underflow='0' and fatal='0'
      report "Unexpected sticky latency error or feed fatal" severity failure;
    file_close(diagfile);
    file_open(passfile,"HFT_V044_TWO_SIDED_BURST_PASS.flag",write_mode);
    write(ln,string'("PASS tb_hft_v044_two_sided_burst 16 frames, 16 exact two-sided quotes, FIFO burst, ordered latency"));
    writeline(passfile,ln);file_close(passfile);
    report "PASS tb_hft_v044_two_sided_burst" severity note;
    finish;
  end process;
end architecture;
