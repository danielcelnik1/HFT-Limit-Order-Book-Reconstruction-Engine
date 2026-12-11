-- SPDX-License-Identifier: MIT
-- End-to-end TX ticker -> HW translator -> ITCH wire -> FIFO/parser/index
-- -> separate multi-stock bid/ask state -> coherent single-stock BBO updates.
-- Bounded 48-frame exact oracle with scoreboard for ALL three stock books.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;
use std.textio.all;
entity tb_hft_v049a2b_multistock_48 is end entity;
architecture sim of tb_hft_v049a2b_multistock_48 is
  signal clk : std_logic := '0';
  signal rst : std_logic := '1';
  signal en : std_logic := '0';
  signal data : std_logic_vector(7 downto 0);
  signal valid, last, user_err : std_logic;
  signal tx_frames, tx_bytes, tx_seq : std_logic_vector(31 downto 0);
  signal event_index : std_logic_vector(4 downto 0);
  signal map_reqs : std_logic_vector(31 downto 0);
  signal map_ticker : std_logic_vector(63 downto 0);
  signal map_locate : std_logic_vector(15 downto 0);
  signal map_hit, map_error : std_logic;
  signal ready, fatal : std_logic;
  signal reason : std_logic_vector(3 downto 0);
  signal seen, accepted, ignored, msgs, issued, seq, last_id : std_logic_vector(31 downto 0);
  signal msg_type : std_logic_vector(7 downto 0);
  signal active, done, rejected, collisions, reused : std_logic_vector(31 downto 0);
  signal bbo_strobe, bid_valid, ask_valid : std_logic;
  signal bbo_sym : std_logic_vector(15 downto 0);
  signal bidp,bidq,askp,askq,bbo_seq,levels,fin,fout : std_logic_vector(31 downto 0);
  signal occ, high : std_logic_vector(7 downto 0);
  signal perf_path_valid, perf_path_fast, perf_path_fallback : std_logic;
  signal observed : natural range 0 to 48 := 0;
  signal frames_checked : natural range 0 to 48 := 0;
  signal prev_pulse : std_logic := '0';
  signal lat_last,lat_min,lat_max,lat_count,lat_rx_count : std_logic_vector(31 downto 0);
  signal pending,pending_peak : std_logic_vector(7 downto 0);
  signal lat_overflow,lat_underflow : std_logic;
  function base_price(sym : natural) return natural is
  begin
    case sym is
      when 0 => return 1925000;
      when 1 => return 3502000;
      when others => return 1251000;
    end case;
  end function;
  function price_for(sym,slot : natural) return natural is
  begin
    case slot is
      when 0 => return base_price(sym);
      when 1 => return base_price(sym)+1000;
      when 2 => return base_price(sym)+500;
      when others => return base_price(sym)+800;
    end case;
  end function;
  function qty_for(sym,slot : natural) return natural is
  begin
    case slot is
      when 0 => return 100+10*sym;
      when 1 => return 150+10*sym;
      when 2 => return 200+10*sym;
      when others => return 75+10*sym;
    end case;
  end function;
  function ticker_of(sym : natural) return std_logic_vector is
  begin
    case sym is
      when 0 => return x"4141504C20202020";
      when 1 => return x"4D53465420202020";
      when others => return x"4E56444120202020";
    end case;
  end function;
begin
  clk<=not clk after 4 ns;
  watchdog : process
  begin
    wait for 9 ms;
    assert false report "HFT_V045_MULTISTOCK_WATCHDOG" severity failure;
    finish;
  end process;
  u_tx : entity work.hft_v048r2_compressed_tx
    generic map(G_INTERFRAME_GAP=>16,G_GROUP_GAP=>32768)
    port map(clk=>clk,rst=>rst,rate_control_async=>x"00",
      enable=>en,tready=>'1',tdata=>data,
      tvalid=>valid,tlast=>last,tuser=>user_err,frames_sent=>tx_frames,
      bytes_sent=>tx_bytes,next_seq_low=>tx_seq,event_index=>event_index,
      map_requests=>map_reqs,map_last_ticker=>map_ticker,
      map_last_locate=>map_locate,map_hit=>map_hit,map_error=>map_error);
  u_book : entity work.hft_v049a2b_feed_book
    port map(clk=>clk,rst=>rst,rx_tdata=>data,rx_tvalid=>valid,
      rx_tlast=>last,rx_tuser=>user_err,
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
      fifo_occupancy=>occ,fifo_high_watermark=>high,
      perf_path_valid=>perf_path_valid,perf_path_fast=>perf_path_fast,
      perf_path_fallback=>perf_path_fallback);
  u_latency : entity work.hft_v044_latency_monitor
    port map(clk=>clk,rst=>rst,frame_end=>(valid and last),
      quote_commit=>bbo_strobe,last_cycles=>lat_last,
      min_cycles=>lat_min,max_cycles=>lat_max,
      measured_count=>lat_count,rx_frame_count=>lat_rx_count,
      pending_count=>pending,pending_peak=>pending_peak,
      overflow_sticky=>lat_overflow,underflow_sticky=>lat_underflow);

  -- Check actual transmitted ITCH bytes, NOT just the command generator state.
  wire_monitor : process
    variable frame : natural range 0 to 48 := 0;
    variable pos : natural range 0 to 100 := 0;
    variable sym,slot : natural;
    variable order_id,seqno,qty,price : unsigned(63 downto 0);
    variable locate : unsigned(15 downto 0);
    variable decoded_ticker : unsigned(63 downto 0);
    variable length_expect : natural;
  begin
    wait until rising_edge(clk);
    if rst='1' then frame:=0;pos:=0;frames_checked<=0;
    elsif valid='1' then
      assert frame<48 report "More than 48 frames emitted" severity failure;
      sym:=frame mod 3;
      if (frame mod 24)<12 then slot:=(frame mod 24)/3;length_expect:=100;
      else slot:=3-(((frame mod 24)-12)/3);length_expect:=83;end if;
      if pos=0 then
        seqno:=(others=>'0');order_id:=(others=>'0');qty:=(others=>'0');
        price:=(others=>'0');locate:=(others=>'0');decoded_ticker:=(others=>'0');
      end if;
      if pos>=52 and pos<=59 then
        seqno:=shift_left(seqno,8) or resize(unsigned(data),64);
      elsif pos=64 then
        if (frame mod 24)<12 then assert data=x"41" report "Expected ITCH A" severity failure;
        else assert data=x"44" report "Expected ITCH D" severity failure; end if;
      elsif pos=65 or pos=66 then
        locate:=shift_left(locate,8) or resize(unsigned(data),16);
      elsif pos>=75 and pos<=82 then
        order_id:=shift_left(order_id,8) or resize(unsigned(data),64);
      elsif pos=83 and (frame mod 24)<12 then
        if slot=0 or slot=2 then
          assert data=x"42" report "Expected BUY" severity failure;
        else
          assert data=x"53" report "Expected SELL" severity failure;
        end if;
      elsif pos>=84 and pos<=87 and (frame mod 24)<12 then
        qty:=shift_left(qty,8) or resize(unsigned(data),64);
      elsif pos>=88 and pos<=95 and (frame mod 24)<12 then
        decoded_ticker:=shift_left(decoded_ticker,8) or resize(unsigned(data),64);
      elsif pos>=96 and pos<=99 and (frame mod 24)<12 then
        price:=shift_left(price,8) or resize(unsigned(data),64);
      end if;
      if last='1' then
        assert pos+1=length_expect report "Wrong emitted frame length" severity failure;
        assert seqno=to_unsigned(frame+1,64) report "Wrong Mold sequence" severity failure;
        assert locate=to_unsigned(66+sym,16) report "Ticker->stockID transpose wrong on wire" severity failure;
        assert order_id=to_unsigned((frame/24)*12+slot*3+sym+1,64) report "Wrong unique Level-3 order ID" severity failure;
        if (frame mod 24)<12 then
          assert decoded_ticker=unsigned(ticker_of(sym))
            report "Wire ASCII ticker does not match requested real-name symbol" severity failure;
          assert qty=to_unsigned(qty_for(sym,slot)+frame/24,64) and
                 price=to_unsigned(price_for(sym,slot)+(frame/24)*10,64)
            report "Wrong ticker-specific quantity or price" severity failure;
        end if;
        frame:=frame+1;frames_checked<=frame;pos:=0;
      else pos:=pos+1;
      end if;
    end if;
  end process;

  -- Three independently maintained books. Revisit each symbol after other
  -- symbols have changed: catches accidental global BBO/book keying.
  quote_monitor : process
    type t_present is array(0 to 11) of boolean;
    variable present : t_present := (others=>false);
    variable e,sym,slot : natural;
    variable expected_levels,expected_all : natural;
    variable expected_bid,expected_bqty,expected_ask,expected_aqty : natural;
    variable bid_exists,ask_exists : boolean;
  begin
    wait until rising_edge(clk);wait for 1 ns;
    if rst='1' then
      observed<=0;prev_pulse<='0';present:=(others=>false);
    else
      if bbo_strobe='1' then
        assert prev_pulse='0' report "BBO pulse held >1 cycle" severity failure;
        assert observed<48 report "Extra BBO commit" severity failure;
        e:=observed mod 24;
        sym:=e mod 3;
        if e<12 then slot:=e/3;present(slot*3+sym):=true;
        else slot:=3-((e-12)/3);present(slot*3+sym):=false;
        end if;
        expected_levels:=0;expected_all:=0;
        expected_bid:=0;expected_bqty:=0;
        expected_ask:=0;expected_aqty:=0;
        bid_exists:=false;ask_exists:=false;
        for k in 0 to 3 loop
          if present(k*3+sym) then
            expected_levels:=expected_levels+1;
            if k=0 or k=2 then
              if not bid_exists or price_for(sym,k)+(observed/24)*10>expected_bid then
                expected_bid:=price_for(sym,k)+(observed/24)*10;
                expected_bqty:=qty_for(sym,k)+(observed/24);
              end if;
              bid_exists:=true;
            else
              if not ask_exists or price_for(sym,k)+(observed/24)*10<expected_ask then
                expected_ask:=price_for(sym,k)+(observed/24)*10;
                expected_aqty:=qty_for(sym,k)+(observed/24);
              end if;
              ask_exists:=true;
            end if;
          end if;
        end loop;
        for k in 0 to 11 loop
          if present(k) then expected_all:=expected_all+1;end if;
        end loop;
        assert bbo_sym=std_logic_vector(to_unsigned(66+sym,16))
          report "BBO was published under the wrong stock ID" severity failure;
        assert unsigned(bbo_seq)=to_unsigned(observed+1,32)
          report "BBO commit sequence discontinuity" severity failure;
        if bid_exists then
          assert bid_valid='1' and unsigned(bidp)=to_unsigned(expected_bid,32) and
                 unsigned(bidq)=to_unsigned(expected_bqty,32)
            report "Cross-stock bid corruption / wrong quote" severity failure;
        else
          assert bid_valid='0' and bidp=x"00000000" and bidq=x"00000000"
            report "Empty bid book returned stale data" severity failure;
        end if;
        if ask_exists then
          assert ask_valid='1' and unsigned(askp)=to_unsigned(expected_ask,32) and
                 unsigned(askq)=to_unsigned(expected_aqty,32)
            report "Cross-stock ask corruption / wrong quote" severity failure;
        else
          assert ask_valid='0' and askp=x"00000000" and askq=x"00000000"
            report "Empty ask book returned stale data" severity failure;
        end if;
        assert unsigned(active)=to_unsigned(expected_all,32) and
               unsigned(levels)=to_unsigned(expected_all,32)
          report "Shared order/level capacity accounting incorrect" severity failure;
        assert fatal='0' and map_error='0'
          report "Unexpected fatal in multi-stock scoreboarding" severity failure;
        observed<=observed+1;
      end if;
      prev_pulse<=bbo_strobe;
    end if;
  end process;

  stimulus : process
    file f : text;
    file diag : text;
    variable ln : line;
  begin
    file_open(diag,"HFT_V049A2B_MULTISTOCK_DIAG.csv",write_mode);
    write(ln,string'("time_ns,tx_frames,mapped,wire_verified,accepted,completed,bbo_seq,bbo_stock,bid_price,bid_qty,ask_price,ask_qty,fifo_peak,fatal"));
    writeline(diag,ln);
    wait for 50 ns;wait until falling_edge(clk);rst<='0';
    for i in 0 to 9000 loop
      wait until rising_edge(clk);
      exit when ready='1';
      if i=9000 then assert false report "Book initialization timeout" severity failure;end if;
    end loop;
    wait until falling_edge(clk);en<='1';
    for i in 0 to 700000 loop
      wait until rising_edge(clk);
      if i mod 2048=0 then
        write(ln,now/1 ns);write(ln,string'(","));
        write(ln,to_integer(unsigned(tx_frames)));write(ln,string'(","));
        write(ln,to_integer(unsigned(map_reqs)));write(ln,string'(","));
        write(ln,frames_checked);write(ln,string'(","));
        write(ln,to_integer(unsigned(accepted)));write(ln,string'(","));
        write(ln,to_integer(unsigned(done)));write(ln,string'(","));
        write(ln,to_integer(unsigned(bbo_seq)));write(ln,string'(","));
        write(ln,to_integer(unsigned(bbo_sym)));write(ln,string'(","));
        write(ln,to_integer(unsigned(bidp)));write(ln,string'(","));
        write(ln,to_integer(unsigned(bidq)));write(ln,string'(","));
        write(ln,to_integer(unsigned(askp)));write(ln,string'(","));
        write(ln,to_integer(unsigned(askq)));write(ln,string'(","));
        write(ln,to_integer(unsigned(high)));write(ln,string'(","));
        write(ln,to_hstring(reason));writeline(diag,ln);
      end if;
      assert fatal='0' and map_error='0'
        report "Feed or mapper fatal during interleaved multi-stock stimulus" severity failure;
      exit when unsigned(tx_frames)=48;
      if i=700000 then assert false report "TX 48-frame timeout" severity failure;end if;
    end loop;
    wait until falling_edge(clk);en<='0';
    for i in 0 to 300000 loop
      wait until rising_edge(clk);
      assert fatal='0' and map_error='0' report "Fatal while draining" severity failure;
      exit when unsigned(accepted)=48 and unsigned(done)=48 and
                unsigned(bbo_seq)=48 and observed=48 and
                unsigned(fout)=48 and unsigned(lat_count)=48;
      if i=300000 then assert false report "Multi-stock 48-event drain timeout" severity failure;end if;
    end loop;
    wait until falling_edge(clk);
    assert unsigned(tx_frames)=48 and unsigned(map_reqs)=48 and
           frames_checked=48 and unsigned(tx_seq)=49
      report "TX mapping / Mold sequence incomplete" severity failure;
    assert map_hit='1' and map_error='0' and map_locate=x"0044" and
           map_ticker=x"4E56444120202020"
      report "Final NVDA mapping incorrect" severity failure;
    assert unsigned(seen)=48 and unsigned(accepted)=48 and
           unsigned(msgs)=48 and unsigned(issued)=48 and unsigned(done)=48 and
           unsigned(ignored)=0 and unsigned(rejected)=0 and
           unsigned(active)=0 and unsigned(levels)=0
      report "48-event multi-stock parser/order/price-level accounting failed" severity failure;
    assert unsigned(fin)=48 and unsigned(fout)=48 and unsigned(occ)=0 and
           unsigned(high)>=2 and observed=48
      report "FIFO or quote accounting for multi-stock burst failed" severity failure;
    assert unsigned(lat_count)=48 and unsigned(lat_rx_count)=48 and
           unsigned(pending)=0 and unsigned(pending_peak)>=2 and
           lat_overflow='0' and lat_underflow='0'
      report "Frame-end to quote-commit correlation invalid" severity failure;
    file_close(diag);
    file_open(f,"HFT_V049A2B_MULTISTOCK_48_PASS.flag",write_mode);
    write(ln,string'("PASS tb_hft_v049a2b_multistock_48 48 mapped wire frames 3 stocks 48 exact quotes"));
    writeline(f,ln);file_close(f);
    report "PASS tb_hft_v049a2b_multistock_48" severity note;
    finish;
  end process;
end architecture;
