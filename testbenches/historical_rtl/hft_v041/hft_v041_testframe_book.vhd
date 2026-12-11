-- SPDX-License-Identifier: MIT
-- v0.4.1 synthetic test-frame to order-index integration, ONE RX clock domain.
-- THIS IS NOT A MOLDUDP64 / ITCH DECODER. Only accepted v0.1 frame sequences
-- are mapped as: even sequence -> ADD ID=floor(seq/2), odd -> DELETE same ID.
-- Fail closed on gaps, upstream halt, queue overflow, or core reject.
-- All counters and index internal state are reset only by a local RX reset,
-- except an error poisons/clears the order index while retaining error telemetry.
-- No CDC: frame_accepted, frame_seq, stream_halted MUST be RX-clock local.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity hft_v041_testframe_book is
  generic (
    G_FIFO_BITS   : positive := 4;
    G_BUCKET_BITS : positive := 10;
    G_RECORD_BITS : positive := 10
  );
  port (
    clk, rst : in std_logic;
    frame_accepted : in std_logic;
    frame_seq : in std_logic_vector(31 downto 0);
    stream_halted : in std_logic;
    book_ready : out std_logic;
    fatal : out std_logic;
    fatal_reason : out std_logic_vector(2 downto 0);
    fifo_occupancy : out std_logic_vector(7 downto 0);
    events_seen, events_dispatched, responses_seen : out std_logic_vector(31 downto 0);
    expected_seq : out std_logic_vector(31 downto 0);
    active_orders, completed_ops, rejected_ops : out std_logic_vector(31 downto 0);
    reused_slots, collisions : out std_logic_vector(31 downto 0)
  );
end entity;

architecture rtl of hft_v041_testframe_book is
  constant C_DEPTH : natural := 2 ** G_FIFO_BITS;
  type t_fifo is array (0 to C_DEPTH - 1) of std_logic_vector(31 downto 0);
  signal seq_fifo : t_fifo := (others => (others => '0'));
  signal wr_ptr, rd_ptr : natural range 0 to C_DEPTH-1 := 0;
  signal count_q : natural range 0 to C_DEPTH := 0;
  signal expected_q, seen_q, issued_q, responses_q : unsigned(31 downto 0) := (others => '0');
  signal fatal_q : std_logic := '0';
  signal reason_q : std_logic_vector(2 downto 0) := (others => '0');
  signal idx_rst, idx_ready, idx_init, idx_rsp_valid : std_logic;
  signal cmd_valid_q : std_logic;
  signal cmd_seq : std_logic_vector(31 downto 0);
  signal rsp_status : std_logic_vector(2 downto 0);
  signal idx_opcode : std_logic_vector(2 downto 0);
  signal idx_id : std_logic_vector(63 downto 0);
  signal idx_price, idx_qty : std_logic_vector(31 downto 0);
  signal idx_active, idx_completed, idx_rejected, idx_collisions, idx_reused : std_logic_vector(31 downto 0);
  function next_ptr(ptr : natural) return natural is
  begin
    if ptr = C_DEPTH-1 then return 0; else return ptr + 1; end if;
  end function;
begin
  assert G_FIFO_BITS >= 1 and G_FIFO_BITS <= 7
    report "G_FIFO_BITS must be between 1 and 7" severity failure;
  book_ready <= idx_init and not fatal_q and not stream_halted;
  fatal <= fatal_q or stream_halted;
  fatal_reason <= reason_q when fatal_q = '1' else "100" when stream_halted = '1' else "000";
  fifo_occupancy <= std_logic_vector(to_unsigned(count_q, 8));
  events_seen <= std_logic_vector(seen_q);
  events_dispatched <= std_logic_vector(issued_q);
  responses_seen <= std_logic_vector(responses_q);
  expected_seq <= std_logic_vector(expected_q);
  active_orders <= idx_active;
  completed_ops <= idx_completed;
  rejected_ops <= idx_rejected;
  reused_slots <= idx_reused;
  collisions <= idx_collisions;

  -- Read head remains stable while the index is busy. The core samples only
  -- cmd_valid && cmd_ready, so command fields remain fixed until acceptance.
  cmd_seq <= seq_fifo(rd_ptr);
  cmd_valid_q <= '1' when count_q > 0 and fatal_q = '0' and
                          stream_halted = '0' and idx_init = '1' else '0';
  idx_opcode <= "000" when cmd_seq(0) = '0' else "101";
  idx_id <= x"00000000" & '0' & cmd_seq(31 downto 1);
  idx_price <= std_logic_vector(to_unsigned(1925000, 32) +
                 resize(unsigned(cmd_seq(7 downto 1) & '0'), 32));
  idx_qty <= x"00000064";
  idx_rst <= rst or fatal_q or stream_halted;

  u_order_index : entity work.hft_v040_order_index
    generic map (G_BUCKET_BITS => G_BUCKET_BITS, G_RECORD_BITS => G_RECORD_BITS)
    port map (
      clk => clk, rst => idx_rst, init_done => idx_init,
      cmd_valid => cmd_valid_q, cmd_ready => idx_ready,
      cmd_opcode => idx_opcode, cmd_order_id => idx_id,
      cmd_new_id => (others => '0'), cmd_symbol => x"0041",
      cmd_side => '0', cmd_price => idx_price, cmd_qty => idx_qty,
      rsp_valid => idx_rsp_valid, rsp_ready => '1', rsp_status => rsp_status,
      rsp_slot => open, rsp_symbol => open, rsp_side => open,
      rsp_old_price => open, rsp_old_qty => open,
      rsp_new_price => open, rsp_new_qty => open,
      active_orders => idx_active, completed_ops => idx_completed,
      rejected_ops => idx_rejected, key_collisions => idx_collisions,
      reused_slots => idx_reused
    );

  process(clk)
    variable push, pop : boolean;
  begin
    if rising_edge(clk) then
      if rst = '1' then
        wr_ptr <= 0;
        rd_ptr <= 0;
        count_q <= 0;
        expected_q <= (others => '0');
        seen_q <= (others => '0');
        issued_q <= (others => '0');
        responses_q <= (others => '0');
        fatal_q <= '0';
        reason_q <= "000";
      elsif fatal_q = '0' then
        if stream_halted = '1' then
          fatal_q <= '1';
          reason_q <= "100";
        elsif idx_rsp_valid = '1' and rsp_status /= "000" then
          -- No partial replays. Reset index and require a fresh full snapshot.
          fatal_q <= '1';
          reason_q <= "011";
        else
          push := frame_accepted = '1';
          pop := cmd_valid_q = '1' and idx_ready = '1';
          if idx_rsp_valid = '1' then
            responses_q <= responses_q + 1;
          end if;
          if push then
            seen_q <= seen_q + 1;
            if unsigned(frame_seq) /= expected_q then
              fatal_q <= '1';
              reason_q <= "001";
            elsif count_q = C_DEPTH and not pop then
              fatal_q <= '1';
              reason_q <= "010";
            else
              seq_fifo(wr_ptr) <= frame_seq;
              wr_ptr <= next_ptr(wr_ptr);
              expected_q <= expected_q + 1;
            end if;
          end if;
          if pop then
            rd_ptr <= next_ptr(rd_ptr);
            issued_q <= issued_q + 1;
          end if;
          if push and (unsigned(frame_seq) = expected_q) and
             ((count_q < C_DEPTH) or pop) then
            if not pop then count_q <= count_q + 1; end if;
          elsif pop then
            count_q <= count_q - 1;
          end if;
        end if;
      end if;
    end if;
  end process;
end architecture;
