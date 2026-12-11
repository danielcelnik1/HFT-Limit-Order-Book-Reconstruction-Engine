-- SPDX-License-Identifier: MIT
-- Single-clock v0.4.2 real Ethernet/IPv4/UDP/MoldUDP64/ITCH-to-order-index bridge.
-- The complete RX MAC stream is in the J10B RX clock domain; no added CDC.
-- Retain the conservative parse-and-commit FSM with fail-closed checks.
-- V049A1 accelerates the upstream frame FIFO replay, not packet validation.
-- v0.4.2r4: synchronous RAM read/prefetch eliminates 1536x8 FF-CE fanout
-- and the pos->asynchronous RAM mux->checksum->FSM long timing cone.
-- No snapshot recovery, price-level aggregation, or backpressure to the TEMAC.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity hft_v049a2_feed_book is
  generic (
    G_MAX_FRAME_BYTES : positive := 1536;
    G_UDP_PORT        : natural := 26477;
    G_BUCKET_BITS     : positive := 12;
    G_RECORD_BITS     : positive := 12
  );
  port (
    clk, rst : in std_logic;
    rx_tdata : in std_logic_vector(7 downto 0);
    rx_tvalid, rx_tlast, rx_tuser : in std_logic;
    feed_ready, feed_fatal : out std_logic;
    fatal_reason : out std_logic_vector(3 downto 0);
    packets_seen, packets_accepted, packets_ignored : out std_logic_vector(31 downto 0);
    itch_messages, commands_issued, next_sequence_low : out std_logic_vector(31 downto 0);
    last_order_id_low : out std_logic_vector(31 downto 0);
    last_itch_type : out std_logic_vector(7 downto 0);
    active_orders, completed_ops, rejected_ops, collisions, reused_slots : out std_logic_vector(31 downto 0);
    bbo_snapshot_valid : out std_logic;
    bbo_symbol : out std_logic_vector(15 downto 0);
    bid_valid, ask_valid : out std_logic;
    best_bid_price, best_bid_qty, best_ask_price, best_ask_qty : out std_logic_vector(31 downto 0);
    bbo_sequence, bbo_levels, fifo_frames_in, fifo_frames_out : out std_logic_vector(31 downto 0);
    fifo_occupancy, fifo_high_watermark : out std_logic_vector(7 downto 0);
    perf_path_valid, perf_path_fast, perf_path_fallback : out std_logic
  );
end entity;

architecture rtl of hft_v049a2_feed_book is
  type t_bytes is array (0 to G_MAX_FRAME_BYTES-1) of std_logic_vector(7 downto 0);
  signal frame_ram : t_bytes;
  attribute ram_style : string;
  attribute ram_style of frame_ram : signal is "block";

  -- Single write port in capture phase and registered read port in fetch phase.
  -- The byte register isolates the variable address and memories from checksum
  -- and ITCH decode combinational logic; each parsed byte takes two clocks.
  signal ram_write : std_logic;
  signal ram_read  : std_logic;
  signal ram_wr_addr : natural range 0 to G_MAX_FRAME_BYTES-1 := 0;
  signal frame_byte_q : std_logic_vector(7 downto 0) := (others => '0');

  -- V049A2: receive-side parsed metadata replaces post-replay header scan.
  -- v0.4.2r5: separate acceptance/sequence checks from RAM-byte arithmetic.
  type t_state is (S_IDLE, S_CAPTURE, S_META_VERIFY, S_FETCH, S_HEADER, S_HEADER_VERIFY,
    S_UDP_SUM, S_UDP_VERIFY, S_MOLD, S_MOLD_VERIFY,
    S_LENGTH_HI, S_LENGTH_LO, S_ITCH, S_CHECK_MSG,
    S_ISSUE, S_RESPONSE, S_LEVEL_WAIT, S_NEXT, S_POISON);
  signal state : t_state := S_IDLE;
  signal fetch_return : t_state := S_HEADER;
  signal frame_len : natural range 0 to G_MAX_FRAME_BYTES := 0;
  signal pos : natural range 0 to G_MAX_FRAME_BYTES := 0;
  signal byte_idx : natural range 0 to G_MAX_FRAME_BYTES := 0;
  signal payload_end : natural range 0 to G_MAX_FRAME_BYTES := 0;
  signal msg_len : natural range 0 to G_MAX_FRAME_BYTES := 0;
  signal msg_count_left : natural range 0 to 65535 := 0;
  signal first_session : std_logic := '0';
  signal session_q : std_logic_vector(79 downto 0) := (others => '0');
  signal seq_expected_q : unsigned(63 downto 0) := to_unsigned(1, 64);
  signal fatal_q : std_logic := '0';
  signal reason_q : std_logic_vector(3 downto 0) := (others => '0');
  signal seen_q, accepted_q, ignored_q, messages_q, issued_q : unsigned(31 downto 0) := (others => '0');
  signal order_id_q, new_id_q : std_logic_vector(63 downto 0) := (others => '0');
  signal stock_q : std_logic_vector(15 downto 0) := (others => '0');
  signal qty_q, price_q : std_logic_vector(31 downto 0) := (others => '0');
  signal side_q : std_logic := '0';
  signal type_q : std_logic_vector(7 downto 0) := (others => '0');
  signal last_id_q : std_logic_vector(31 downto 0) := (others => '0');
  signal last_type_q : std_logic_vector(7 downto 0) := (others => '0');
  signal idx_rst, idx_init, idx_ready, idx_rsp_valid, idx_cmd_valid : std_logic;
  signal idx_rsp_status : std_logic_vector(2 downto 0);
  signal idx_active, idx_completed, idx_rejected, idx_collisions, idx_reused : std_logic_vector(31 downto 0);
  -- Inbound complete-frame queue; captures MAC bytes independently of parser.
  signal p_rx_tdata : std_logic_vector(7 downto 0);
  signal p_rx_tvalid, p_rx_tlast, p_rx_tuser, parser_idle : std_logic;
  signal pre_valid,pre_fatal,pre_pop:std_logic;
  signal pre_status:std_logic_vector(1 downto 0);
  signal pre_reason,pre_fatal_reason:std_logic_vector(3 downto 0);
  signal pre_session:std_logic_vector(79 downto 0);
  signal pre_sequence:std_logic_vector(63 downto 0);
  signal pre_count:std_logic_vector(15 downto 0);
  signal pre_payload_end:std_logic_vector(12 downto 0);
  signal held_status:std_logic_vector(1 downto 0):=(others=>'0');
  signal held_reason:std_logic_vector(3 downto 0):=(others=>'0');
  signal held_session:std_logic_vector(79 downto 0):=(others=>'0');
  signal held_sequence:std_logic_vector(63 downto 0):=(others=>'0');
  signal held_count:std_logic_vector(15 downto 0):=(others=>'0');
  signal held_payload_end:std_logic_vector(12 downto 0):=(others=>'0');
  signal fifo_fatal : std_logic;
  signal fifo_reason : std_logic_vector(3 downto 0);
  signal level_init, level_fatal, level_ready : std_logic;
  signal level_reason : std_logic_vector(3 downto 0);
  signal level_done, level_done_error : std_logic;
  signal idx_rsp_ready, delta_in_ready : std_logic;
  signal idx_rsp_symbol : std_logic_vector(15 downto 0);
  signal idx_rsp_side : std_logic;
  signal idx_old_price, idx_old_qty, idx_new_price, idx_new_qty : std_logic_vector(31 downto 0);
  signal delta_valid, delta_ready, delta_error, delta_side : std_logic;
  signal delta_remove, delta_remove_order, delta_add, delta_add_order : std_logic;
  signal delta_sym : std_logic_vector(15 downto 0);
  signal delta_rprice, delta_rqty, delta_aprice, delta_aqty : std_logic_vector(31 downto 0);


  function expected_length(t : std_logic_vector(7 downto 0)) return natural is
  begin
    case t is
      when x"41" => return 36; -- A
      when x"46" => return 40; -- F
      when x"45" => return 31; -- E
      when x"43" => return 36; -- C
      when x"58" => return 23; -- X
      when x"44" => return 19; -- D
      when x"55" => return 35; -- U
      when others => return 0;
    end case;
  end function;
  function opcode(t : std_logic_vector(7 downto 0)) return std_logic_vector is
  begin
    case t is
      when x"41" => return "000";
      when x"46" => return "001";
      when x"45" => return "010";
      when x"43" => return "011";
      when x"58" => return "100";
      when x"44" => return "101";
      when x"55" => return "110";
      when others => return "111";
    end case;
  end function;
  function fold_sum(s : natural) return natural is
    variable x : natural := s;
  begin
    for i in 0 to 3 loop
      x := (x mod 65536) + (x / 65536);
    end loop;
    return x;
  end function;
begin
  assert G_MAX_FRAME_BYTES >= 128 and G_MAX_FRAME_BYTES <= 4096
    report "G_MAX_FRAME_BYTES out of supported range" severity failure;
  assert G_UDP_PORT <= 65535 report "UDP destination port invalid" severity failure;
  feed_fatal <= fatal_q or fifo_fatal or pre_fatal or level_fatal;
  fatal_reason <= fifo_reason when fifo_fatal='1' else
                  pre_fatal_reason when pre_fatal='1' else
                  level_reason when level_fatal='1' else reason_q;
  feed_ready <= idx_init and level_init and not fatal_q and not fifo_fatal and not pre_fatal and not level_fatal;
  packets_seen <= std_logic_vector(seen_q);
  packets_accepted <= std_logic_vector(accepted_q);
  packets_ignored <= std_logic_vector(ignored_q);
  itch_messages <= std_logic_vector(messages_q);
  commands_issued <= std_logic_vector(issued_q);
  next_sequence_low <= std_logic_vector(seq_expected_q(31 downto 0));
  last_order_id_low <= last_id_q;
  last_itch_type <= last_type_q;
  active_orders <= idx_active;
  completed_ops <= idx_completed;
  rejected_ops <= idx_rejected;
  collisions <= idx_collisions;
  reused_slots <= idx_reused;

  -- Avoid inferred 12,288 flip-flops and their global MAC TVALID fanout.
  -- The memory is never initialized or reset; a frame is parsed only after
  -- all its bytes have been captured. The write/read phases never overlap.
  ram_wr_addr <= frame_len when state = S_CAPTURE and
                                frame_len < G_MAX_FRAME_BYTES else 0;
  ram_write <= '1' when rst = '0' and fatal_q = '0' and
                        p_rx_tvalid = '1' and p_rx_tuser = '0' and
                 ((state = S_IDLE and p_rx_tlast = '0') or
                  (state = S_CAPTURE and frame_len < G_MAX_FRAME_BYTES))
               else '0';
  ram_read <= '1' when rst = '0' and fatal_q = '0' and
                       state = S_FETCH and pos < G_MAX_FRAME_BYTES
              else '0';

  ram_access : process(clk)
  begin
    if rising_edge(clk) then
      if ram_write = '1' then
        frame_ram(ram_wr_addr) <= p_rx_tdata;
      end if;
      if ram_read = '1' then
        frame_byte_q <= frame_ram(pos);
      end if;
    end if;
  end process;

  parser_idle <= '1' when state=S_IDLE and idx_init='1' and level_init='1' and
                         fatal_q='0' and fifo_fatal='0' and pre_fatal='0' and level_fatal='0' else '0';
  -- Metadata is queued per complete MAC frame, aligned with FIFO replay.
  -- It is consumed at replay EOF; validation precedes all book mutations.
  pre_pop <= '1' when state=S_CAPTURE and p_rx_tvalid='1' and
                      p_rx_tlast='1' and p_rx_tuser='0' and
                      frame_len<G_MAX_FRAME_BYTES and pre_valid='1' else '0';
  u_predecode:entity work.hft_v049a2_stream_predecode
    generic map(G_MAX_FRAME_BYTES=>G_MAX_FRAME_BYTES,
                G_UDP_PORT=>G_UDP_PORT,G_SLOT_BITS=>3)
    port map(clk=>clk,rst=>rst,rx_data=>rx_tdata,rx_valid=>rx_tvalid,
      rx_last=>rx_tlast,rx_user=>rx_tuser,consume=>pre_pop,
      head_valid=>pre_valid,head_status=>pre_status,
      head_reason=>pre_reason,head_session=>pre_session,
      head_sequence=>pre_sequence,head_count=>pre_count,
      head_payload_end=>pre_payload_end,
      fatal=>pre_fatal,fatal_reason=>pre_fatal_reason);
  u_fifo : entity work.hft_v049a1_frame_fifo
    generic map(G_FRAME_BYTES=>G_MAX_FRAME_BYTES, G_SLOT_BITS=>3)
    port map(clk=>clk, rst=>rst, rx_data=>rx_tdata, rx_valid=>rx_tvalid,
      rx_last=>rx_tlast, rx_user=>rx_tuser, parser_ready=>parser_idle,
      out_data=>p_rx_tdata, out_valid=>p_rx_tvalid,
      out_last=>p_rx_tlast, out_user=>p_rx_tuser,
      fatal=>fifo_fatal, fatal_reason=>fifo_reason,
      frames_in=>fifo_frames_in, frames_out=>fifo_frames_out,
      occupancy=>fifo_occupancy, high_watermark=>fifo_high_watermark);

  idx_rst <= rst or fatal_q or fifo_fatal or pre_fatal or level_fatal;
  idx_cmd_valid <= '1' when state = S_ISSUE else '0';
  u_idx : entity work.hft_v047_order_index
    generic map(G_BUCKET_BITS => G_BUCKET_BITS, G_RECORD_BITS => G_RECORD_BITS)
    port map(clk => clk, rst => idx_rst, init_done => idx_init,
      cmd_valid => idx_cmd_valid,
      cmd_ready => idx_ready,
      cmd_opcode => opcode(type_q), cmd_order_id => order_id_q,
      cmd_new_id => new_id_q, cmd_symbol => stock_q,
      cmd_side => side_q, cmd_price => price_q, cmd_qty => qty_q,
      rsp_valid => idx_rsp_valid, rsp_ready => idx_rsp_ready, rsp_status => idx_rsp_status,
      rsp_slot => open, rsp_symbol => idx_rsp_symbol, rsp_side => idx_rsp_side,
      rsp_old_price => idx_old_price, rsp_old_qty => idx_old_qty,
      rsp_new_price => idx_new_price, rsp_new_qty => idx_new_qty,
      active_orders => idx_active, completed_ops => idx_completed,
      rejected_ops => idx_rejected, key_collisions => idx_collisions,
      reused_slots => idx_reused);

  -- The order-index response is retained until the atomic delta stage
  -- accepts it; parser advances ONLY when level-book commit completes.
  idx_rsp_ready <= '1' when state=S_RESPONSE and idx_rsp_valid='1' and
                             idx_rsp_status="000" and delta_in_ready='1' else '0';
  u_delta : entity work.hft_v043_atomic_delta
    port map(clk=>clk, rst=>idx_rst,
      in_valid=>idx_rsp_ready, in_ready=>delta_in_ready,
      in_status=>idx_rsp_status, in_opcode=>opcode(type_q),
      in_symbol=>idx_rsp_symbol, in_side=>idx_rsp_side,
      in_old_price=>idx_old_price, in_old_qty=>idx_old_qty,
      in_new_price=>idx_new_price, in_new_qty=>idx_new_qty,
      out_valid=>delta_valid, out_ready=>delta_ready,
      out_error=>delta_error, out_symbol=>delta_sym, out_side=>delta_side,
      out_remove=>delta_remove, out_remove_price=>delta_rprice,
      out_remove_qty=>delta_rqty, out_remove_order=>delta_remove_order,
      out_add=>delta_add, out_add_price=>delta_aprice,
      out_add_qty=>delta_aqty, out_add_order=>delta_add_order);
  u_levels : entity work.hft_v048r2_level_book
    generic map(G_LEVEL_BITS=>8)
    port map(clk=>clk, rst=>idx_rst, init_done=>level_init,
      in_valid=>delta_valid, in_ready=>delta_ready, in_error=>delta_error,
      in_symbol=>delta_sym, in_side=>delta_side,
      in_remove=>delta_remove, in_remove_price=>delta_rprice,
      in_remove_qty=>delta_rqty, in_remove_order=>delta_remove_order,
      in_add=>delta_add, in_add_price=>delta_aprice,
      in_add_qty=>delta_aqty, in_add_order=>delta_add_order,
      done_valid=>level_done, done_error=>level_done_error,
      fatal=>level_fatal, fatal_reason=>level_reason,
      bbo_snapshot_valid=>bbo_snapshot_valid, bbo_symbol=>bbo_symbol,
      bid_valid=>bid_valid, ask_valid=>ask_valid,
      best_bid_price=>best_bid_price, best_bid_qty=>best_bid_qty,
      best_ask_price=>best_ask_price, best_ask_qty=>best_ask_qty,
      snapshot_sequence=>bbo_sequence, occupied_levels=>bbo_levels,
      perf_path_valid=>perf_path_valid, perf_path_fast=>perf_path_fast,
      perf_path_fallback=>perf_path_fallback);

  process(clk)
    variable b : std_logic_vector(7 downto 0);
    variable n : natural;
    variable eth_type : natural range 0 to 65535 := 0;
    variable ip_length : natural range 0 to 65535 := 0;
    variable ip_sum : natural := 0;
    variable ip_prev : std_logic_vector(7 downto 0) := (others => '0');
    variable ip_ok : boolean := true;
    variable udp_port : natural range 0 to 65535 := 0;
    variable udp_length : natural range 0 to 65535 := 0;
    variable udp_ck : natural range 0 to 65535 := 0;
    variable pseudo_sum : natural := 0;
    variable udp_sum : natural := 0;
    variable udp_prev : std_logic_vector(7 downto 0) := (others => '0');
    variable mold_session : std_logic_vector(79 downto 0) := (others => '0');
    variable mold_seq : unsigned(63 downto 0) := (others => '0');
    variable mold_count : natural range 0 to 65535 := 0;
    variable len_hi : natural := 0;
  begin
    if rising_edge(clk) then
      if rst = '1' then
        state <= S_IDLE; fetch_return <= S_HEADER;
        held_status<=(others=>'0');held_reason<=(others=>'0');
        held_session<=(others=>'0');held_sequence<=(others=>'0');
        held_count<=(others=>'0');held_payload_end<=(others=>'0'); frame_len <= 0; pos <= 0;
        byte_idx <= 0; payload_end <= 0; msg_len <= 0; msg_count_left <= 0;
        first_session <= '0'; session_q <= (others => '0');
        seq_expected_q <= to_unsigned(1, 64);
        fatal_q <= '0'; reason_q <= (others => '0');
        seen_q <= (others => '0'); accepted_q <= (others => '0');
        ignored_q <= (others => '0'); messages_q <= (others => '0');
        issued_q <= (others => '0');
        last_id_q <= (others => '0'); last_type_q <= (others => '0');
        order_id_q <= (others => '0'); new_id_q <= (others => '0');
        stock_q <= (others => '0'); side_q <= '0';
        qty_q <= (others => '0'); price_q <= (others => '0'); type_q <= (others => '0');
        eth_type := 0; ip_length := 0; ip_sum := 0; ip_ok := true;
        udp_port := 0; udp_length := 0; udp_ck := 0; pseudo_sum := 0; udp_sum := 0;
      elsif fifo_fatal='1' then
        fatal_q <= '1'; reason_q <= x"D"; state <= S_POISON;
      elsif pre_fatal='1' then
        fatal_q <= '1'; reason_q <= x"D"; state <= S_POISON;
      elsif level_fatal='1' then
        fatal_q <= '1'; reason_q <= x"C"; state <= S_POISON;
      elsif fatal_q = '1' then
        state <= S_POISON;
      elsif p_rx_tvalid = '1' and state /= S_IDLE and state /= S_CAPTURE then
        -- MAC RX has no TREADY: cannot silently discard a packet while busy.
        fatal_q <= '1'; reason_q <= x"8"; state <= S_POISON;
      else
        case state is
          when S_IDLE =>
            if p_rx_tvalid = '1' then
              seen_q <= seen_q + 1;
              if p_rx_tuser = '1' or p_rx_tlast = '1' then
                fatal_q <= '1'; reason_q <= x"1"; state <= S_POISON;
              else
                -- ram_access writes byte zero on this same edge.
                frame_len <= 1;
                state <= S_CAPTURE;
              end if;
            end if;

          when S_CAPTURE =>
            if p_rx_tvalid = '1' then
              if p_rx_tuser = '1' or frame_len >= G_MAX_FRAME_BYTES then
                fatal_q <= '1'; reason_q <= x"1"; state <= S_POISON;
              else
                -- ram_access writes the current byte on this same edge.
                if p_rx_tlast = '1' then
                  if frame_len + 1 < 62 then
                    fatal_q <= '1'; reason_q <= x"1"; state <= S_POISON;
                  else
                    frame_len <= frame_len + 1;
                    if pre_valid='0' then
                      fatal_q<='1';reason_q<=x"D";state<=S_POISON;
                    else
                      held_status<=pre_status;held_reason<=pre_reason;
                      held_session<=pre_session;held_sequence<=pre_sequence;
                      held_count<=pre_count;held_payload_end<=pre_payload_end;
                      state<=S_META_VERIFY;
                    end if;
                  end if;
                else
                  frame_len <= frame_len + 1;
                end if;
              end if;
            end if;

          when S_META_VERIFY =>
            if held_status="01" then
              ignored_q<=ignored_q+1;
              state<=S_IDLE;
            elsif held_status/="00" then
              fatal_q<='1';reason_q<=held_reason;state<=S_POISON;
            elsif first_session='0' and
                  unsigned(held_sequence)/=to_unsigned(1,64) then
              fatal_q<='1';reason_q<=x"B";state<=S_POISON;
            elsif (first_session='1' and held_session/=session_q) or
                  unsigned(held_sequence)/=seq_expected_q then
              fatal_q<='1';reason_q<=x"6";state<=S_POISON;
            else
              first_session<='1';session_q<=held_session;
              payload_end<=to_integer(unsigned(held_payload_end));
              if unsigned(held_count)=to_unsigned(0,16) then
                if unsigned(held_payload_end)/=to_unsigned(62,13) then
                  fatal_q<='1';reason_q<=x"5";state<=S_POISON;
                else
                  accepted_q<=accepted_q+1;state<=S_IDLE;
                end if;
              else
                msg_count_left<=to_integer(unsigned(held_count));
                pos<=62;fetch_return<=S_LENGTH_HI;state<=S_FETCH;
              end if;
            end if;

          when S_FETCH =>
            -- ram_access samples the requested byte on this edge. The next
            -- rising edge decodes the registered byte, never a wide mux.
            if pos >= G_MAX_FRAME_BYTES then
              fatal_q <= '1'; reason_q <= x"5"; state <= S_POISON;
            else
              state <= fetch_return;
            end if;

          when S_HEADER =>
            b := frame_byte_q;
            case pos is
              when 12 | 13 => eth_type := ((eth_type * 256) + to_integer(unsigned(b))) mod 65536;
              when 14 => if b /= x"45" then ip_ok := false; end if;
              when 16 | 17 => ip_length := ((ip_length * 256) + to_integer(unsigned(b))) mod 65536;
              when 20 => if (unsigned(b) and to_unsigned(16#BF#,8)) /= to_unsigned(0,8) then ip_ok := false; end if;
              when 21 => if b /= x"00" then ip_ok := false; end if;
              when 23 => if b /= x"11" then ip_ok := false; end if;
              when 36 | 37 => udp_port := ((udp_port * 256) + to_integer(unsigned(b))) mod 65536;
              when 38 | 39 => udp_length := ((udp_length * 256) + to_integer(unsigned(b))) mod 65536;
              when 40 | 41 => udp_ck := ((udp_ck * 256) + to_integer(unsigned(b))) mod 65536;
              when others => null;
            end case;
            if pos >= 14 and pos <= 33 then
              if ((pos - 14) mod 2) = 0 then
                ip_prev := b;
              else
                ip_sum := ip_sum + (to_integer(unsigned(ip_prev)) * 256 + to_integer(unsigned(b)));
              end if;
            end if;
            if pos >= 26 and pos <= 33 then
              if ((pos - 26) mod 2) = 0 then
                ip_prev := b;
              else
                pseudo_sum := pseudo_sum + (to_integer(unsigned(ip_prev)) * 256 + to_integer(unsigned(b)));
              end if;
            end if;
            if pos = 41 then
              -- Cycle boundary: include UDP checksum low byte before validation.
              -- The next state uses registered process variables; this prevents
              -- BRAM DOUT -> checksum fold -> packet-control paths.
              state <= S_HEADER_VERIFY;
            else
              pos <= pos + 1;
              fetch_return <= S_HEADER; state <= S_FETCH;
            end if;

          when S_HEADER_VERIFY =>
              if eth_type /= 16#0800# or udp_port /= G_UDP_PORT then
                ignored_q <= ignored_q + 1;
                state <= S_IDLE;
              elsif not ip_ok or ip_length < 48 or udp_length < 28 or
                    ip_length /= 20 + udp_length or 14 + ip_length > frame_len then
                fatal_q <= '1'; reason_q <= x"2"; state <= S_POISON;
              elsif fold_sum(ip_sum) /= 65535 then
                fatal_q <= '1'; reason_q <= x"3"; state <= S_POISON;
              else
                payload_end <= 34 + udp_length;
                if udp_ck = 0 then
                  pos <= 42; mold_session := (others => '0');
                  mold_seq := (others => '0'); mold_count := 0;
                  fetch_return <= S_MOLD; state <= S_FETCH;
                else
                  pos <= 34;
                  udp_sum := pseudo_sum + 17 + udp_length;
                  fetch_return <= S_UDP_SUM; state <= S_FETCH;
                end if;
              end if;

          when S_UDP_SUM =>
            b := frame_byte_q;
            if ((pos - 34) mod 2) = 0 then
              udp_prev := b;
            else
              udp_sum := udp_sum + (to_integer(unsigned(udp_prev)) * 256 + to_integer(unsigned(b)));
            end if;
            if pos = 34 + udp_length - 1 then
              if (udp_length mod 2) = 1 then
                udp_sum := udp_sum + (to_integer(unsigned(b)) * 256);
              end if;
              -- The last checksum update is registered before fold/check.
              state <= S_UDP_VERIFY;
            else
              pos <= pos + 1;
              fetch_return <= S_UDP_SUM; state <= S_FETCH;
            end if;

          when S_UDP_VERIFY =>
            if fold_sum(udp_sum) /= 65535 then
              fatal_q <= '1'; reason_q <= x"4"; state <= S_POISON;
            else
              pos <= 42; mold_session := (others => '0');
              mold_seq := (others => '0'); mold_count := 0;
              fetch_return <= S_MOLD; state <= S_FETCH;
            end if;

          when S_MOLD =>
            b := frame_byte_q;
            if pos >= 42 and pos <= 51 then
              mold_session := mold_session(71 downto 0) & b;
            elsif pos >= 52 and pos <= 59 then
              mold_seq := shift_left(mold_seq, 8) or resize(unsigned(b), 64);
            elsif pos = 60 or pos = 61 then
              mold_count := (mold_count * 256 + to_integer(unsigned(b))) mod 65536;
            end if;
            if pos = 61 then
              -- Register final message-count low byte before comparison.
              state <= S_MOLD_VERIFY;
            else
              pos <= pos + 1;
              fetch_return <= S_MOLD; state <= S_FETCH;
            end if;

          when S_MOLD_VERIFY =>
              if mold_count = 65535 then
                fatal_q <= '1'; reason_q <= x"A"; state <= S_POISON;
              elsif first_session = '0' and mold_seq /= to_unsigned(1,64) then
                fatal_q <= '1'; reason_q <= x"B"; state <= S_POISON;
              elsif (first_session = '1' and mold_session /= session_q) or
                    mold_seq /= seq_expected_q then
                fatal_q <= '1'; reason_q <= x"6"; state <= S_POISON;
              else
                first_session <= '1';
                session_q <= mold_session;
                if mold_count = 0 then
                  if payload_end /= 62 then
                    fatal_q <= '1'; reason_q <= x"5"; state <= S_POISON;
                  else
                    accepted_q <= accepted_q + 1;
                    state <= S_IDLE;
                  end if;
                else
                  msg_count_left <= mold_count;
                  pos <= 62;
                  fetch_return <= S_LENGTH_HI; state <= S_FETCH;
                end if;
              end if;

          when S_LENGTH_HI =>
            if pos >= payload_end then
              fatal_q <= '1'; reason_q <= x"5"; state <= S_POISON;
            else
              len_hi := to_integer(unsigned(frame_byte_q)) * 256;
              pos <= pos + 1;
              fetch_return <= S_LENGTH_LO; state <= S_FETCH;
            end if;

          when S_LENGTH_LO =>
            if pos >= payload_end then
              fatal_q <= '1'; reason_q <= x"5"; state <= S_POISON;
            else
              n := len_hi + to_integer(unsigned(frame_byte_q));
              if n = 0 or n > 512 or pos + 1 + n > payload_end then
                fatal_q <= '1'; reason_q <= x"7"; state <= S_POISON;
              else
                msg_len <= n;
                byte_idx <= 0;
                pos <= pos + 1;
                order_id_q <= (others => '0'); new_id_q <= (others => '0');
                stock_q <= (others => '0'); qty_q <= (others => '0');
                price_q <= (others => '0'); side_q <= '0';
                type_q <= (others => '0');
                fetch_return <= S_ITCH; state <= S_FETCH;
              end if;
            end if;

          when S_ITCH =>
            b := frame_byte_q;
            if byte_idx = 0 then
              type_q <= b;
              n := expected_length(b);
              if n /= 0 and n /= msg_len then
                fatal_q <= '1'; reason_q <= x"7"; state <= S_POISON;
              end if;
            elsif byte_idx = 1 or byte_idx = 2 then
              stock_q <= stock_q(7 downto 0) & b;
            end if;
            if byte_idx >= 11 and byte_idx <= 18 then
              order_id_q <= order_id_q(55 downto 0) & b;
            end if;
            if type_q = x"55" and byte_idx >= 19 and byte_idx <= 26 then
              new_id_q <= new_id_q(55 downto 0) & b;
            end if;
            if (type_q = x"41" or type_q = x"46") then
              if byte_idx = 19 then
                if b = x"53" then side_q <= '1';
                elsif b = x"42" then side_q <= '0';
                else fatal_q <= '1'; reason_q <= x"7"; state <= S_POISON;
                end if;
              elsif byte_idx >= 20 and byte_idx <= 23 then
                qty_q <= qty_q(23 downto 0) & b;
              elsif byte_idx >= 32 and byte_idx <= 35 then
                price_q <= price_q(23 downto 0) & b;
              end if;
            elsif (type_q = x"45" or type_q = x"43" or type_q = x"58") then
              if byte_idx >= 19 and byte_idx <= 22 then
                qty_q <= qty_q(23 downto 0) & b;
              end if;
              if type_q = x"43" and byte_idx >= 32 and byte_idx <= 35 then
                price_q <= price_q(23 downto 0) & b;
              end if;
            elsif type_q = x"55" then
              if byte_idx >= 27 and byte_idx <= 30 then
                qty_q <= qty_q(23 downto 0) & b;
              elsif byte_idx >= 31 and byte_idx <= 34 then
                price_q <= price_q(23 downto 0) & b;
              end if;
            end if;
            pos <= pos + 1;
            if byte_idx = msg_len - 1 then
              state <= S_CHECK_MSG;
            else
              byte_idx <= byte_idx + 1;
              fetch_return <= S_ITCH; state <= S_FETCH;
            end if;

          when S_CHECK_MSG =>
            if expected_length(type_q) = 0 then
              state <= S_NEXT;
            elsif ((type_q = x"41" or type_q = x"46" or type_q = x"55") and
                    (qty_q = x"00000000" or price_q = x"00000000")) or
                  ((type_q = x"45" or type_q = x"43" or type_q = x"58") and
                    qty_q = x"00000000") then
              fatal_q <= '1'; reason_q <= x"7"; state <= S_POISON;
            else
              state <= S_ISSUE;
            end if;

          when S_ISSUE =>
            if idx_ready = '1' then
              issued_q <= issued_q + 1;
              last_id_q <= order_id_q(31 downto 0);
              last_type_q <= type_q;
              state <= S_RESPONSE;
            end if;

          when S_RESPONSE =>
            if idx_rsp_valid = '1' then
              if idx_rsp_status /= "000" then
                fatal_q <= '1'; reason_q <= x"9"; state <= S_POISON;
              elsif delta_in_ready = '1' then
                -- index response is consumed and decoded atomically next.
                state <= S_LEVEL_WAIT;
              end if;
            end if;

          when S_LEVEL_WAIT =>
            if level_done='1' then
              if level_done_error='1' or level_fatal='1' then
                fatal_q <= '1'; reason_q <= x"C"; state <= S_POISON;
              else
                state <= S_NEXT;
              end if;
            end if;

          when S_NEXT =>
            if seq_expected_q = (seq_expected_q'range => '1') then
              fatal_q <= '1'; reason_q <= x"6"; state <= S_POISON;
            else
              seq_expected_q <= seq_expected_q + 1;
              messages_q <= messages_q + 1;
              if msg_count_left = 1 then
                if pos /= payload_end then
                  fatal_q <= '1'; reason_q <= x"5"; state <= S_POISON;
                else
                  accepted_q <= accepted_q + 1;
                  state <= S_IDLE;
                end if;
              else
                msg_count_left <= msg_count_left - 1;
                fetch_return <= S_LENGTH_HI; state <= S_FETCH;
              end if;
            end if;

          when S_POISON => null;
        end case;
      end if;
    end if;
  end process;
end architecture;
