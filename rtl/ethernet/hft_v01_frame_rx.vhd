-- SPDX-License-Identifier: MIT
-- AMD TEMAC RX: no TREADY. This checks a complete 64-byte frame before
-- accepting sequence/order metadata. No memory/book state is modified.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.hft_v01_pkg.all;

entity hft_v01_frame_rx is
  port (
    clk, rst : in std_logic;
    tdata : in std_logic_vector(7 downto 0);
    tvalid, tlast, tuser : in std_logic;
    rx_frames_total, rx_frames_valid, rx_frames_in_order : out std_logic_vector(31 downto 0);
    rx_frames_bad, rx_duplicate, rx_gap_events, rx_missing_total : out std_logic_vector(31 downto 0);
    rx_expected_seq, rx_last_seq : out std_logic_vector(31 downto 0);
    frame_accepted_pulse, rx_stream_halted : out std_logic
  );
end entity;

architecture rtl of hft_v01_frame_rx is
  signal byte_index : natural range 0 to 255 := 0;
  signal captured_seq : unsigned(31 downto 0) := (others => '0');
  signal invalid_so_far : std_logic := '0';
  signal halted_q : std_logic := '0';
  signal this_byte_bad : std_logic;
  signal total_q, valid_q, inorder_q, bad_q, duplicate_q, gaps_q,
         missing_q, expected_q, last_q : unsigned(31 downto 0) := (others => '0');
begin
  process(all)
  begin
    this_byte_bad <= '0';
    if byte_index >= C_FRAME_BYTES then
      this_byte_bad <= '1';
    elsif (byte_index >= 16) and (byte_index <= 19) then
      null; -- Sequence fields are decoded here and checked by later bytes.
    elsif byte_index < 16 then
      if tdata /= frame_byte(byte_index, to_unsigned(0, 32)) then
        this_byte_bad <= '1';
      end if;
    else
      if tdata /= frame_byte(byte_index, captured_seq) then
        this_byte_bad <= '1';
      end if;
    end if;
  end process;

  rx_frames_total <= std_logic_vector(total_q);
  rx_frames_valid <= std_logic_vector(valid_q);
  rx_frames_in_order <= std_logic_vector(inorder_q);
  rx_frames_bad <= std_logic_vector(bad_q);
  rx_duplicate <= std_logic_vector(duplicate_q);
  rx_gap_events <= std_logic_vector(gaps_q);
  rx_missing_total <= std_logic_vector(missing_q);
  rx_expected_seq <= std_logic_vector(expected_q);
  rx_last_seq <= std_logic_vector(last_q);
  rx_stream_halted <= halted_q;

  process(clk)
  begin
    if rising_edge(clk) then
      if rst = '1' then
        byte_index <= 0;
        captured_seq <= (others => '0');
        invalid_so_far <= '0';
        halted_q <= '0';
        total_q <= (others => '0');
        valid_q <= (others => '0');
        inorder_q <= (others => '0');
        bad_q <= (others => '0');
        duplicate_q <= (others => '0');
        gaps_q <= (others => '0');
        missing_q <= (others => '0');
        expected_q <= (others => '0');
        last_q <= (others => '0');
        frame_accepted_pulse <= '0';
      else
        frame_accepted_pulse <= '0';
        if tvalid = '1' then
          if byte_index >= 16 and byte_index <= 19 then
            captured_seq <= captured_seq(23 downto 0) & unsigned(tdata);
          end if;
          if this_byte_bad = '1' then invalid_so_far <= '1'; end if;
          if tlast = '1' then
            total_q <= total_q + 1;
            if (invalid_so_far = '0') and (this_byte_bad = '0') and
               (byte_index = C_FRAME_BYTES-1) and (tuser = '0') then
              valid_q <= valid_q + 1;
              last_q <= captured_seq;
              if halted_q = '1' then
                null; -- Fail closed: no later frame commits until recovery/reset.
              elsif captured_seq = expected_q then
                expected_q <= expected_q + 1;
                inorder_q <= inorder_q + 1;
                frame_accepted_pulse <= '1';
              elsif captured_seq < expected_q then
                duplicate_q <= duplicate_q + 1;
              else
                gaps_q <= gaps_q + 1;
                missing_q <= missing_q + (captured_seq - expected_q);
                halted_q <= '1';
                -- Missing data poisons the book: expected_q stays at missing ID.
              end if;
            else
              bad_q <= bad_q + 1;
            end if;
            byte_index <= 0;
            captured_seq <= (others => '0');
            invalid_so_far <= '0';
          elsif byte_index < 255 then
            byte_index <= byte_index + 1;
          end if;
        end if;
      end if;
    end if;
  end process;
end architecture;
