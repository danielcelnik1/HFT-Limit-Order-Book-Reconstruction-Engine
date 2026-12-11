-- SPDX-License-Identifier: MIT
-- V049A2B: one shared complete-frame BRAM. No byte replay, no second parser RAM.
-- Single RX clock, dual-port synchronous RAM, explicit claim/release, fail closed.
-- Frame bytes persist until the ITCH/book engine finishes ALL messages in frame.
-- No RAM reset or variable-address asynchronous read mux; small local control.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
entity hft_v049a2b_frame_store is
  generic (
    G_FRAME_BYTES : positive := 1536;
    G_SLOT_BITS : positive := 3
  );
  port (
    clk,rst : in std_logic;
    rx_data : in std_logic_vector(7 downto 0);
    rx_valid,rx_last,rx_user : in std_logic;
    claim,release_slot : in std_logic;
    frame_available : out std_logic;
    frame_length : out std_logic_vector(12 downto 0);
    rd_en : in std_logic;
    rd_pos : in std_logic_vector(12 downto 0);
    rd_data : out std_logic_vector(7 downto 0);
    fatal : out std_logic;
    fatal_reason : out std_logic_vector(3 downto 0);
    frames_in,frames_out : out std_logic_vector(31 downto 0);
    occupancy,high_watermark : out std_logic_vector(7 downto 0)
  );
end entity;
architecture rtl of hft_v049a2b_frame_store is
  function ceil_pow2(n : positive) return positive is
    variable p : positive := 1;
  begin
    while p<n loop p:=p*2; end loop;
    return p;
  end function;
  constant C_SLOTS : natural := 2**G_SLOT_BITS;
  constant C_STRIDE : natural := ceil_pow2(G_FRAME_BYTES);
  constant C_BYTES : natural := C_SLOTS*C_STRIDE;
  type t_ram is array(0 to C_BYTES-1) of std_logic_vector(7 downto 0);
  signal frame_mem : t_ram;
  attribute ram_style : string;
  attribute ram_style of frame_mem : signal is "block";
  type t_lengths is array(0 to C_SLOTS-1) of natural range 0 to G_FRAME_BYTES;
  signal lengths : t_lengths := (others=>0);
  signal wslot,rslot : natural range 0 to C_SLOTS-1 := 0;
  signal wpos : natural range 0 to G_FRAME_BYTES-1 := 0;
  signal in_frame,reader_active : std_logic := '0';
  signal busy_slots,complete_slots : natural range 0 to C_SLOTS := 0;
  signal max_busy : natural range 0 to C_SLOTS := 0;
  signal wr_addr,rd_addr : natural range 0 to C_BYTES-1;
  signal wr_en : std_logic;
  signal data_q : std_logic_vector(7 downto 0) := (others=>'0');
  signal poison : std_logic := '0';
  signal poison_reason : std_logic_vector(3 downto 0) := (others=>'0');
  signal received_q,sent_q : unsigned(31 downto 0) := (others=>'0');
begin
  assert G_FRAME_BYTES>=64 and G_FRAME_BYTES<=4096 severity failure;
  assert G_SLOT_BITS>=1 and G_SLOT_BITS<=5 severity failure;
  -- The frame-store depth is a power-of-two per slot, so constant stride
  -- multiplication reduces to wiring rather than multiplier arithmetic.
  wr_addr <= wslot*C_STRIDE + wpos;
  rd_addr <= rslot*C_STRIDE + to_integer(unsigned(rd_pos))
    when unsigned(rd_pos)<to_unsigned(G_FRAME_BYTES,13) else rslot*C_STRIDE;
  wr_en <= '1' when rst='0' and poison='0' and rx_valid='1' and rx_user='0'
    and ((in_frame='1' and wpos<G_FRAME_BYTES) or
         (in_frame='0' and (busy_slots<C_SLOTS or release_slot='1')))
    else '0';
  -- Real registered BRAM read/write port, not an asynchronous 8*1536 mux.
  ram_ports:process(clk)
  begin
    if rising_edge(clk) then
      if wr_en='1' then frame_mem(wr_addr)<=rx_data; end if;
      if rd_en='1' and reader_active='1' and
         unsigned(rd_pos)<to_unsigned(G_FRAME_BYTES,13) then
        data_q<=frame_mem(rd_addr);
      end if;
    end if;
  end process;
  rd_data<=data_q;
  fatal<=poison;fatal_reason<=poison_reason;
  frames_in<=std_logic_vector(received_q);
  frames_out<=std_logic_vector(sent_q);
  occupancy<=std_logic_vector(to_unsigned(busy_slots,8));
  high_watermark<=std_logic_vector(to_unsigned(max_busy,8));
  frame_available<='1' when complete_slots/=0 and reader_active='0'
    and poison='0' else '0';
  frame_length<=std_logic_vector(to_unsigned(lengths(rslot),13));

  process(clk)
    variable reserve,release_one,enqueue,claim_one : natural range 0 to 1;
    variable next_busy,next_complete : natural range 0 to C_SLOTS+1;
    variable bad : boolean;
    variable why : std_logic_vector(3 downto 0);
  begin
    if rising_edge(clk) then
      if rst='1' then
        wslot<=0;rslot<=0;wpos<=0;in_frame<='0';reader_active<='0';
        busy_slots<=0;complete_slots<=0;max_busy<=0;
        poison<='0';poison_reason<=(others=>'0');
        received_q<=(others=>'0');sent_q<=(others=>'0');
      elsif poison='0' then
        reserve:=0;release_one:=0;enqueue:=0;claim_one:=0;
        bad:=false;why:=(others=>'0');
        if claim='1' and release_slot='1' then
          bad:=true;why:=x"4";
        elsif claim='1' then
          if reader_active='1' or complete_slots=0 then
            bad:=true;why:=x"4";
          else
            reader_active<='1';claim_one:=1;
          end if;
        elsif release_slot='1' then
          if reader_active='0' then
            bad:=true;why:=x"4";
          else
            reader_active<='0';release_one:=1;
            if rslot=C_SLOTS-1 then rslot<=0; else rslot<=rslot+1; end if;
            sent_q<=sent_q+1;
          end if;
        end if;
        if rx_valid='1' then
          if rx_user='1' then bad:=true;why:=x"3"; end if;
          if in_frame='0' then
            if busy_slots=C_SLOTS and release_one=0 then
              bad:=true;why:=x"1";
            else
              reserve:=1;
              if rx_last='1' then
                lengths(wslot)<=1;enqueue:=1;received_q<=received_q+1;
                if wslot=C_SLOTS-1 then wslot<=0; else wslot<=wslot+1; end if;
              else
                in_frame<='1';wpos<=1;
              end if;
            end if;
          else
            if rx_last='1' then
              lengths(wslot)<=wpos+1;enqueue:=1;received_q<=received_q+1;
              in_frame<='0';wpos<=0;
              if wslot=C_SLOTS-1 then wslot<=0; else wslot<=wslot+1; end if;
            elsif wpos=G_FRAME_BYTES-1 then
              bad:=true;why:=x"2";
            else
              wpos<=wpos+1;
            end if;
          end if;
        end if;
        next_busy:=busy_slots+reserve-release_one;
        next_complete:=complete_slots+enqueue-claim_one;
        if next_busy>C_SLOTS or next_complete>C_SLOTS then
          bad:=true;why:=x"1";
        else
          busy_slots<=next_busy;
          complete_slots<=next_complete;
          if next_busy>max_busy then max_busy<=next_busy; end if;
        end if;
        if bad then
          poison<='1';poison_reason<=why;in_frame<='0';
        end if;
      end if;
    end if;
  end process;
end architecture;
