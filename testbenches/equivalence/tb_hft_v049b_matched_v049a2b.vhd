-- SPDX-License-Identifier: MIT
-- Matched-clock, matched-wire V049A2B vs V049B side-by-side comparison.
-- Both books observe EXACT same valid TX bytes in the same 125 MHz fixture.
-- Functional equivalence compares every event's symbol and full BBO quote.
-- Latency measured frame-end -> BBO commit with independent timestamp FIFOs.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;
use std.textio.all;
entity tb_hft_v049b_matched_v049a2b is end entity;
architecture test of tb_hft_v049b_matched_v049a2b is
  signal clk : std_logic := '0';
  signal rst : std_logic := '1';
  signal enable : std_logic := '0';
  signal data : std_logic_vector(7 downto 0);
  signal valid,last,user_err,txhit,txbad : std_logic;
  signal txframe,txbytes,txseq,txmap : std_logic_vector(31 downto 0);
  signal txidx : std_logic_vector(4 downto 0);
  signal txticker : std_logic_vector(63 downto 0);
  signal txlocate : std_logic_vector(15 downto 0);
  signal r47,r48,f47,f48,s47,s48,bv47,bv48,av47,av48 : std_logic;
  signal reason47,reason48:std_logic_vector(3 downto 0);
  signal seen47,acc47,ign47,msg47,issue47,next47,id47 : std_logic_vector(31 downto 0);
  signal seen48,acc48,ign48,msg48,issue48,next48,id48 : std_logic_vector(31 downto 0);
  signal type47,type48 : std_logic_vector(7 downto 0);
  signal active47,complete47,reject47,coll47,reuse47 : std_logic_vector(31 downto 0);
  signal active48,complete48,reject48,coll48,reuse48 : std_logic_vector(31 downto 0);
  signal sym47,sym48 : std_logic_vector(15 downto 0);
  signal bp47,bq47,ap47,aq47,seq47,levels47,fin47,fout47 : std_logic_vector(31 downto 0);
  signal bp48,bq48,ap48,aq48,seq48,levels48,fin48,fout48 : std_logic_vector(31 downto 0);
  signal occ47,hi47,occ48,hi48 : std_logic_vector(7 downto 0);
  signal class_valid,class_fast,class_fallback : std_logic;
  signal last47,min47,max47,c47,rx47,last48,min48,max48,c48,rx48 : std_logic_vector(31 downto 0);
  signal pending47,peak47,pending48,peak48 : std_logic_vector(7 downto 0);
  signal overflow47,underflow47,overflow48,underflow48 : std_logic;
  subtype q_t is std_logic_vector(145 downto 0);
  type quotes_t is array (1 to 48) of q_t;
  signal quotes47,quotes48 : quotes_t := (others=>(others=>'0'));
  signal prior47,prior48 : unsigned(31 downto 0) := (others=>'0');
  signal sum47,sum48 : unsigned(63 downto 0) := (others=>'0');
  signal fast_seen,fallback_seen : natural := 0;
begin
  clk <= not clk after 4 ns;
  u_tx : entity work.hft_v048r2_compressed_tx
    generic map(G_INTERFRAME_GAP=>16,G_GROUP_GAP=>32768)
    port map(clk=>clk,rst=>rst,rate_control_async=>x"00",
      enable=>enable,tready=>'1',tdata=>data,tvalid=>valid,
      tlast=>last,tuser=>user_err,frames_sent=>txframe,bytes_sent=>txbytes,
      next_seq_low=>txseq,event_index=>txidx,map_requests=>txmap,
      map_last_ticker=>txticker,map_last_locate=>txlocate,
      map_hit=>txhit,map_error=>txbad);
  u_v047: entity work.hft_v049a2b_feed_book
    port map(clk=>clk,rst=>rst,rx_tdata=>data,rx_tvalid=>valid,
      rx_tlast=>last,rx_tuser=>user_err,
      feed_ready=>r47,feed_fatal=>f47,fatal_reason=>reason47,
      packets_seen=>seen47,packets_accepted=>acc47,
      packets_ignored=>ign47,itch_messages=>msg47,
      commands_issued=>issue47,next_sequence_low=>next47,
      last_order_id_low=>id47,last_itch_type=>type47,
      active_orders=>active47,completed_ops=>complete47,
      rejected_ops=>reject47,collisions=>coll47,reused_slots=>reuse47,
      bbo_snapshot_valid=>s47,bbo_symbol=>sym47,bid_valid=>bv47,
      ask_valid=>av47,best_bid_price=>bp47,best_bid_qty=>bq47,
      best_ask_price=>ap47,best_ask_qty=>aq47,
      bbo_sequence=>seq47,bbo_levels=>levels47,
      fifo_frames_in=>fin47,fifo_frames_out=>fout47,
      fifo_occupancy=>occ47,fifo_high_watermark=>hi47,
      perf_path_valid=>open, perf_path_fast=>open,
      perf_path_fallback=>open);
  u_v048r2: entity work.hft_v049b_feed_book
    port map(clk=>clk,rst=>rst,rx_tdata=>data,rx_tvalid=>valid,
      rx_tlast=>last,rx_tuser=>user_err,
      feed_ready=>r48,feed_fatal=>f48,fatal_reason=>reason48,
      packets_seen=>seen48,packets_accepted=>acc48,
      packets_ignored=>ign48,itch_messages=>msg48,
      commands_issued=>issue48,next_sequence_low=>next48,
      last_order_id_low=>id48,last_itch_type=>type48,
      active_orders=>active48,completed_ops=>complete48,
      rejected_ops=>reject48,collisions=>coll48,reused_slots=>reuse48,
      bbo_snapshot_valid=>s48,bbo_symbol=>sym48,bid_valid=>bv48,
      ask_valid=>av48,best_bid_price=>bp48,best_bid_qty=>bq48,
      best_ask_price=>ap48,best_ask_qty=>aq48,
      bbo_sequence=>seq48,bbo_levels=>levels48,
      fifo_frames_in=>fin48,fifo_frames_out=>fout48,
      fifo_occupancy=>occ48,fifo_high_watermark=>hi48,
      perf_path_valid=>class_valid,perf_path_fast=>class_fast,
      perf_path_fallback=>class_fallback);
  u_lat47:entity work.hft_v044_latency_monitor
    port map(clk=>clk,rst=>rst,frame_end=>(valid and last),quote_commit=>s47,
      last_cycles=>last47,min_cycles=>min47,max_cycles=>max47,
      measured_count=>c47,rx_frame_count=>rx47,
      pending_count=>pending47,pending_peak=>peak47,
      overflow_sticky=>overflow47,underflow_sticky=>underflow47);
  u_lat48:entity work.hft_v044_latency_monitor
    port map(clk=>clk,rst=>rst,frame_end=>(valid and last),quote_commit=>s48,
      last_cycles=>last48,min_cycles=>min48,max_cycles=>max48,
      measured_count=>c48,rx_frame_count=>rx48,
      pending_count=>pending48,pending_peak=>peak48,
      overflow_sticky=>overflow48,underflow_sticky=>underflow48);
  counters: process(clk)
    variable v47,v48 : natural;
  begin
    if rising_edge(clk) then
      if rst='1' then
        prior47<=(others=>'0');prior48<=(others=>'0');
        sum47<=(others=>'0');sum48<=(others=>'0');
        fast_seen<=0;fallback_seen<=0;
      else
        if class_valid='1' then
          assert (class_fast xor class_fallback)='1'
            report "Invalid V049A2B one-hot path strobe" severity failure;
          if class_fast='1' then fast_seen<=fast_seen+1;
          else fallback_seen<=fallback_seen+1;end if;
        end if;
        if s47='1' then
          v47:=to_integer(unsigned(seq47));
          if v47>=1 and v47<=48 then
            quotes47(v47)<=sym47 & bv47 & av47 & bp47 & bq47 & ap47 & aq47;
          end if;
        end if;
        if s48='1' then
          v48:=to_integer(unsigned(seq48));
          if v48>=1 and v48<=48 then
            quotes48(v48)<=sym48 & bv48 & av48 & bp48 & bq48 & ap48 & aq48;
          end if;
        end if;
        if unsigned(c47)>prior47 then
          prior47<=unsigned(c47);sum47<=sum47+resize(unsigned(last47),64);
        end if;
        if unsigned(c48)>prior48 then
          prior48<=unsigned(c48);sum48<=sum48+resize(unsigned(last48),64);
        end if;
      end if;
    end if;
  end process;
  watchdog:process begin
    wait for 10 ms;
    assert false report "Matched V049A2B/V049B watchdog" severity failure;
    finish;
  end process;
  stimulus:process
    file f:text; variable l:line;
  begin
    wait for 51 ns;wait until falling_edge(clk);rst<='0';enable<='1';
    for n in 0 to 1100000 loop
      wait until rising_edge(clk);wait for 1 ns;
      exit when unsigned(seq47)=48 and unsigned(seq48)=48 and
                unsigned(c47)=48 and unsigned(c48)=48 and
                unsigned(txframe)>=48;
      assert n<1100000 report "V049A2B/V049B shared workload did not complete" severity failure;
    end loop;
    wait until falling_edge(clk);enable<='0';
    for n in 0 to 7 loop wait until falling_edge(clk);end loop;
    assert f47='0' and f48='0' and txbad='0'
      report "V049A2B/V049B fatal condition" severity failure;
    assert overflow47='0' and overflow48='0' and underflow47='0' and underflow48='0'
      report "V049A2B/V049B latency timestamp pairing invalid" severity failure;
    assert unsigned(acc47)=48 and unsigned(acc48)=48 and
           unsigned(seq47)=48 and unsigned(seq48)=48
      report "V049A2B/V049B event counts differ" severity failure;
    for k in 1 to 48 loop
      assert quotes47(k)=quotes48(k)
        report "V049A2B/V049B mismatched quote at event " & integer'image(k) severity failure;
    end loop;
    assert fast_seen>0 and fallback_seen>0 and fast_seen+fallback_seen=48
      report "A2B fast/fallback evidence not complete" severity failure;
    file_open(f,"HFT_V049B_V049A2B_COMPARISON.csv",write_mode);
    write(l,string'("version,events,total_latency_cycles,mean_latency_cycles,minimum_cycles,maximum_cycles"));writeline(f,l);
    write(l,string'("V049A2B,48,"));write(l,to_integer(sum47));write(l,string'(","));
    write(l,real(to_integer(sum47))/48.0);write(l,string'(","));
    write(l,to_integer(unsigned(min47)));write(l,string'(","));
    write(l,to_integer(unsigned(max47)));writeline(f,l);
    write(l,string'("V049B,48,"));write(l,to_integer(sum48));write(l,string'(","));
    write(l,real(to_integer(sum48))/48.0);write(l,string'(","));
    write(l,to_integer(unsigned(min48)));write(l,string'(","));
    write(l,to_integer(unsigned(max48)));writeline(f,l);
    file_close(f);
    -- Only fallback cases accelerate. The 48-frame mix need not expose a
    -- positive aggregate speedup in every run; report, do not assume.
    assert sum48 <= sum47 + to_unsigned(48*2,64)
      report "Banked BBO introduced unexpected matched-latency regression" severity failure;
    file_open(f,"HFT_V049B_MATCHED_V049A2B_PASS.flag",write_mode);
    write(l,string'("PASS 48-event matched-wire V049A2B vs V049B oracle"));writeline(f,l);file_close(f);
    report "PASS V049A2B/V049B matched-wire comparison 48 events" severity note;
    finish;
  end process;
end architecture;
