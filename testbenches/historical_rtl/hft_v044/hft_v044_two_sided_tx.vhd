-- SPDX-License-Identifier: MIT
-- Controlled, cyclic two-sided MoldUDP64/ITCH A/D ROM source.
-- Emits B,S,B,S then D,D,D,D (reverse order); 4-frame bursts with
-- long between-group recovery. Exact IPv4/UDP length and checksums are
-- inherited from the unchanged verified v0.4.2 ADD/DELETE ROM constants.
-- Frames are fixed-length (100 ADD, 83 DELETE); only session-external
-- Mold sequence, ITCH order ID, A side/quantity/price are overridden.
-- One continuous Mold session, exactly one message per packet.
-- VHDL-2008, TX MAC clock domain only.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.hft_v042_rom_pkg.all;

entity hft_v044_two_sided_tx is
  generic (
    G_INTERFRAME_GAP : natural := 16;
    G_GROUP_GAP : natural := 32768
  );
  port (
    clk, rst, enable, tready : in std_logic;
    tdata : out std_logic_vector(7 downto 0);
    tvalid, tlast, tuser : out std_logic;
    frames_sent, bytes_sent, next_seq_low : out std_logic_vector(31 downto 0);
    event_index : out std_logic_vector(2 downto 0)
  );
end entity;

architecture rtl of hft_v044_two_sided_tx is
  type t_state is (S_IDLE, S_TX, S_GAP);
  signal state : t_state := S_IDLE;
  signal idx : natural range 0 to 7 := 0;
  signal pos : natural range 0 to C_ROM_ADD'length-1 := 0;
  signal gap : natural range 0 to G_GROUP_GAP := 0;
  signal gap_limit : natural range 0 to G_GROUP_GAP := G_INTERFRAME_GAP;
  signal seq_q : unsigned(63 downto 0) := to_unsigned(1, 64);
  signal frames_q, bytes_q : unsigned(31 downto 0) := (others=>'0');

  function get_qty(i : natural) return unsigned is
  begin
    case i is
      when 0 => return to_unsigned(100,32);
      when 1 => return to_unsigned(150,32);
      when 2 => return to_unsigned(200,32);
      when others => return to_unsigned(75,32);
    end case;
  end function;
  function get_price(i : natural) return unsigned is
  begin
    case i is
      when 0 => return to_unsigned(1925000,32);
      when 1 => return to_unsigned(1926000,32);
      when 2 => return to_unsigned(1925500,32);
      when others => return to_unsigned(1925800,32);
    end case;
  end function;
  function packet_byte(p : natural; i : natural; s : unsigned(63 downto 0))
    return std_logic_vector is
    variable group_number : unsigned(63 downto 0);
    variable order_id : unsigned(63 downto 0);
    variable order_slot : natural range 0 to 3;
    variable value64 : unsigned(63 downto 0);
    variable value32 : unsigned(31 downto 0);
    variable byte_shift : natural;
  begin
    group_number := shift_right(s - to_unsigned(1,64), 3);
    if i < 4 then order_slot := i; else order_slot := 7-i; end if;
    order_id := shift_left(group_number, 2) + to_unsigned(order_slot+1,64);
    if p >= 52 and p <= 59 then
      byte_shift := 8 * (59-p);
      value64 := shift_right(s, byte_shift);
      return std_logic_vector(value64(7 downto 0));
    elsif p >= 75 and p <= 82 then
      byte_shift := 8 * (82-p);
      value64 := shift_right(order_id,byte_shift);
      return std_logic_vector(value64(7 downto 0));
    elsif i < 4 then
      if p=83 then
        if i=0 or i=2 then return x"42"; else return x"53"; end if;
      elsif p>=84 and p<=87 then
        value32 := shift_right(get_qty(i),8*(87-p));
        return std_logic_vector(value32(7 downto 0));
      elsif p>=96 and p<=99 then
        value32 := shift_right(get_price(i),8*(99-p));
        return std_logic_vector(value32(7 downto 0));
      else
        return C_ROM_ADD(p);
      end if;
    else
      return C_ROM_DELETE(p);
    end if;
  end function;
begin
  assert G_GROUP_GAP >= G_INTERFRAME_GAP
    report "Group gap shorter than interframe gap" severity failure;
  assert C_ROM_ADD'length=100 and C_ROM_DELETE'length=83
    report "Unexpected v042 ROM packet lengths" severity failure;

  tdata <= packet_byte(pos,idx,seq_q);
  tvalid <= '1' when state=S_TX else '0';
  tlast <= '1' when state=S_TX and
    ((idx<4 and pos=C_ROM_ADD'length-1) or
     (idx>=4 and pos=C_ROM_DELETE'length-1)) else '0';
  tuser <= '0';
  frames_sent <= std_logic_vector(frames_q);
  bytes_sent <= std_logic_vector(bytes_q);
  next_seq_low <= std_logic_vector(seq_q(31 downto 0));
  event_index <= std_logic_vector(to_unsigned(idx,3));

  process(clk)
  begin
    if rising_edge(clk) then
      if rst='1' then
        state<=S_IDLE; idx<=0; pos<=0; gap<=0;
        gap_limit<=G_INTERFRAME_GAP;
        seq_q<=to_unsigned(1,64);
        frames_q<=(others=>'0'); bytes_q<=(others=>'0');
      else
        case state is
          when S_IDLE =>
            if enable='1' then pos<=0; state<=S_TX; end if;
          when S_TX =>
            if tready='1' then
              bytes_q <= bytes_q+1;
              if (idx<4 and pos=C_ROM_ADD'length-1) or
                 (idx>=4 and pos=C_ROM_DELETE'length-1) then
                frames_q <= frames_q+1;
                seq_q <= seq_q+1;
                pos <= 0;
                if idx=7 then idx<=0; else idx<=idx+1; end if;
                if idx=3 or idx=7 then
                  gap_limit<=G_GROUP_GAP;
                else
                  gap_limit<=G_INTERFRAME_GAP;
                end if;
                gap<=0; state<=S_GAP;
              else
                pos<=pos+1;
              end if;
            end if;
          when S_GAP =>
            if gap>=gap_limit then state<=S_IDLE;
            else gap<=gap+1; end if;
        end case;
      end if;
    end if;
  end process;
end architecture;
