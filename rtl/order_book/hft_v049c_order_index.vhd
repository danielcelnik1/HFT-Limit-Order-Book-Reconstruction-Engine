-- SPDX-License-Identifier: MIT
-- HFT v0.4.0: standalone, single-issue Level-3 order-ID index and record store.
-- One clock domain. Dual BRAM structures (bucket heads + packed order records).
-- Full 64-bit key comparisons; arbitrary collision depth, bounded by capacity.
-- Frees/reuses record slots without clearing the record BRAM on reset.
-- Not yet connected to Ethernet, ITCH decoding, or price-level aggregation.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity hft_v049c_order_index is
  generic (
    G_BUCKET_BITS : positive := 12;
    G_RECORD_BITS : positive := 12
  );
  port (
    clk          : in std_logic;
    rst          : in std_logic;
    init_done    : out std_logic;
    cmd_valid    : in std_logic;
    cmd_ready    : out std_logic;
    cmd_opcode   : in std_logic_vector(2 downto 0);
    cmd_order_id : in std_logic_vector(63 downto 0);
    cmd_new_id   : in std_logic_vector(63 downto 0);
    cmd_symbol   : in std_logic_vector(15 downto 0);
    cmd_side     : in std_logic; -- 0=bid, 1=ask
    cmd_price    : in std_logic_vector(31 downto 0); -- integer price ticks
    cmd_qty      : in std_logic_vector(31 downto 0);
    rsp_valid    : out std_logic;
    rsp_ready    : in std_logic;
    rsp_status   : out std_logic_vector(2 downto 0);
    rsp_slot     : out std_logic_vector(G_RECORD_BITS-1 downto 0);
    rsp_symbol   : out std_logic_vector(15 downto 0);
    rsp_side     : out std_logic;
    rsp_old_price : out std_logic_vector(31 downto 0);
    rsp_old_qty   : out std_logic_vector(31 downto 0);
    rsp_new_price : out std_logic_vector(31 downto 0);
    rsp_new_qty   : out std_logic_vector(31 downto 0);
    active_orders : out std_logic_vector(31 downto 0);
    completed_ops : out std_logic_vector(31 downto 0);
    rejected_ops  : out std_logic_vector(31 downto 0);
    key_collisions: out std_logic_vector(31 downto 0);
    reused_slots  : out std_logic_vector(31 downto 0)
  );
end entity;

architecture rtl of hft_v049c_order_index is
  constant C_BUCKETS  : natural := 2 ** G_BUCKET_BITS;
  constant C_CAPACITY : natural := 2 ** G_RECORD_BITS;
  constant C_PTR_W    : natural := G_RECORD_BITS + 1;
  constant C_NULL     : natural := C_CAPACITY;
  constant C_RECORD_W : natural := C_PTR_W + 145;
  subtype t_ptr is std_logic_vector(C_PTR_W-1 downto 0);
  subtype t_rec is std_logic_vector(C_RECORD_W-1 downto 0);
  type t_head_ram is array(0 to C_BUCKETS-1) of t_ptr;
  type t_order_ram is array(0 to C_CAPACITY-1) of t_rec;
  signal head_ram : t_head_ram;
  signal order_ram : t_order_ram;
  attribute ram_style : string;
  attribute ram_style of head_ram : signal is "block";
  attribute ram_style of order_ram : signal is "ultra";

  constant C_OP_ADD      : std_logic_vector(2 downto 0) := "000"; -- ITCH A
  constant C_OP_ADD_ATTR : std_logic_vector(2 downto 0) := "001"; -- ITCH F
  constant C_OP_EXEC     : std_logic_vector(2 downto 0) := "010"; -- ITCH E
  constant C_OP_EXEC_PX  : std_logic_vector(2 downto 0) := "011"; -- ITCH C
  constant C_OP_CANCEL   : std_logic_vector(2 downto 0) := "100"; -- ITCH X
  constant C_OP_DELETE   : std_logic_vector(2 downto 0) := "101"; -- ITCH D
  constant C_OP_REPLACE  : std_logic_vector(2 downto 0) := "110"; -- ITCH U

  constant C_OK          : std_logic_vector(2 downto 0) := "000";
  constant C_DUP         : std_logic_vector(2 downto 0) := "001";
  constant C_MISSING     : std_logic_vector(2 downto 0) := "010";
  constant C_FULL        : std_logic_vector(2 downto 0) := "011";
  constant C_UNDERFLOW   : std_logic_vector(2 downto 0) := "100";
  constant C_NEW_DUP     : std_logic_vector(2 downto 0) := "101";
  constant C_BAD_CMD     : std_logic_vector(2 downto 0) := "110";

  type t_state is (
    S_CLEAR, S_IDLE, S_HEAD_READ, S_HEAD_CHECK,
    S_REC_CHECK, S_ALLOC_DECIDE,
    S_FREE_POP, S_INSERT_REC, S_INSERT_HEAD, S_UPDATE,
    S_UNLINK, S_FREE_REC, S_RELINK_READ, S_RELINK_REC,
    S_RELINK_HEAD, S_RESPONSE
  );
  signal state : t_state := S_CLEAR;
  signal clear_pos : natural range 0 to C_BUCKETS-1 := 0;
  signal next_unused : natural range 0 to C_CAPACITY := 0;
  signal free_head : natural range 0 to C_CAPACITY := C_NULL;
  signal head_q : t_ptr := (others => '0');
  signal rec_q, prev_rec, old_rec : t_rec := (others => '0');
  signal bucket_target, old_bucket, new_bucket : natural range 0 to C_BUCKETS-1 := 0;
  signal cursor, prev_idx, old_idx, old_prev_idx, old_next, alloc_idx :
    natural range 0 to C_CAPACITY := C_NULL;
  signal old_prev_rec : t_rec := (others => '0');
  signal lookup_new : std_logic := '0';
  signal lookup_id : std_logic_vector(63 downto 0) := (others => '0');
  signal cmd_op_q : std_logic_vector(2 downto 0);
  signal id_q, new_id_q : std_logic_vector(63 downto 0);
  signal symbol_q : std_logic_vector(15 downto 0);
  signal side_q : std_logic;
  signal price_q, qty_q : std_logic_vector(31 downto 0);
  signal rsp_status_q : std_logic_vector(2 downto 0) := C_OK;
  signal rsp_slot_q : std_logic_vector(G_RECORD_BITS-1 downto 0) := (others => '0');
  signal rsp_symbol_q : std_logic_vector(15 downto 0) := (others => '0');
  signal rsp_side_q : std_logic := '0';
  signal rsp_old_price_q, rsp_old_qty_q, rsp_new_price_q, rsp_new_qty_q :
    std_logic_vector(31 downto 0) := (others => '0');
  signal active_q : natural range 0 to C_CAPACITY := 0;
  signal committed_q, rejected_q, collisions_q, recycled_q : unsigned(31 downto 0) := (others => '0');

  function ptr(n : natural) return t_ptr is
  begin
    return std_logic_vector(to_unsigned(n, C_PTR_W));
  end function;
  function rec_next(r : t_rec) return natural is
  begin
    return to_integer(unsigned(r(C_PTR_W-1 downto 0)));
  end function;
  function rec_qty(r : t_rec) return std_logic_vector is
  begin
    return r(C_PTR_W+31 downto C_PTR_W);
  end function;
  function rec_price(r : t_rec) return std_logic_vector is
  begin
    return r(C_PTR_W+63 downto C_PTR_W+32);
  end function;
  function rec_side(r : t_rec) return std_logic is
  begin
    return r(C_PTR_W+64);
  end function;
  function rec_symbol(r : t_rec) return std_logic_vector is
  begin
    return r(C_PTR_W+80 downto C_PTR_W+65);
  end function;
  function rec_id(r : t_rec) return std_logic_vector is
  begin
    return r(C_PTR_W+144 downto C_PTR_W+81);
  end function;
  function make_rec(k : std_logic_vector(63 downto 0);
                    sym : std_logic_vector(15 downto 0);
                    s : std_logic; p, q : std_logic_vector(31 downto 0);
                    nxt : natural) return t_rec is
    variable r : t_rec := (others => '0');
  begin
    r(C_PTR_W-1 downto 0) := ptr(nxt);
    r(C_PTR_W+31 downto C_PTR_W) := q;
    r(C_PTR_W+63 downto C_PTR_W+32) := p;
    r(C_PTR_W+64) := s;
    r(C_PTR_W+80 downto C_PTR_W+65) := sym;
    r(C_PTR_W+144 downto C_PTR_W+81) := k;
    return r;
  end function;
  function with_next(r : t_rec; nxt : natural) return t_rec is
    variable v : t_rec := r;
  begin
    v(C_PTR_W-1 downto 0) := ptr(nxt);
    return v;
  end function;
  function with_qty(r : t_rec; q : std_logic_vector(31 downto 0)) return t_rec is
    variable v : t_rec := r;
  begin
    v(C_PTR_W+31 downto C_PTR_W) := q;
    return v;
  end function;
  -- UltraRAM: exactly one synchronous read port and one synchronous write port.
  -- The control FSM makes reads/writes mutually exclusive (no collisions).
  -- These signals are combinational address/enables; the data output is
  -- registered by the memory port on the same RX clock.
  signal order_rd_en, order_wr_en : std_logic := '0';
  signal order_rd_addr, order_wr_addr : natural range 0 to C_CAPACITY-1 := 0;
  signal order_wr_data : t_rec := (others => '0');
  -- Fast XOR fold: single combinational stage, full-key verification follows.
  -- V049C confines read-ahead speculation to the registered URAM address
  -- path; the 64-bit key comparator does not drive the URAM read enable.
  function hash_id(k : std_logic_vector(63 downto 0)) return natural is
    variable h : std_logic_vector(G_BUCKET_BITS-1 downto 0) := (others => '0');
  begin
    for i in 0 to 63 loop
      h(i mod G_BUCKET_BITS) := h(i mod G_BUCKET_BITS) xor k(i);
    end loop;
    return to_integer(unsigned(h));
  end function;

begin
  assert G_RECORD_BITS >= 2 and G_RECORD_BITS <= 14
    report "G_RECORD_BITS must be between 2 and 14" severity failure;
  assert G_BUCKET_BITS >= 1 and G_BUCKET_BITS <= 14
    report "G_BUCKET_BITS must be between 1 and 14" severity failure;

  cmd_ready <= '1' when state = S_IDLE else '0';
  init_done <= '0' when state = S_CLEAR else '1';
  rsp_valid <= '1' when state = S_RESPONSE else '0';
  rsp_status <= rsp_status_q;
  rsp_slot <= rsp_slot_q;
  rsp_symbol <= rsp_symbol_q;
  rsp_side <= rsp_side_q;
  rsp_old_price <= rsp_old_price_q;
  rsp_old_qty <= rsp_old_qty_q;
  rsp_new_price <= rsp_new_price_q;
  rsp_new_qty <= rsp_new_qty_q;
  active_orders <= std_logic_vector(to_unsigned(active_q, 32));
  completed_ops <= std_logic_vector(committed_q);
  rejected_ops <= std_logic_vector(rejected_q);
  key_collisions <= std_logic_vector(collisions_q);
  reused_slots <= std_logic_vector(recycled_q);

  order_port_control: process(all)
  begin
    order_rd_en <= '0'; order_wr_en <= '0';
    order_rd_addr <= 0; order_wr_addr <= 0;
    order_wr_data <= (others => '0');
    case state is
      -- Read-ahead: head_q is already registered in S_HEAD_READ.
      -- The first URAM record is fetched on S_HEAD_CHECK's clock edge.
      when S_HEAD_CHECK =>
        if to_integer(unsigned(head_q)) < C_CAPACITY then
          order_rd_en <= '1';
          order_rd_addr <= to_integer(unsigned(head_q));
        end if;
      -- The next linked record is fetched on the SAME edge as the
      -- comparison of the current registered rec_q, rather than entering
      -- a separate read state. No asynchronous memory port is introduced.
      when S_REC_CHECK =>
        if rec_next(rec_q) < C_CAPACITY then
          order_rd_en <= '1';
          order_rd_addr <= rec_next(rec_q);
        end if;
      -- Speculatively read the free-list head as soon as the allocator
      -- chooses a recycled slot; S_FREE_POP consumes registered rec_q.
      when S_ALLOC_DECIDE =>
        if free_head < C_CAPACITY then
          order_rd_en <= '1';
          order_rd_addr <= free_head;
        end if;
      when S_INSERT_REC =>
        if alloc_idx < C_CAPACITY then
          order_wr_en <= '1'; order_wr_addr <= alloc_idx;
          order_wr_data <= make_rec(id_q, symbol_q, side_q,
                price_q, qty_q, to_integer(unsigned(head_q)));
        end if;
      when S_UPDATE =>
        if old_idx < C_CAPACITY then
          order_wr_en <= '1'; order_wr_addr <= old_idx;
          order_wr_data <= with_qty(old_rec, rsp_new_qty_q);
        end if;
      when S_UNLINK =>
        if old_prev_idx < C_CAPACITY then
          order_wr_en <= '1'; order_wr_addr <= old_prev_idx;
          order_wr_data <= with_next(old_prev_rec, old_next);
        end if;
      when S_FREE_REC =>
        if old_idx < C_CAPACITY then
          order_wr_en <= '1'; order_wr_addr <= old_idx;
          order_wr_data <= make_rec((others => '0'), (others => '0'),
                '0', (others => '0'), (others => '0'), free_head);
        end if;
      when S_RELINK_REC =>
        if old_idx < C_CAPACITY then
          order_wr_en <= '1'; order_wr_addr <= old_idx;
          order_wr_data <= make_rec(new_id_q, rec_symbol(old_rec),
              rec_side(old_rec), price_q, qty_q,
              to_integer(unsigned(head_q)));
        end if;
      when others => null;
    end case;
  end process;

  order_uram_ports: process(clk)
  begin
    if rising_edge(clk) then
      if order_wr_en = '1' and rst = '0' then
        order_ram(order_wr_addr) <= order_wr_data;
      end if;
      if order_rd_en = '1' and rst = '0' then
        rec_q <= order_ram(order_rd_addr);
      end if;
    end if;
  end process;

  process(clk)
    variable n : natural;
    variable qleft : unsigned(31 downto 0);
    variable valid_event : boolean;
    variable is_add : boolean;
  begin
    if rising_edge(clk) then
      if rst = '1' then
        state <= S_CLEAR;
        clear_pos <= 0;
        next_unused <= 0;
        free_head <= C_NULL;
        active_q <= 0;
        committed_q <= (others => '0');
        rejected_q <= (others => '0');
        collisions_q <= (others => '0');
        recycled_q <= (others => '0');
        rsp_status_q <= C_OK;
      else
        case state is
          when S_CLEAR =>
            -- Never reset the RAM arrays: this is a one-bucket-per-cycle BRAM
            -- initialization FSM. Unreachable/stale records remain harmless.
            head_ram(clear_pos) <= ptr(C_NULL);
            if clear_pos = C_BUCKETS-1 then
              clear_pos <= 0;
              state <= S_IDLE;
            else
              clear_pos <= clear_pos + 1;
            end if;

          when S_IDLE =>
            if cmd_valid = '1' then
              cmd_op_q <= cmd_opcode;
              id_q <= cmd_order_id;
              new_id_q <= cmd_new_id;
              symbol_q <= cmd_symbol;
              side_q <= cmd_side;
              price_q <= cmd_price;
              qty_q <= cmd_qty;
              lookup_new <= '0';
              lookup_id <= cmd_order_id;
              old_bucket <= hash_id(cmd_order_id);
              bucket_target <= hash_id(cmd_order_id);
              rsp_old_price_q <= (others => '0');
              rsp_old_qty_q <= (others => '0');
              rsp_new_price_q <= (others => '0');
              rsp_new_qty_q <= (others => '0');
              rsp_symbol_q <= (others => '0');
              rsp_side_q <= '0';
              rsp_slot_q <= (others => '0');
              valid_event := cmd_opcode /= "111";
              is_add := (cmd_opcode = C_OP_ADD or cmd_opcode = C_OP_ADD_ATTR);
              if not valid_event or
                 ((is_add or cmd_opcode = C_OP_REPLACE) and
                  (unsigned(cmd_qty) = 0 or unsigned(cmd_price) = 0)) or
                 ((cmd_opcode = C_OP_EXEC or cmd_opcode = C_OP_EXEC_PX or
                   cmd_opcode = C_OP_CANCEL) and unsigned(cmd_qty) = 0) or
                 (cmd_opcode = C_OP_REPLACE and cmd_order_id = cmd_new_id) then
                rsp_status_q <= C_BAD_CMD;
                rejected_q <= rejected_q + 1;
                state <= S_RESPONSE;
              else
                state <= S_HEAD_READ;
              end if;
            end if;

          when S_HEAD_READ =>
            head_q <= head_ram(bucket_target);
            state <= S_HEAD_CHECK;

          when S_HEAD_CHECK =>
            n := to_integer(unsigned(head_q));
            prev_idx <= C_NULL;
            cursor <= n;
            if n = C_NULL then
              if lookup_new = '1' then
                state <= S_UNLINK;
              elsif cmd_op_q = C_OP_ADD or cmd_op_q = C_OP_ADD_ATTR then
                state <= S_ALLOC_DECIDE;
              else
                rsp_status_q <= C_MISSING;
                rejected_q <= rejected_q + 1;
                state <= S_RESPONSE;
              end if;
            else
              -- URAM record is read on this S_HEAD_CHECK edge.
              state <= S_REC_CHECK;
            end if;

          when S_REC_CHECK =>
            if rec_id(rec_q) = lookup_id then
              if lookup_new = '1' then
                -- The replacement ID already exists; old record unchanged.
                rsp_status_q <= C_NEW_DUP;
                rejected_q <= rejected_q + 1;
                state <= S_RESPONSE;
              elsif cmd_op_q = C_OP_ADD or cmd_op_q = C_OP_ADD_ATTR then
                rsp_status_q <= C_DUP;
                rejected_q <= rejected_q + 1;
                state <= S_RESPONSE;
              else
                old_idx <= cursor;
                old_rec <= rec_q;
                old_prev_idx <= prev_idx;
                old_prev_rec <= prev_rec;
                old_next <= rec_next(rec_q);
                rsp_slot_q <= std_logic_vector(to_unsigned(cursor, G_RECORD_BITS));
                rsp_symbol_q <= rec_symbol(rec_q);
                rsp_side_q <= rec_side(rec_q);
                rsp_old_price_q <= rec_price(rec_q);
                rsp_old_qty_q <= rec_qty(rec_q);
                if cmd_op_q = C_OP_REPLACE then
                  lookup_new <= '1';
                  lookup_id <= new_id_q;
                  new_bucket <= hash_id(new_id_q);
                  bucket_target <= hash_id(new_id_q);
                  state <= S_HEAD_READ;
                elsif cmd_op_q = C_OP_DELETE then
                  state <= S_UNLINK;
                else
                  if unsigned(qty_q) > unsigned(rec_qty(rec_q)) then
                    rsp_status_q <= C_UNDERFLOW;
                    rejected_q <= rejected_q + 1;
                    state <= S_RESPONSE;
                  elsif unsigned(qty_q) = unsigned(rec_qty(rec_q)) then
                    state <= S_UNLINK;
                  else
                    qleft := unsigned(rec_qty(rec_q)) - unsigned(qty_q);
                    rsp_new_price_q <= rec_price(rec_q);
                    rsp_new_qty_q <= std_logic_vector(qleft);
                    state <= S_UPDATE;
                  end if;
                end if;
              end if;
            else
              collisions_q <= collisions_q + 1;
              n := rec_next(rec_q);
              if n = C_NULL then
                if lookup_new = '1' then
                  state <= S_UNLINK;
                elsif cmd_op_q = C_OP_ADD or cmd_op_q = C_OP_ADD_ATTR then
                  state <= S_ALLOC_DECIDE;
                else
                  rsp_status_q <= C_MISSING;
                  rejected_q <= rejected_q + 1;
                  state <= S_RESPONSE;
                end if;
              else
                prev_idx <= cursor;
                prev_rec <= rec_q;
                cursor <= n;
                -- Next URAM record was fetched speculatively on this edge.
                state <= S_REC_CHECK;
              end if;
            end if;

          when S_ALLOC_DECIDE =>
            -- Prefer recycled slots; the first free takes precedence even
            -- while never-used capacity remains.
            if free_head /= C_NULL then
              alloc_idx <= free_head;
              -- Free-list entry was read on the S_ALLOC_DECIDE edge.
              state <= S_FREE_POP;
            elsif next_unused < C_CAPACITY then
              alloc_idx <= next_unused;
              next_unused <= next_unused + 1;
              state <= S_INSERT_REC;
            else
              rsp_status_q <= C_FULL;
              rejected_q <= rejected_q + 1;
              state <= S_RESPONSE;
            end if;

          when S_FREE_POP =>
            free_head <= rec_next(rec_q);
            recycled_q <= recycled_q + 1;
            state <= S_INSERT_REC;

          when S_INSERT_REC =>
            -- Insert at bucket head. head_q remains the original head read
            -- during the full-key duplicate scan.
            state <= S_INSERT_HEAD;

          when S_INSERT_HEAD =>
            head_ram(old_bucket) <= ptr(alloc_idx);
            active_q <= active_q + 1;
            committed_q <= committed_q + 1;
            rsp_status_q <= C_OK;
            rsp_slot_q <= std_logic_vector(to_unsigned(alloc_idx, G_RECORD_BITS));
            rsp_symbol_q <= symbol_q;
            rsp_side_q <= side_q;
            rsp_new_price_q <= price_q;
            rsp_new_qty_q <= qty_q;
            state <= S_RESPONSE;

          when S_UPDATE =>
            rsp_status_q <= C_OK;
            committed_q <= committed_q + 1;
            state <= S_RESPONSE;

          when S_UNLINK =>
            -- Remove OLD order from its collision chain before recycling
            -- or re-linking it. No other command can enter during this FSM.
            if old_prev_idx = C_NULL then
              head_ram(old_bucket) <= ptr(old_next);
            else
              null; -- Memory port performs the unlink write.
            end if;
            if cmd_op_q = C_OP_REPLACE then
              state <= S_RELINK_READ;
            else
              state <= S_FREE_REC;
            end if;

          when S_FREE_REC =>
            -- On complete execution / cancel, and on delete, the order is
            -- no longer active; its slot joins the free-list stack.
            free_head <= old_idx;
            active_q <= active_q - 1;
            -- Full E/C/X executions must return resting price with new_qty=0.
            -- Downstream atomic delta must not infer the execution trade price.
            if cmd_op_q /= C_OP_DELETE then
              rsp_new_price_q <= rec_price(old_rec);
            end if;
            rsp_status_q <= C_OK;
            committed_q <= committed_q + 1;
            state <= S_RESPONSE;

          when S_RELINK_READ =>
            -- Important: re-read NEW bucket AFTER unlink; handles same-bucket
            -- replacement without a stale-head self-loop.
            head_q <= head_ram(new_bucket);
            state <= S_RELINK_REC;

          when S_RELINK_REC =>
            state <= S_RELINK_HEAD;

          when S_RELINK_HEAD =>
            head_ram(new_bucket) <= ptr(old_idx);
            rsp_new_price_q <= price_q;
            rsp_new_qty_q <= qty_q;
            rsp_status_q <= C_OK;
            committed_q <= committed_q + 1;
            state <= S_RESPONSE;

          when S_RESPONSE =>
            if rsp_ready = '1' then
              state <= S_IDLE;
            end if;
        end case;
      end if;
    end if;
  end process;
end architecture;
