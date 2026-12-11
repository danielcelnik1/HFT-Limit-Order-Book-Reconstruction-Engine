-- SPDX-License-Identifier: MIT
-- Actual generated J10A Ethernet frame bytes -> J10B MAC-AXIS boundary ->
-- IPv4/UDP/MoldUDP64/ITCH parser -> order-index; no vendor PHY simulation.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;
use std.textio.all;
entity tb_hft_v043_feed_to_bbo is end entity;
architecture sim of tb_hft_v043_feed_to_bbo is
  signal clk : std_logic := '0';signal rst : std_logic := '1';
  signal en : std_logic := '0';signal rd : std_logic := '1';
  signal data : std_logic_vector(7 downto 0);
  signal valid,last,user_err : std_logic;
  signal frames,bytes,txseq : std_logic_vector(31 downto 0);
  signal ready,fatal : std_logic;signal reason : std_logic_vector(3 downto 0);
  signal seen,accepted,ignored,msgs,issued,seq,last_id : std_logic_vector(31 downto 0);
  signal msg_type : std_logic_vector(7 downto 0);
  signal active,done,rejected,collisions,reused : std_logic_vector(31 downto 0);
  signal bbo_strobe,bid_valid,ask_valid : std_logic;
  signal bbo_sym : std_logic_vector(15 downto 0);
  signal bidp,bidq,askp,askq,bbo_seq,levels,fin,fout : std_logic_vector(31 downto 0);
  signal occ,high : std_logic_vector(7 downto 0);
  signal observed_pulses : natural range 0 to 6 := 0;
  signal prev_pulse : std_logic := '0';
  signal observed_symbol : std_logic_vector(15 downto 0) := (others=>'0');
begin
  -- Independent, finite simulation watchdog. Reached only on hang/deadlock.
  watchdog : process
  begin
    wait for 3 ms;
    assert false report "HFT_V043_WATCHDOG_FAIL tb_hft_v043_feed_to_bbo after 3 ms" severity failure;
    finish;
  end process;
  clk <= not clk after 4 ns;
  gen:entity work.hft_v042_mold_tx
    generic map(G_GAP_CYCLES=>4096)
    port map(clk=>clk,rst=>rst,enable=>en,tready=>rd,tdata=>data,
      tvalid=>valid,tlast=>last,tuser=>user_err,
      frames_sent=>frames,bytes_sent=>bytes,next_seq_low=>txseq);
  dut:entity work.hft_v043_feed_book
    port map(clk=>clk,rst=>rst,rx_tdata=>data,
      rx_tvalid=>(valid and rd),rx_tlast=>last,rx_tuser=>user_err,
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
  -- Independent quote monitor: validates EVERY atomic publication instead
  -- of checking only the last empty-book state. The deterministic ROM yields
  -- three bid additions alternating with three deletes of the same IDs.
  quote_monitor : process
  begin
    wait until rising_edge(clk);
    wait for 1 ns;
    if rst='1' then
      observed_pulses <= 0;
      prev_pulse <= '0';
      observed_symbol <= (others=>'0');
    else
      if bbo_strobe='1' then
        assert prev_pulse='0' report "BBO snapshot pulse stuck high" severity failure;
        assert observed_pulses < 6 report "Unexpected seventh quote commit" severity failure;
        assert unsigned(bbo_seq)=to_unsigned(observed_pulses+1,32)
          report "Skipped/duplicated BBO transaction sequence" severity failure;
        assert bbo_sym=x"0042" report "Wrong ITCH stock-locate ID" severity failure;
        if observed_pulses=0 then
          observed_symbol <= bbo_sym;
        else
          assert bbo_sym=observed_symbol report "Unexpected stock-locate change" severity failure;
        end if;
        if observed_pulses mod 2=0 then
          assert bid_valid='1' and ask_valid='0' and
                 bidp=x"001D5F88" and bidq=x"00000064"
            report "ADD BBO price/quantity does not match the exact ROM ITCH fields" severity failure;
        else
          assert bid_valid='0' and ask_valid='0' and
                 unsigned(bidp)=0 and unsigned(bidq)=0 and
                 unsigned(askp)=0 and unsigned(askq)=0
            report "DELETE failed to clear the quote and its numeric fields" severity failure;
        end if;
        observed_pulses <= observed_pulses+1;
      end if;
      prev_pulse <= bbo_strobe;
    end if;
  end process;
  -- Keep this a bounded correctness test.  FIFO saturation under an
  -- unbounded producer is separately verified by tb_hft_v043_frame_fifo.
  -- A machine-readable trace is exported even when an assertion fails.
  stimulus : process
    file passfile : text;
    file diagfile : text;
    variable ln : line;
    variable dl : line;
    procedure snapshot(constant phase_name : in string) is
    begin
      write(dl, phase_name); write(dl, string'(","));
      write(dl, now / 1 ns); write(dl, string'(","));
      write(dl, to_integer(unsigned(frames))); write(dl, string'(","));
      write(dl, to_integer(unsigned(fin))); write(dl, string'(","));
      write(dl, to_integer(unsigned(fout))); write(dl, string'(","));
      write(dl, to_integer(unsigned(occ))); write(dl, string'(","));
      write(dl, to_integer(unsigned(high))); write(dl, string'(","));
      write(dl, to_integer(unsigned(seen))); write(dl, string'(","));
      write(dl, to_integer(unsigned(accepted))); write(dl, string'(","));
      write(dl, to_integer(unsigned(msgs))); write(dl, string'(","));
      write(dl, to_integer(unsigned(issued))); write(dl, string'(","));
      write(dl, to_integer(unsigned(done))); write(dl, string'(","));
      write(dl, to_integer(unsigned(active))); write(dl, string'(","));
      write(dl, to_integer(unsigned(rejected))); write(dl, string'(","));
      write(dl, to_integer(unsigned(bbo_seq))); write(dl, string'(","));
      write(dl, to_integer(unsigned(levels))); write(dl, string'(","));
      write(dl, to_integer(unsigned(seq))); write(dl, string'(","));
      write(dl, std_logic'image(fatal)); write(dl, string'(","));
      write(dl, to_hstring(reason)); write(dl, string'(","));
      write(dl, std_logic'image(ready));
      writeline(diagfile, dl);
    end procedure;
  begin
    file_open(diagfile, "HFT_V043_FEED_BBO_DIAG.csv", write_mode);
    write(dl, string'("phase,time_ns,tx_frames,fifo_in,fifo_out,fifo_occupancy,fifo_high,packets_seen,packets_accepted,itch_messages,cmd_issued,completed,active,rejected,bbo_sequence,levels,next_seq,fatal,reason,ready"));
    writeline(diagfile, dl);
    snapshot("START");
    wait for 50 ns;
    wait until falling_edge(clk); rst <= '0';
    for i in 0 to 3000 loop
      wait until rising_edge(clk);
      exit when ready='1';
      if i=3000 then
        snapshot("INIT_TIMEOUT"); file_close(diagfile);
        assert false report "Initialization timeout" severity failure;
      end if;
    end loop;
    assert fatal='0' report "Fatal before source start" severity failure;
    snapshot("INITIALIZED");
    wait until falling_edge(clk); en <= '1';
    -- The former TB left EN high forever: the generator continued past six
    -- frames and eventually overflowed the eight-frame queue.  Since the
    -- order index/level store are intentionally non-line-rate, that tests
    -- overload, not the six A/D transaction correctness contract.
    for i in 0 to 25000 loop
      wait until rising_edge(clk);
      if i mod 256=0 then snapshot("SEND"); end if;
      if fatal='1' then
        snapshot("FATAL_WHILE_SENDING"); file_close(diagfile);
        assert false report "Feed fatal during six-frame burst, reason=" &
          to_hstring(reason) severity failure;
      end if;
      exit when unsigned(frames)=6;
      if i=25000 then
        snapshot("SEND_TIMEOUT"); file_close(diagfile);
        assert false report "Generator did not transmit six frames" severity failure;
      end if;
    end loop;
    wait until falling_edge(clk); en <= '0';
    snapshot("TX_DISABLED_AT_SIX");
    -- Allow the already-enqueued frames to drain through BRAM parser, index
    -- and the atomic level-book. No additional packet is injected.
    for i in 0 to 120000 loop
      wait until rising_edge(clk);
      if i mod 256=0 then snapshot("DRAIN"); end if;
      if fatal='1' then
        snapshot("FATAL_DURING_DRAIN"); file_close(diagfile);
        assert false report "Feed fatal during FIFO drain, reason=" &
          to_hstring(reason) severity failure;
      end if;
      exit when unsigned(done)=6 and unsigned(bbo_seq)=6 and
                unsigned(accepted)=6 and observed_pulses=6;
      if i=120000 then
        snapshot("DRAIN_TIMEOUT"); file_close(diagfile);
        assert false report "Six-frame TX->book/BBO drain timeout" severity failure;
      end if;
    end loop;
    snapshot("COMPLETED");
    wait until falling_edge(clk);
    assert unsigned(frames)=6 report "Generator sent extra frames after disable" severity failure;
    assert observed_pulses=6 report "Did not observe six coherent BBO pulses" severity failure;
    assert unsigned(frames)=6 and unsigned(done)=6 and
           unsigned(active)=0 and unsigned(accepted)=6
      report "Six Ethernet frames did not commit three add/delete pairs" severity failure;
    assert unsigned(seq)=7 and unsigned(issued)=6 and unsigned(rejected)=0
      report "Generated MoldUDP64 sequence or order commands wrong" severity failure;
    assert unsigned(bbo_seq)=6 and unsigned(levels)=0 and
           bid_valid='0' and ask_valid='0'
      report "BBO did not atomically commit all six A/D orders" severity failure;
    assert unsigned(seen)=6 and unsigned(ignored)=0 and unsigned(msgs)=6 and
           unsigned(collisions)=0 and unsigned(reused)<=3
      report "Six-frame input accounting mismatch" severity failure;
    assert unsigned(fin)=6 and unsigned(fout)=6 and unsigned(occ)=0 and
           unsigned(high)>0
      report "Frame FIFO did not capture and fully drain six packets" severity failure;
    file_close(diagfile);
    file_open(passfile,"HFT_V043_FEED_BBO_PASS.flag",write_mode);
    write(ln,string'("PASS tb_hft_v043_feed_to_bbo: six bounded real-format packets, six committed ITCH events and drained FIFO"));
    writeline(passfile,ln);file_close(passfile);
    report "PASS tb_hft_v043_feed_to_bbo" severity note;
    finish;
  end process;
end architecture;
