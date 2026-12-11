-- SPDX-License-Identifier: MIT
-- Single-clock v0.4.2 real Ethernet/IPv4/UDP/MoldUDP64/ITCH-to-order-index bridge.
-- The complete RX MAC stream is in the J10B RX clock domain; no added CDC.
-- Retain the conservative parse-and-commit FSM with fail-closed checks.
-- V049A2B removes the *second* frame RAM and replay: directly read the frame-store BRAM.
-- RX metadata predecode still validates the whole MAC frame before any book operation.
-- Single-clock registered RAM access; no asynchronous 1536-byte mux or RAM reset.
-- v0.4.2r4: synchronous RAM read/prefetch eliminates 1536x8 FF-CE fanout
-- and the pos->asynchronous RAM mux->checksum->FSM long timing cone.
-- No snapshot recovery, price-level aggregation, or backpressure to the TEMAC.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity hft_v049a2b_feed_book is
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

architecture rtl of hft_v049a2b_feed_book is
  -- Read port is registered *inside* the frame-store BRAM. Parsing only
  -- occurs after a complete frame and matching metadata are available.
  signal frame_byte_q : std_logic_vector(7 downto 0);
  signal ram_read : std_logic;
  -- V049A2: receive-side parsed metadata replaces post-replay header scan.
  -- v0.4.2r5: separate acceptance/sequence checks from RAM-byte arithmetic.
  type t_state is (S_IDLE, S_META_VERIFY, S_FETCH,
    S_LENGTH_HI, S_LENGTH_LO, S_ITCH, S_CHECK_MSG,
    S_ISSUE, S_RESPONSE, S_LEVEL_WAIT, S_NEXT, S_POISON);
  signal state : t_state := S_IDLE;
  signal fetch_return : t_state := S_LENGTH_HI;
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
  -- Direct frame-store read interface, no intermediate replay or frame RAM.
  signal store_available,store_claim,store_release : std_logic;
  signal store_length : std_logic_vector(12 downto 0);
  signal store_rd_address : std_logic_vector(12 downto 0);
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

  -- Simple dual-port inferred BRAM is owned by the frame store.
  -- No dual 1536-byte buffers or high-fanout frame RAM clock enables.
  store_rd_address <= std_logic_vector(to_unsigned(pos, 13));
  ram_read <= '1' when rst='0' and fatal_q='0' and state=S_FETCH and
                       pos<G_MAX_FRAME_BYTES else '0';

  -- Metadata and FIFO are in strict completed-frame order. Claim/popup
  -- and the metadata pop occur on the SAME edge. The slot is held until
  -- the associated event(s) complete, then explicitly released.
  store_claim <= '1' when state=S_IDLE and store_available='1' and pre_valid='1'
    and idx_init='1' and level_init='1' and rst='0' and fatal_q='0'
    and fifo_fatal='0' and pre_fatal='0' and level_fatal='0' else '0';
  pre_pop <= store_claim;
  u_predecode: entity work.hft_v049a2_stream_predecode
    generic map(G_MAX_FRAME_BYTES=>G_MAX_FRAME_BYTES,
                G_UDP_PORT=>G_UDP_PORT,G_SLOT_BITS=>3)
    port map(clk=>clk,rst=>rst,rx_data=>rx_tdata,rx_valid=>rx_tvalid,
      rx_last=>rx_tlast,rx_user=>rx_tuser,consume=>pre_pop,
      head_valid=>pre_valid,head_status=>pre_status,
      head_reason=>pre_reason,head_session=>pre_session,
      head_sequence=>pre_sequence,head_count=>pre_count,
      head_payload_end=>pre_payload_end,
      fatal=>pre_fatal,fatal_reason=>pre_fatal_reason);

  u_store: entity work.hft_v049a2b_frame_store
    generic map(G_FRAME_BYTES=>G_MAX_FRAME_BYTES,G_SLOT_BITS=>3)
    port map(clk=>clk,rst=>rst,rx_data=>rx_tdata,rx_valid=>rx_tvalid,
      rx_last=>rx_tlast,rx_user=>rx_tuser,
      claim=>store_claim,release_slot=>store_release,
      frame_available=>store_available,frame_length=>store_length,
      rd_en=>ram_read,rd_pos=>store_rd_address,rd_data=>frame_byte_q,
      fatal=>fifo_fatal,fatal_reason=>fifo_reason,
      frames_in=>fifo_frames_in,frames_out=>fifo_frames_out,
      occupancy=>fifo_occupancy,high_watermark=>fifo_high_watermark);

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
    variable len_hi : natural := 0;
  begin
    if rising_edge(clk) then
      if rst = '1' then
        state <= S_IDLE; fetch_return <= S_LENGTH_HI;
        store_release <= '0';
        held_status<=(others=>'0');held_reason<=(others=>'0');
        held_session<=(others=>'0');held_sequence<=(others=>'0');
        held_count<=(others=>'0');held_payload_end<=(others=>'0');
        frame_len <= 0; pos <= 0; byte_idx <= 0; payload_end <= 0;
        msg_len <= 0; msg_count_left <= 0;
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
      elsif fifo_fatal='1' then
        store_release<='0';
        fatal_q <= '1'; reason_q <= x"D"; state <= S_POISON;
      elsif pre_fatal='1' then
        store_release<='0';
        fatal_q <= '1'; reason_q <= x"D"; state <= S_POISON;
      elsif level_fatal='1' then
        store_release<='0';
        fatal_q <= '1'; reason_q <= x"C"; state <= S_POISON;
      elsif fatal_q = '1' then
        store_release<='0';
        state <= S_POISON;
      else
        -- One-cycle release pulse. Frame is freed only after the last ITCH
        -- operation completes or an explicitly ignored frame is verified.
        store_release <= '0';
        case state is
          when S_IDLE =>
            if store_claim='1' then
              seen_q <= seen_q + 1;
              frame_len <= to_integer(unsigned(store_length));
              held_status<=pre_status;held_reason<=pre_reason;
              held_session<=pre_session;held_sequence<=pre_sequence;
              held_count<=pre_count;held_payload_end<=pre_payload_end;
              state<=S_META_VERIFY;
            end if;

          when S_META_VERIFY =>
            if held_status="01" then
              ignored_q<=ignored_q+1;
              store_release <= '1'; state<=S_IDLE;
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
                  accepted_q<=accepted_q+1;store_release<='1';state<=S_IDLE;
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
                  store_release <= '1';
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
