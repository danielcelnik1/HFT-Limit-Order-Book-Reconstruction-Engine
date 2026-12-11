-- SPDX-License-Identifier: MIT
-- Optional J10A lab generator: genuine Ethernet/IPv4/UDP/MoldUDP64/ITCH A,D.
-- Intended only for direct J10A-to-J10B RGMII PHY cable test, never live trading.
-- IPv4 header checksum is fixed for each length. UDP checksum zero is valid IPv4.
-- Frame bytes exclude preamble/FCS; the existing TEMAC emits the Ethernet FCS.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.hft_v042_rom_pkg.all;

entity hft_v042_mold_tx is
  generic(G_GAP_CYCLES : natural := 4096);
  port (
    clk, rst, enable : in std_logic;
    tready : in std_logic;
    tdata : out std_logic_vector(7 downto 0);
    tvalid, tlast, tuser : out std_logic;
    frames_sent, bytes_sent, next_seq_low : out std_logic_vector(31 downto 0)
  );
end entity;

architecture rtl of hft_v042_mold_tx is
  type t_state is (S_IDLE, S_TX, S_GAP);
  signal state : t_state := S_IDLE;
  signal pos : natural range 0 to C_ROM_ADD'length - 1 := 0;
  signal gap : natural range 0 to G_GAP_CYCLES := 0;
  signal seq_q : unsigned(63 downto 0) := to_unsigned(1, 64);
  signal frames_q, bytes_q : unsigned(31 downto 0) := (others => '0');
  signal tx_byte : std_logic_vector(7 downto 0);
  signal is_delete : std_logic;
  function get_byte(p : natural; del : std_logic; s : unsigned(63 downto 0))
    return std_logic_vector is
    variable id : unsigned(63 downto 0);
    variable shift_amt : natural;
    variable shifted : unsigned(63 downto 0);
  begin
    -- Consecutive A/D messages share the same 64-bit order ID.
    id := shift_right(s + 1, 1);
    if p >= 52 and p <= 59 then
      shift_amt := 8 * (59 - p);
      shifted := shift_right(s, shift_amt);
      return std_logic_vector(shifted(7 downto 0));
    elsif p >= 75 and p <= 82 then
      shift_amt := 8 * (82 - p);
      shifted := shift_right(id, shift_amt);
      return std_logic_vector(shifted(7 downto 0));
    elsif del = '1' then
      return C_ROM_DELETE(p);
    else
      return C_ROM_ADD(p);
    end if;
  end function;
begin
  is_delete <= seq_q(0) xor '1';
  -- ROM lookup is only valid during an active frame. After a 100-byte ADD,
  -- seq_q already selects the 83-byte DELETE while pos still equals 99
  -- during S_GAP. Do not access the shorter ROM outside S_TX.
  tx_byte <= get_byte(pos, is_delete, seq_q) when state = S_TX else x"00";
  tdata <= tx_byte;
  tvalid <= '1' when state = S_TX else '0';
  tlast <= '1' when state = S_TX and
    ((is_delete = '0' and pos = C_ROM_ADD'length-1) or
     (is_delete = '1' and pos = C_ROM_DELETE'length-1)) else '0';
  tuser <= '0';
  frames_sent <= std_logic_vector(frames_q);
  bytes_sent <= std_logic_vector(bytes_q);
  next_seq_low <= std_logic_vector(seq_q(31 downto 0));

  process(clk)
  begin
    if rising_edge(clk) then
      if rst = '1' then
        state <= S_IDLE; pos <= 0; gap <= 0;
        seq_q <= to_unsigned(1, 64);
        frames_q <= (others => '0'); bytes_q <= (others => '0');
      else
        case state is
          when S_IDLE =>
            if enable = '1' then pos <= 0; state <= S_TX; end if;
          when S_TX =>
            if tready = '1' then
              bytes_q <= bytes_q + 1;
              if (is_delete = '0' and pos = C_ROM_ADD'length-1) or
                 (is_delete = '1' and pos = C_ROM_DELETE'length-1) then
                frames_q <= frames_q + 1;
                seq_q <= seq_q + 1;
                gap <= 0;
                state <= S_GAP;
              else
                pos <= pos + 1;
              end if;
            end if;
          when S_GAP =>
            if gap >= G_GAP_CYCLES then
              state <= S_IDLE;
            else
              gap <= gap + 1;
            end if;
        end case;
      end if;
    end if;
  end process;
end architecture;
