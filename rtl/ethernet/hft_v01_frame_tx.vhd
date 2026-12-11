-- SPDX-License-Identifier: MIT
-- Eight-bit AMD TEMAC TX AXI4-Stream client. Stable data throughout !TREADY.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.hft_v01_pkg.all;

entity hft_v01_frame_tx is
  generic (G_GAP_CYCLES : natural := 1024);
  port (
    clk, rst, enable, tready : in std_logic;
    tdata : out std_logic_vector(7 downto 0);
    tvalid, tlast, tuser : out std_logic;
    sent_frames, next_seq : out std_logic_vector(31 downto 0)
  );
end entity;

architecture rtl of hft_v01_frame_tx is
  type t_state is (IDLE, SEND_FRAME, GAP);
  signal state : t_state := IDLE;
  signal byte_index : natural range 0 to C_FRAME_BYTES-1 := 0;
  signal sequence_r : unsigned(31 downto 0) := (others => '0');
  signal gap_left : natural range 0 to G_GAP_CYCLES := 0;
  signal frame_count : unsigned(31 downto 0) := (others => '0');
begin
  tvalid <= '1' when state = SEND_FRAME else '0';
  tlast <= '1' when state = SEND_FRAME and byte_index = C_FRAME_BYTES-1 else '0';
  tuser <= '0';
  tdata <= frame_byte(byte_index, sequence_r);
  sent_frames <= std_logic_vector(frame_count);
  next_seq <= std_logic_vector(sequence_r);

  process(clk)
  begin
    if rising_edge(clk) then
      if rst = '1' then
        state <= IDLE;
        byte_index <= 0;
        sequence_r <= (others => '0');
        frame_count <= (others => '0');
        gap_left <= 0;
      else
        case state is
          when IDLE =>
            if enable = '1' then
              byte_index <= 0;
              state <= SEND_FRAME;
            end if;
          when SEND_FRAME =>
            if tready = '1' then
              if byte_index = C_FRAME_BYTES-1 then
                frame_count <= frame_count + 1;
                sequence_r <= sequence_r + 1;
                gap_left <= G_GAP_CYCLES;
                state <= GAP;
              else
                byte_index <= byte_index + 1;
              end if;
            end if;
          when GAP =>
            if gap_left = 0 then
              state <= IDLE;
            else
              gap_left <= gap_left - 1;
            end if;
        end case;
      end if;
    end if;
  end process;
end architecture;
