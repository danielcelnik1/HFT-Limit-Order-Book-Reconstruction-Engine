-- SPDX-License-Identifier: MIT
-- Deterministic on-FPGA AAPL/MSFT/NVDA stimulus -> synchronous ticker mapper
-- -> real-format Ethernet/IP/UDP/MoldUDP64/ITCH A/D packets over J10A.
-- ITCH Add Order contains both the mapped stock-locate and ASCII ticker.
-- 12 interleaved adds followed by 12 interleaved deletes per scenario.
-- Ticker mapping is requested for EVERY event (including delete events).
-- One continuous MoldUDP64 session; unique order IDs across repetitions.
-- All AXI stream bytes remain stable during backpressure.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.hft_v042_rom_pkg.all;
entity hft_v048r2_compressed_tx is
  generic (G_INTERFRAME_GAP : natural := 16; G_GROUP_GAP : natural := 32768);
  port (
    clk, rst, enable, tready : in std_logic;
    -- VIO value exported from 25 MHz domain; codes A0..A9 select group gap.
    rate_control_async : in std_logic_vector(7 downto 0);
    tdata : out std_logic_vector(7 downto 0);
    tvalid, tlast, tuser : out std_logic;
    frames_sent, bytes_sent, next_seq_low : out std_logic_vector(31 downto 0);
    event_index : out std_logic_vector(4 downto 0);
    map_requests : out std_logic_vector(31 downto 0);
    map_last_ticker : out std_logic_vector(63 downto 0);
    map_last_locate : out std_logic_vector(15 downto 0);
    map_hit, map_error : out std_logic
  );
end entity;
architecture rtl of hft_v048r2_compressed_tx is
  type t_state is (S_IDLE, S_RECIPE_READ, S_LOOKUP_REQ, S_LOOKUP_WAIT, S_TX, S_GAP, S_POISON);
  signal state : t_state := S_IDLE;
  signal idx : natural range 0 to 23 := 0;
  signal recipe_addr : natural range 0 to 1535 := 0;
  signal recipe : std_logic_vector(15 downto 0);
  signal recipe_rd : std_logic;
  signal recipe_group : natural range 0 to 63 := 0;
  signal recipe_slot : natural range 0 to 3 := 0;
  signal recipe_sym : natural range 0 to 2 := 0;
  signal pos : natural range 0 to C_ROM_ADD'length-1 := 0;
  signal gap : natural range 0 to G_GROUP_GAP := 0;
  signal gap_limit : natural range 0 to G_GROUP_GAP := G_INTERFRAME_GAP;
  signal rate_meta, rate_sync : std_logic_vector(7 downto 0) := (others=>'0');
  signal rate_prev, rate_active : std_logic_vector(7 downto 0) := (others=>'0');
  signal stable_count : natural range 0 to 7 := 0;
  attribute ASYNC_REG : string;
  attribute ASYNC_REG of rate_meta, rate_sync : signal is "TRUE";
  attribute SHREG_EXTRACT : string;
  attribute SHREG_EXTRACT of rate_meta, rate_sync : signal is "NO";
  -- The last stage is sampled only after >=8 identical TX-clock cycles.
  -- Fallback for all other values is the original 32768-cycle group gap.
  function selected_group_gap(rate : std_logic_vector(7 downto 0)) return natural is
  begin
    case rate is
      when x"A1" => return 24576;
      when x"A2" => return 16384;
      when x"A3" => return 12288;
      when x"A4" => return 8192;
      when x"A5" => return 6144;
      when x"A6" => return 4096;
      when x"A7" => return 3072;
      when x"A8" => return 2048;
      when x"A9" => return 1024;
      when others => return G_GROUP_GAP;
    end case;
  end function;
  signal seq_q : unsigned(63 downto 0) := to_unsigned(1,64);
  signal order_base_q : unsigned(63 downto 0) := (others=>'0');
  signal frames_q, bytes_q, requests_q : unsigned(31 downto 0) := (others=>'0');
  signal map_req, map_rsp, map_rsp_hit : std_logic;
  signal ticker_now, ticker_q : std_logic_vector(63 downto 0);
  signal located, locate_q : std_logic_vector(15 downto 0);
  signal mapped_hit, map_bad_q : std_logic := '0';
  -- Predecode once in S_LOOKUP_WAIT. No 64-bit order-ID addition or
  -- variable price/quantity computation remains on the per-byte TX path.
  signal order_id_q : unsigned(63 downto 0) := (others=>'0');
  signal price_q, qty_q : unsigned(31 downto 0) := (others=>'0');
  signal side_q : std_logic_vector(7 downto 0) := x"42";

  function symbol_index(e : natural) return natural is
  begin
    if e<12 then return e mod 3;
    else return (e-12) mod 3; end if;
  end function;
  function order_slot(e : natural) return natural is
  begin
    if e<12 then return e/3;
    else return 3-((e-12)/3); end if;
  end function;
  function ticker_of(s : natural) return std_logic_vector is
  begin
    case s is
      when 0 => return x"4141504C20202020"; -- AAPL
      when 1 => return x"4D53465420202020"; -- MSFT
      when others => return x"4E56444120202020"; -- NVDA
    end case;
  end function;
  function base_price(s : natural) return natural is
  begin
    case s is
      when 0 => return 1925000; -- Synthetic AAPL fixture, not market quote
      when 1 => return 3502000; -- Synthetic MSFT fixture
      when others => return 1251000; -- Synthetic NVDA fixture
    end case;
  end function;
  function price_for(s, slot : natural) return unsigned is
    variable extra : natural;
  begin
    case slot is
      when 0 => extra:=0;
      when 1 => extra:=1000;
      when 2 => extra:=500;
      when others => extra:=800;
    end case;
    return to_unsigned(base_price(s)+extra,32);
  end function;
  function qty_for(s, slot : natural) return unsigned is
    variable q : natural;
  begin
    case slot is
      when 0 => q:=100;
      when 1 => q:=150;
      when 2 => q:=200;
      when others => q:=75;
    end case;
    return to_unsigned(q+10*s,32);
  end function;
  function packet_byte(p,e : natural; seq, oid : unsigned(63 downto 0);
                       locate : std_logic_vector(15 downto 0);
                       ticker : std_logic_vector(63 downto 0);
                       price, qty : unsigned(31 downto 0);
                       side : std_logic_vector(7 downto 0))
                       return std_logic_vector is
    variable value64 : unsigned(63 downto 0);
    variable value32 : unsigned(31 downto 0);
  begin
    if p>=52 and p<=59 then
      value64:=shift_right(seq,8*(59-p));
      return std_logic_vector(value64(7 downto 0));
    elsif p=65 then
      return locate(15 downto 8);
    elsif p=66 then
      return locate(7 downto 0);
    elsif p>=75 and p<=82 then
      value64:=shift_right(oid,8*(82-p));
      return std_logic_vector(value64(7 downto 0));
    elsif e<12 then
      if p=83 then
        return side;
      elsif p>=84 and p<=87 then
        value32:=shift_right(qty,8*(87-p));
        return std_logic_vector(value32(7 downto 0));
      elsif p>=88 and p<=95 then
        value64:=shift_right(unsigned(ticker),8*(95-p));
        return std_logic_vector(value64(7 downto 0));
      elsif p>=96 and p<=99 then
        value32:=shift_right(price,8*(99-p));
        return std_logic_vector(value32(7 downto 0));
      else return C_ROM_ADD(p);
      end if;
    else return C_ROM_DELETE(p);
    end if;
  end function;
begin
  assert G_GROUP_GAP>=32768 report "Expected original 32768-cycle safe group gap" severity failure;
  assert G_GROUP_GAP>=G_INTERFRAME_GAP
    report "Group gap shorter than interframe gap" severity failure;
  assert C_ROM_ADD'length=100 and C_ROM_DELETE'length=83
    report "Unexpected base ROM lengths" severity failure;
  recipe_rd <= '1' when state=S_RECIPE_READ else '0';
  u_recipe : entity work.hft_v047_recipe_rom
    port map(clk=>clk,read_en=>recipe_rd,
      addr=>std_logic_vector(to_unsigned(recipe_addr,11)),recipe=>recipe);
  ticker_now <= ticker_of(to_integer(unsigned(recipe(1 downto 0))));
  map_req <= '1' when state=S_LOOKUP_REQ else '0';
  u_mapper : entity work.hft_v045_ticker_to_locate
    port map(clk=>clk,rst=>rst,request_valid=>map_req,
      ticker_ascii8=>ticker_now,response_valid=>map_rsp,
      response_hit=>map_rsp_hit,stock_locate=>located);
  tdata <= packet_byte(pos,idx,seq_q,order_id_q,locate_q,ticker_q,price_q,qty_q,side_q);
  tvalid <= '1' when state=S_TX else '0';
  tlast <= '1' when state=S_TX and
    ((idx<12 and pos=C_ROM_ADD'length-1) or
     (idx>=12 and pos=C_ROM_DELETE'length-1)) else '0';
  tuser <= '0';
  frames_sent <= std_logic_vector(frames_q);
  bytes_sent <= std_logic_vector(bytes_q);
  next_seq_low <= std_logic_vector(seq_q(31 downto 0));
  event_index <= std_logic_vector(to_unsigned(idx,5));
  map_requests <= std_logic_vector(requests_q);
  map_last_ticker <= ticker_q;
  map_last_locate <= locate_q;
  map_hit <= mapped_hit;
  map_error <= map_bad_q;
  -- Synchronize and qualify existing VIO data. Updating the VALUE alone
  -- does NOT toggle the PHY diagnostic dispatch strobe.
  process(clk)
  begin
    if rising_edge(clk) then
      if rst='1' then
        rate_meta <= (others=>'0'); rate_sync <= (others=>'0');
        rate_prev <= (others=>'0'); rate_active <= (others=>'0');
        stable_count <= 0;
      else
        rate_meta <= rate_control_async;
        rate_sync <= rate_meta;
        if rate_sync /= rate_prev then
          rate_prev <= rate_sync; stable_count <= 0;
        elsif stable_count < 7 then
          stable_count <= stable_count + 1;
        else
          rate_active <= rate_sync;
        end if;
      end if;
    end if;
  end process;
  process(clk)
  begin
    if rising_edge(clk) then
      if rst='1' then
        state<=S_IDLE;idx<=0;recipe_addr<=0;
        recipe_group<=0;recipe_slot<=0;recipe_sym<=0;pos<=0;gap<=0;
        gap_limit<=G_INTERFRAME_GAP;seq_q<=to_unsigned(1,64);
        order_base_q<=(others=>'0');
        frames_q<=(others=>'0');bytes_q<=(others=>'0');requests_q<=(others=>'0');
        ticker_q<=(others=>'0');locate_q<=(others=>'0');
        order_id_q<=(others=>'0');price_q<=(others=>'0');qty_q<=(others=>'0');
        side_q<=x"42";
        mapped_hit<='0';map_bad_q<='0';
      else
        case state is
          when S_IDLE =>
            if enable='1' then state<=S_RECIPE_READ; end if;
          when S_RECIPE_READ =>
            state<=S_LOOKUP_REQ;
          when S_LOOKUP_REQ =>
            if unsigned(recipe(1 downto 0))>2 or
               (recipe(4)='1' and idx<12) or
               (recipe(4)='0' and idx>=12) then
              map_bad_q<='1';state<=S_POISON;
            else
              requests_q<=requests_q+1;
              mapped_hit<='0';
              state<=S_LOOKUP_WAIT;
            end if;
          when S_LOOKUP_WAIT =>
            if map_rsp='1' then
              if map_rsp_hit='0' or located=x"0000" then
                map_bad_q<='1';state<=S_POISON;
              else
                locate_q<=located;ticker_q<=ticker_now;
                -- All arithmetic is in setup, never the per-byte TX path.
                recipe_sym<=to_integer(unsigned(recipe(1 downto 0)));
                recipe_slot<=to_integer(unsigned(recipe(3 downto 2)));
                recipe_group<=to_integer(unsigned(recipe(10 downto 5)));
                order_id_q<=order_base_q +
                  to_unsigned(to_integer(unsigned(recipe(3 downto 2)))*3+
                    to_integer(unsigned(recipe(1 downto 0)))+1,64);
                price_q<=price_for(to_integer(unsigned(recipe(1 downto 0))),
                    to_integer(unsigned(recipe(3 downto 2)))) +
                    to_unsigned(to_integer(unsigned(recipe(10 downto 5)))*10,32);
                qty_q<=qty_for(to_integer(unsigned(recipe(1 downto 0))),
                    to_integer(unsigned(recipe(3 downto 2)))) +
                    resize(unsigned(recipe(10 downto 5)),32);
                if recipe(3 downto 2)="00" or recipe(3 downto 2)="10" then side_q<=x"42";
                else side_q<=x"53"; end if;
                mapped_hit<='1';pos<=0;state<=S_TX;
              end if;
            end if;
          when S_TX =>
            if tready='1' then
              bytes_q<=bytes_q+1;
              if (idx<12 and pos=C_ROM_ADD'length-1) or
                 (idx>=12 and pos=C_ROM_DELETE'length-1) then
                frames_q<=frames_q+1;seq_q<=seq_q+1;
                pos<=0;
                if idx=23 then idx<=0; order_base_q<=order_base_q+12;
                else idx<=idx+1; end if;
                if recipe_addr=1535 then recipe_addr<=0;
                else recipe_addr<=recipe_addr+1; end if;
                if idx mod 4=3 then gap_limit<=selected_group_gap(rate_active);
                else gap_limit<=G_INTERFRAME_GAP; end if;
                gap<=0;state<=S_GAP;
              else pos<=pos+1;
              end if;
            end if;
          when S_GAP =>
            if gap>=gap_limit then state<=S_IDLE;
            else gap<=gap+1; end if;
          when S_POISON => null;
        end case;
      end if;
    end if;
  end process;
end architecture;
