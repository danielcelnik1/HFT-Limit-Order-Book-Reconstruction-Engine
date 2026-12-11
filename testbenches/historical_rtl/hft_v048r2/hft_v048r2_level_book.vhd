-- SPDX-License-Identifier: MIT
-- HFT v0.4.8: atomic open-addressed price-level engine, VHDL-2008.
-- Hash probes replace routine full-table lookup; tombstones preserve probe chains.
-- Registered per-symbol quote cache avoids routine full-table BBO rescans.
-- A missing cache entry or removal of an exhausted best level triggers a
-- complete synchronous BRAM scan, preserving correct multi-symbol BBO.
-- All mutations remain single-issue; errors fail closed, never silently drop.
-- Existing v0.4.7 order index, URAM, ETH FIFO and compressed TX unchanged.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity hft_v048r2_level_book is
  generic (G_LEVEL_BITS : positive := 8);
  port (
    clk, rst : in std_logic;
    init_done : out std_logic;
    in_valid : in std_logic;
    in_ready : out std_logic;
    in_error : in std_logic;
    in_symbol : in std_logic_vector(15 downto 0);
    in_side : in std_logic;
    in_remove : in std_logic;
    in_remove_price, in_remove_qty : in std_logic_vector(31 downto 0);
    in_remove_order : in std_logic;
    in_add : in std_logic;
    in_add_price, in_add_qty : in std_logic_vector(31 downto 0);
    in_add_order : in std_logic;
    done_valid, done_error : out std_logic;
    fatal : out std_logic;
    fatal_reason : out std_logic_vector(3 downto 0);
    bbo_snapshot_valid : out std_logic;
    bbo_symbol : out std_logic_vector(15 downto 0);
    bid_valid, ask_valid : out std_logic;
    best_bid_price, best_bid_qty : out std_logic_vector(31 downto 0);
    best_ask_price, best_ask_qty : out std_logic_vector(31 downto 0);
    snapshot_sequence : out std_logic_vector(31 downto 0);
    occupied_levels : out std_logic_vector(31 downto 0);
    -- V048R2 read-only classification strobes, coincident with BBO commit.
    perf_path_valid, perf_path_fast, perf_path_fallback : out std_logic
  );
end entity;

architecture rtl of hft_v048r2_level_book is
  constant C_LEVELS : natural := 2**G_LEVEL_BITS;
  constant C_NONE : natural := C_LEVELS;
  function small(a,b:natural) return natural is
  begin if a < b then return a; else return b; end if; end function;
  constant C_QBITS : natural := small(6,G_LEVEL_BITS);
  constant C_QSLOTS : natural := 2**C_QBITS;
  function hash_key(sym:std_logic_vector(15 downto 0);
                    side:std_logic;
                    price:std_logic_vector(31 downto 0)) return natural is
    variable h:unsigned(15 downto 0);
  begin
    h:=unsigned(sym) xor unsigned(price(15 downto 0)) xor
       unsigned(price(31 downto 16));
    if side='1' then h:=h xor x"9E37"; end if;
    return to_integer(h(G_LEVEL_BITS-1 downto 0));
  end function;
  function qindex(sym:std_logic_vector(15 downto 0)) return natural is
  begin return to_integer(unsigned(sym(C_QBITS-1 downto 0))); end function;
  -- record layout: ever_used(98), valid(97), symbol(96:81), side(80), price(79:48),
  -- agg_qty(47:16), order_count(15:0)
  subtype t_entry is std_logic_vector(98 downto 0);
  type t_ram is array(0 to C_LEVELS-1) of t_entry;
  signal level_ram : t_ram;
  attribute ram_style : string;
  attribute ram_style of level_ram : signal is "block";
  -- quote cache: tag[146:131], tag_valid[130], bid_valid[129],
  -- ask_valid[128], bid_price[127:96], bid_qty[95:64],
  -- ask_price[63:32], ask_qty[31:0]. Different stock symbols may
  -- collide in this cache; a tag miss always triggers a full rebuild.
  subtype t_quote is std_logic_vector(146 downto 0);
  type t_qram is array(0 to C_QSLOTS-1) of t_quote;
  signal quote_ram : t_qram;
  attribute ram_style of quote_ram : signal is "block";
  signal quote_read_q : t_quote := (others=>'0');
  type t_state is (S_CLEAR, S_IDLE, S_OLD_READ, S_OLD_CHECK,
                   S_NEW_READ, S_NEW_CHECK, S_DECIDE,
                   S_WRITE_OLD, S_WRITE_NEW, S_BBO_INIT, S_BBO_FAST, S_BBO_READ, S_BBO_CHECK,
                   S_PUBLISH, S_POISON);
  signal state : t_state := S_CLEAR;
  signal scan_pos : natural range 0 to C_LEVELS-1 := 0;
  signal probes : natural range 0 to C_LEVELS := 0;
  signal old_slot, new_slot, free_slot, add_slot : natural range 0 to C_LEVELS := C_NONE;
  signal old_entry, new_entry, read_q : t_entry := (others => '0');
  signal old_after, new_after : t_entry := (others => '0');
  signal do_write_old, do_write_new : std_logic := '0';
  signal req_symbol : std_logic_vector(15 downto 0) := (others => '0');
  signal req_side, req_remove, req_add, req_remove_order, req_add_order : std_logic := '0';
  signal req_rprice, req_rqty, req_aprice, req_aqty : std_logic_vector(31 downto 0) := (others => '0');
  signal bad_q, done_q, done_bad_q, pub_q : std_logic := '0';
  signal reason_q : std_logic_vector(3 downto 0) := (others => '0');
  signal bid_hit, ask_hit : std_logic := '0';
  signal bid_p, bid_q, ask_p, ask_q : std_logic_vector(31 downto 0) := (others => '0');
  signal published_sym : std_logic_vector(15 downto 0) := (others => '0');
  signal published_bid_p, published_bid_q, published_ask_p, published_ask_q : std_logic_vector(31 downto 0) := (others => '0');
  signal published_bid_v, published_ask_v : std_logic := '0';
  signal seq_q, occ_q : unsigned(31 downto 0) := (others => '0');
  signal perf_selected_fast : std_logic := '0';
  signal perf_valid_q, perf_fast_q, perf_fallback_q : std_logic := '0';

  function mk(valid : std_logic; sym : std_logic_vector(15 downto 0);
              side : std_logic; price : std_logic_vector(31 downto 0);
              qty : unsigned(31 downto 0); count : unsigned(15 downto 0)) return t_entry is
    variable v : t_entry := (others => '0');
  begin
    v(98) := '1'; v(97) := valid; v(96 downto 81) := sym; v(80) := side;
    v(79 downto 48) := price; v(47 downto 16) := std_logic_vector(qty);
    v(15 downto 0) := std_logic_vector(count);
    return v;
  end function;
  function matching(e : t_entry; sym : std_logic_vector(15 downto 0);
                    side : std_logic; price : std_logic_vector(31 downto 0)) return boolean is
  begin
    return e(97)='1' and e(96 downto 81)=sym and e(80)=side and e(79 downto 48)=price;
  end function;
begin
  assert G_LEVEL_BITS >= 2 and G_LEVEL_BITS <= 11
    report "G_LEVEL_BITS must be 2..11" severity failure;
  init_done <= '0' when state=S_CLEAR else '1';
  in_ready <= '1' when state=S_IDLE and bad_q='0' else '0';
  fatal <= bad_q; fatal_reason <= reason_q;
  done_valid <= done_q; done_error <= done_bad_q;
  bbo_snapshot_valid <= pub_q;
  bbo_symbol <= published_sym;
  bid_valid <= published_bid_v; ask_valid <= published_ask_v;
  best_bid_price <= published_bid_p; best_bid_qty <= published_bid_q;
  best_ask_price <= published_ask_p; best_ask_qty <= published_ask_q;
  snapshot_sequence <= std_logic_vector(seq_q);
  occupied_levels <= std_logic_vector(occ_q);
  perf_path_valid <= perf_valid_q;
  perf_path_fast <= perf_fast_q;
  perf_path_fallback <= perf_fallback_q;

  process(clk)
    variable e : t_entry;
    variable old_amount, old_count, new_amount, new_count : unsigned(31 downto 0);
    variable final_old_amount, final_old_count, final_new_amount, final_new_count : unsigned(32 downto 0);
    variable same_key, is_bad : boolean;
    variable target : natural range 0 to C_LEVELS;
    variable levels_delta : integer range -2 to 2;
  begin
    if rising_edge(clk) then
      done_q <= '0'; done_bad_q <= '0'; pub_q <= '0';
      perf_valid_q <= '0'; perf_fast_q <= '0'; perf_fallback_q <= '0';
      if rst='1' then
        state <= S_CLEAR; scan_pos <= 0; probes <= 0;
        old_slot <= C_NONE; new_slot <= C_NONE; free_slot <= C_NONE;
        do_write_old <= '0'; do_write_new <= '0';
        bad_q <= '0'; reason_q <= (others=>'0');
        published_sym <= (others=>'0');
        published_bid_v <= '0'; published_ask_v <= '0';
        published_bid_p <= (others=>'0'); published_ask_p <= (others=>'0');
        published_bid_q <= (others=>'0'); published_ask_q <= (others=>'0');
        seq_q <= (others=>'0'); occ_q <= (others=>'0');
        perf_selected_fast <= '0';
      else
        case state is
          when S_CLEAR =>
            -- Single write per cycle: BRAM-friendly bounded initialization.
            level_ram(scan_pos) <= (others=>'0');
            if scan_pos<C_QSLOTS then quote_ram(scan_pos) <= (others=>'0'); end if;
            if scan_pos=C_LEVELS-1 then
              scan_pos <= 0; state <= S_IDLE;
            else
              scan_pos <= scan_pos+1;
            end if;
          when S_IDLE =>
            if in_valid='1' then
              if in_error='1' then
                bad_q <= '1'; reason_q <= x"1";
                done_q <= '1'; done_bad_q <= '1'; state <= S_POISON;
              else
                req_symbol <= in_symbol; req_side <= in_side;
                req_remove <= in_remove; req_remove_order <= in_remove_order;
                req_add <= in_add; req_add_order <= in_add_order;
                req_rprice <= in_remove_price; req_rqty <= in_remove_qty;
                req_aprice <= in_add_price; req_aqty <= in_add_qty;
                old_slot <= C_NONE; new_slot <= C_NONE; free_slot <= C_NONE;
                quote_read_q <= quote_ram(qindex(in_symbol));
                probes <= 0;
                if in_remove='1' then
                  scan_pos <= hash_key(in_symbol,in_side,in_remove_price);
                  state <= S_OLD_READ;
                else
                  scan_pos <= hash_key(in_symbol,in_side,in_add_price);
                  state <= S_NEW_READ;
                end if;
              end if;
            end if;
          -- Open addressing, including never-used slots and tombstones.
          -- All reads have a registered BRAM read stage. At most C_LEVELS
          -- probes are allowed, even when the table is entirely tombstones.
          when S_OLD_READ =>
            read_q <= level_ram(scan_pos);
            state <= S_OLD_CHECK;
          when S_OLD_CHECK =>
            e:=read_q;
            if matching(e,req_symbol,req_side,req_rprice) then
              old_slot <= scan_pos; old_entry <= e;
              if req_add='1' and req_aprice/=req_rprice then
                scan_pos <= hash_key(req_symbol,req_side,req_aprice);
                probes <= 0; state <= S_NEW_READ;
              else
                state <= S_DECIDE;
              end if;
            elsif e(98)='0' or probes=C_LEVELS-1 then
              -- A required old key does not exist: S_DECIDE rejects atomically.
              state <= S_DECIDE;
            else
              if scan_pos=C_LEVELS-1 then scan_pos<=0;
              else scan_pos<=scan_pos+1; end if;
              probes<=probes+1; state<=S_OLD_READ;
            end if;
          when S_NEW_READ =>
            read_q <= level_ram(scan_pos);
            state <= S_NEW_CHECK;
          when S_NEW_CHECK =>
            e:=read_q;
            if matching(e,req_symbol,req_side,req_aprice) then
              new_slot <= scan_pos; new_entry <= e;
              state <= S_DECIDE;
            else
              if e(97)='0' and free_slot=C_NONE then
                free_slot <= scan_pos;
              end if;
              if e(98)='0' or probes=C_LEVELS-1 then
                state <= S_DECIDE;
              else
                if scan_pos=C_LEVELS-1 then scan_pos<=0;
                else scan_pos<=scan_pos+1; end if;
                probes<=probes+1; state<=S_NEW_READ;
              end if;
            end if;
          when S_DECIDE =>
            is_bad := false;
            same_key := req_remove='1' and req_add='1' and req_rprice=req_aprice;
            old_amount := (others=>'0'); old_count := (others=>'0');
            new_amount := (others=>'0'); new_count := (others=>'0');
            final_old_amount := (others=>'0'); final_old_count := (others=>'0');
            final_new_amount := (others=>'0'); final_new_count := (others=>'0');
            target := C_NONE; levels_delta := 0;
            do_write_old <= '0'; do_write_new <= '0';
            if req_remove='0' and req_add='0' then is_bad := true; end if;
            if req_remove='1' then
              if old_slot=C_NONE or req_rqty=x"00000000" then
                is_bad := true;
              else
                old_amount := unsigned(old_entry(47 downto 16));
                old_count := resize(unsigned(old_entry(15 downto 0)),32);
                if old_amount < unsigned(req_rqty) or old_count=0 then is_bad:=true;
                else
                  final_old_amount := resize(old_amount,33)-resize(unsigned(req_rqty),33);
                  final_old_count := resize(old_count,33);
                  if req_remove_order='1' then final_old_count := final_old_count-1; end if;
                  if (final_old_amount=0) /= (final_old_count=0) then is_bad:=true; end if;
                end if;
              end if;
            end if;
            if req_add='1' then
              if req_aqty=x"00000000" or req_aprice=x"00000000" or req_add_order/='1' then is_bad:=true; end if;
              if new_slot/=C_NONE then
                new_amount := unsigned(new_entry(47 downto 16));
                new_count := resize(unsigned(new_entry(15 downto 0)),32);
              end if;
            end if;
            if same_key and old_slot/=C_NONE then
              final_new_amount := final_old_amount + resize(unsigned(req_aqty),33);
              final_new_count := final_old_count+1;
              if final_new_amount(32)='1' or final_new_count>65535 then is_bad:=true; end if;
              if not is_bad then
                old_after <= mk('1',req_symbol,req_side,req_rprice,
                                final_new_amount(31 downto 0), final_new_count(15 downto 0));
                do_write_old <= '1';
              end if;
            else
              if req_remove='1' and not is_bad then
                if final_old_amount=0 then
                  old_after <= (98=>'1', others=>'0'); levels_delta := levels_delta-1;
                else
                  old_after <= mk('1',req_symbol,req_side,req_rprice,
                                  final_old_amount(31 downto 0),final_old_count(15 downto 0));
                end if;
                do_write_old <= '1';
              end if;
              if req_add='1' then
                final_new_amount := resize(new_amount,33)+resize(unsigned(req_aqty),33);
                final_new_count := resize(new_count,33)+1;
                if final_new_amount(32)='1' or final_new_count>65535 then is_bad:=true; end if;
                target := new_slot;
                if target=C_NONE then
                  target := free_slot;
                  if target=C_NONE and req_remove='1' and final_old_amount=0 and old_slot/=C_NONE then
                    target:=old_slot;
                  end if;
                  if target=C_NONE then is_bad:=true; end if;
                  levels_delta := levels_delta+1;
                end if;
                if not is_bad then
                  add_slot <= target;
                  new_after <= mk('1',req_symbol,req_side,req_aprice,
                                  final_new_amount(31 downto 0),final_new_count(15 downto 0));
                  do_write_new <= '1';
                end if;
              end if;
            end if;
            if is_bad then
              bad_q <= '1'; reason_q <= x"2";
              done_q <= '1'; done_bad_q <= '1'; state <= S_POISON;
            else
              if levels_delta=1 then occ_q <= occ_q+1;
              elsif levels_delta=-1 then occ_q <= occ_q-1; end if;
              state <= S_WRITE_OLD;
            end if;
          when S_WRITE_OLD =>
            if do_write_old='1' then level_ram(old_slot) <= old_after; end if;
            state <= S_WRITE_NEW;
          when S_WRITE_NEW =>
            if do_write_new='1' then level_ram(add_slot) <= new_after; end if;
            state <= S_BBO_INIT;
          when S_BBO_INIT =>
            perf_selected_fast <= '0'; -- default: cache miss or best-level deletion
            -- quote_read_q is the last committed quote for this tag, read
            -- BEFORE this operation. BBO cache miss always falls back.
            if quote_read_q(130)='1' and
               quote_read_q(146 downto 131)=req_symbol then
              bid_hit <= quote_read_q(129);
              ask_hit <= quote_read_q(128);
              bid_p <= quote_read_q(127 downto 96);
              bid_q <= quote_read_q(95 downto 64);
              ask_p <= quote_read_q(63 downto 32);
              ask_q <= quote_read_q(31 downto 0);
              -- A fully removed best level may expose an arbitrary runner-up;
              -- only a complete scan can prove that new BBO without a sorted
              -- secondary index. All other touches have an exact fast path.
              if req_remove='1' and old_after(97)='0' and
                 ((req_side='0' and quote_read_q(129)='1' and
                   quote_read_q(127 downto 96)=req_rprice) or
                  (req_side='1' and quote_read_q(128)='1' and
                   quote_read_q(63 downto 32)=req_rprice)) then
                bid_hit <= '0'; ask_hit <= '0';
                bid_p <= (others=>'0'); ask_p <= (others=>'0');
                bid_q <= (others=>'0'); ask_q <= (others=>'0');
                scan_pos<=0; state<=S_BBO_READ;
              else
                perf_selected_fast <= '1';
                state<=S_BBO_FAST;
              end if;
            else
              bid_hit <= '0'; ask_hit <= '0';
              bid_p <= (others=>'0'); ask_p <= (others=>'0');
              bid_q <= (others=>'0'); ask_q <= (others=>'0');
              scan_pos <= 0; state <= S_BBO_READ;
            end if;
          when S_BBO_FAST =>
            -- Update only the touched side. A retained level updates its
            -- aggregate quantity; an improved/new level becomes the best.
            if req_side='0' then
              if req_remove='1' and old_after(97)='1' and
                 bid_hit='1' and bid_p=req_rprice then
                bid_q <= old_after(47 downto 16);
              end if;
              if req_add='1' then
                if bid_hit='0' or unsigned(req_aprice)>=unsigned(bid_p) then
                  bid_hit<='1'; bid_p<=req_aprice;
                  if req_remove='1' and req_aprice=req_rprice then
                    bid_q<=old_after(47 downto 16);
                  else
                    bid_q<=new_after(47 downto 16);
                  end if;
                end if;
              end if;
            else
              if req_remove='1' and old_after(97)='1' and
                 ask_hit='1' and ask_p=req_rprice then
                ask_q <= old_after(47 downto 16);
              end if;
              if req_add='1' then
                if ask_hit='0' or unsigned(req_aprice)<=unsigned(ask_p) then
                  ask_hit<='1'; ask_p<=req_aprice;
                  if req_remove='1' and req_aprice=req_rprice then
                    ask_q<=old_after(47 downto 16);
                  else
                    ask_q<=new_after(47 downto 16);
                  end if;
                end if;
              end if;
            end if;
            state<=S_PUBLISH;
          when S_BBO_READ =>
            read_q <= level_ram(scan_pos);
            state <= S_BBO_CHECK;
          when S_BBO_CHECK =>
            e := read_q;
            if e(97)='1' and e(96 downto 81)=req_symbol then
              if e(80)='0' then
                if bid_hit='0' or unsigned(e(79 downto 48))>unsigned(bid_p) then
                  bid_hit <= '1'; bid_p <= e(79 downto 48); bid_q <= e(47 downto 16);
                end if;
              else
                if ask_hit='0' or unsigned(e(79 downto 48))<unsigned(ask_p) then
                  ask_hit <= '1'; ask_p <= e(79 downto 48); ask_q <= e(47 downto 16);
                end if;
              end if;
            end if;
            if scan_pos=C_LEVELS-1 then state <= S_PUBLISH;
            else scan_pos <= scan_pos+1; state <= S_BBO_READ; end if;
          when S_PUBLISH =>
            -- Atomic single write to the per-stock quote cache, after any
            -- full scan or incremental fast-path computation completes.
            quote_ram(qindex(req_symbol)) <=
              req_symbol & '1' & bid_hit & ask_hit & bid_p & bid_q & ask_p & ask_q;
            published_sym <= req_symbol;
            published_bid_v <= bid_hit; published_ask_v <= ask_hit;
            published_bid_p <= bid_p; published_bid_q <= bid_q;
            published_ask_p <= ask_p; published_ask_q <= ask_q;
            seq_q <= seq_q+1;
            done_q <= '1'; pub_q <= '1'; state <= S_IDLE;
            perf_valid_q <= '1';
            perf_fast_q <= perf_selected_fast;
            perf_fallback_q <= not perf_selected_fast;
          when S_POISON => null;
        end case;
      end if;
    end if;
  end process;
end architecture;
