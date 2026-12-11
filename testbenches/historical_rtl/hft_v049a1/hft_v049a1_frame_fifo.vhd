-- SPDX-License-Identifier: MIT
-- Bounded complete-frame MAC-AXIS FIFO in one RX clock domain, VHDL-2008.
-- No TEMAC TREADY exists: overflow and bad MAC frame poison the feed CLOSED.
-- Producer accepts one byte/clock; consumer uses synchronous BRAM read
-- plus registered lookahead to output one replay byte per clock.
-- No silent partial-frame dropping, no changes to overflow semantics.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
entity hft_v049a1_frame_fifo is
  generic (
    G_FRAME_BYTES : positive := 1536;
    G_SLOT_BITS   : positive := 3
  );
  port (
    clk, rst : in std_logic;
    rx_data : in std_logic_vector(7 downto 0);
    rx_valid, rx_last, rx_user : in std_logic;
    parser_ready : in std_logic;
    out_data : out std_logic_vector(7 downto 0);
    out_valid, out_last, out_user : out std_logic;
    fatal : out std_logic;
    fatal_reason : out std_logic_vector(3 downto 0);
    frames_in, frames_out : out std_logic_vector(31 downto 0);
    occupancy, high_watermark : out std_logic_vector(7 downto 0)
  );
end entity;
architecture rtl of hft_v049a1_frame_fifo is
  constant C_SLOTS : natural := 2**G_SLOT_BITS;
  -- Use power-of-two slot strides to remove the multiply-by-1536 address
  -- decoder from the RAM port and expose a canonical simple dual-port BRAM.
  function ceil_pow2(n : positive) return positive is
    variable p : positive := 1;
  begin
    while p < n loop p := p * 2; end loop;
    return p;
  end function;
  constant C_STRIDE : positive := ceil_pow2(G_FRAME_BYTES);
  constant C_BYTES : natural := C_SLOTS * C_STRIDE;
  type t_mem is array(0 to C_BYTES-1) of std_logic_vector(7 downto 0);
  signal frame_mem : t_mem;
  attribute ram_style : string;
  attribute ram_style of frame_mem : signal is "block";
  type t_lengths is array(0 to C_SLOTS-1) of natural range 0 to G_FRAME_BYTES;
  signal lengths : t_lengths := (others => 0);
  type t_play is (P_IDLE, P_PRIME, P_SEND);
  signal play : t_play := P_IDLE;
  signal in_frame : std_logic := '0';
  signal wslot, rslot : natural range 0 to C_SLOTS-1 := 0;
  signal wpos : natural range 0 to G_FRAME_BYTES-1 := 0;
  signal rpos : natural range 0 to G_FRAME_BYTES-1 := 0;
  signal rlen : natural range 0 to G_FRAME_BYTES := 0;
  signal busy_slots : natural range 0 to C_SLOTS := 0;
  signal complete_slots : natural range 0 to C_SLOTS := 0;
  signal rd_q : std_logic_vector(7 downto 0) := (others=>'0');
  signal ram_wr_en : std_logic;
  signal ram_wr_addr, ram_rd_addr : natural range 0 to C_BYTES-1;
  signal ram_wr_pos : natural range 0 to G_FRAME_BYTES-1;
  signal ram_last_release : std_logic;
  signal poison : std_logic := '0';
  signal poison_reason : std_logic_vector(3 downto 0) := (others=>'0');
  signal max_busy : natural range 0 to C_SLOTS := 0;
  signal sent_q, received_q : unsigned(31 downto 0) := (others=>'0');
begin
  assert G_FRAME_BYTES >= 64 and G_FRAME_BYTES <= 4096 severity failure;
  assert G_SLOT_BITS >= 1 and G_SLOT_BITS <= 5 severity failure;
  fatal <= poison;
  fatal_reason <= poison_reason;
  frames_in <= std_logic_vector(received_q);
  frames_out <= std_logic_vector(sent_q);
  occupancy <= std_logic_vector(to_unsigned(busy_slots, 8));
  high_watermark <= std_logic_vector(to_unsigned(max_busy, 8));
  -- A full slot may be reused on the same edge its last byte is replayed.
  ram_last_release <= '1' when play=P_SEND and rlen/=0 and rpos+1=rlen else '0';
  ram_wr_pos <= 0 when in_frame='0' else wpos;
  ram_wr_addr <= wslot*C_STRIDE + ram_wr_pos;
  -- On P_PRIME, BRAM captures the first byte. On each P_SEND edge, it
  -- captures the NEXT byte while the parser consumes the CURRENT rd_q.
  -- This preserves a single registered BRAM read port (no async mux).
  ram_rd_addr <= rslot*C_STRIDE + rpos + 1
    when play=P_SEND and rpos+1<rlen else rslot*C_STRIDE + rpos;
  ram_wr_en <= '1' when rst='0' and poison='0' and rx_valid='1'
    and rx_user='0' and
    ((in_frame='1' and wpos<G_FRAME_BYTES) or
     (in_frame='0' and (busy_slots<C_SLOTS or ram_last_release='1')))
    else '0';

  -- Simple dual-port clocked RAM, single write and single read port, same
  -- clock, no reset on RAM array or read output. This is the UG901 BRAM
  -- inference template. Read data is consumed by P_SEND on the next cycle.
  ram_ports : process(clk)
  begin
    if rising_edge(clk) then
      if ram_wr_en='1' then frame_mem(ram_wr_addr) <= rx_data; end if;
      if play=P_PRIME or (play=P_SEND and rpos+1<rlen) then
        rd_q <= frame_mem(ram_rd_addr);
      end if;
    end if;
  end process;
  out_data <= rd_q;
  out_valid <= '1' when play=P_SEND and poison='0' else '0';
  out_last <= '1' when play=P_SEND and rlen/=0 and rpos+1=rlen else '0';
  out_user <= '0'; -- MAC error is poison, never replay as a valid frame.

  process(clk)
    variable reserve, release_slot, enqueue, dequeue : natural range 0 to 1;
    variable next_busy, next_complete : natural range 0 to C_SLOTS+1;
    variable bad : boolean;
    variable why : std_logic_vector(3 downto 0);
  begin
    if rising_edge(clk) then
      if rst='1' then
        in_frame <= '0'; wslot <= 0; rslot <= 0;
        wpos <= 0; rpos <= 0; rlen <= 0;
        play <= P_IDLE; busy_slots <= 0; complete_slots <= 0;
        poison <= '0'; poison_reason <= (others=>'0');
        max_busy <= 0; sent_q <= (others=>'0'); received_q <= (others=>'0');
      elsif poison='0' then
        reserve:=0; release_slot:=0; enqueue:=0; dequeue:=0;
        bad:=false; why:=(others=>'0');
        -- Consume one complete frame ONLY when parser is idle.
        case play is
          when P_IDLE =>
            if complete_slots>0 and parser_ready='1' then
              rpos <= 0; rlen <= lengths(rslot);
              if lengths(rslot)=0 then bad:=true; why:=x"4";
              else dequeue:=1; play <= P_PRIME; end if;
            end if;
          when P_PRIME =>
            -- First BRAM read completes on this rising edge.
            play <= P_SEND;
          when P_SEND =>
            if rpos=rlen-1 then
              play <= P_IDLE; release_slot:=1;
              if rslot=C_SLOTS-1 then rslot<=0; else rslot<=rslot+1; end if;
              sent_q <= sent_q+1;
            else
              rpos <= rpos+1; -- remain in P_SEND for continuous 1B/clk replay
            end if;
        end case;
        -- Independent producer; BRAM has one write and one registered read.
        if rx_valid='1' then
          if rx_user='1' then bad:=true; why:=x"3"; end if;
          if in_frame='0' then
            if busy_slots=C_SLOTS and release_slot=0 then
              bad:=true; why:=x"1";
            else
              reserve:=1;
              if rx_last='1' then
                lengths(wslot) <= 1;
                enqueue:=1; received_q <= received_q+1;
                if wslot=C_SLOTS-1 then wslot<=0; else wslot<=wslot+1; end if;
              else
                in_frame<='1'; wpos<=1;
              end if;
            end if;
          else
            if wpos>=G_FRAME_BYTES then
              bad:=true; why:=x"2";
            else
              if rx_last='1' then
                lengths(wslot) <= wpos+1;
                enqueue:=1; received_q <= received_q+1;
                in_frame<='0'; wpos<=0;
                if wslot=C_SLOTS-1 then wslot<=0; else wslot<=wslot+1; end if;
              elsif wpos=G_FRAME_BYTES-1 then
                -- Next received byte cannot be held: use saturated pos
                -- and flag overflow on the following byte.
                wpos<=G_FRAME_BYTES-1;
                bad:=true; why:=x"2";
              else
                wpos<=wpos+1;
              end if;
            end if;
          end if;
        end if;
        next_busy := busy_slots+reserve-release_slot;
        next_complete := complete_slots+enqueue-dequeue;
        if next_busy>C_SLOTS or next_complete>C_SLOTS then
          bad:=true; why:=x"1";
        else
          busy_slots <= next_busy;
          complete_slots <= next_complete;
          if next_busy>max_busy then max_busy<=next_busy; end if;
        end if;
        if bad then
          poison <= '1'; poison_reason <= why;
          play <= P_IDLE; in_frame <= '0';
        end if;
      end if;
    end if;
  end process;
end architecture;
