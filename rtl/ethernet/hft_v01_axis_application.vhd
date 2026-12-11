-- SPDX-License-Identifier: MIT
-- Application-side subsystem only: connect to TWO vendor TEMAC instances.
-- TX and RX have separate clock/reset domains; no unsafe cross-domain logic.
library ieee;
use ieee.std_logic_1164.all;

entity hft_v01_axis_application is
  generic (G_GAP_CYCLES : natural := 1024);
  port (
    tx_clk, tx_rst, rx_clk, rx_rst, tx_enable : in std_logic;
    tx_axis_tdata : out std_logic_vector(7 downto 0);
    tx_axis_tvalid : out std_logic;
    tx_axis_tready : in std_logic;
    tx_axis_tlast, tx_axis_tuser : out std_logic;
    rx_axis_tdata : in std_logic_vector(7 downto 0);
    rx_axis_tvalid, rx_axis_tlast, rx_axis_tuser : in std_logic;
    tx_frames, tx_next_seq : out std_logic_vector(31 downto 0);
    rx_frames_total, rx_frames_valid, rx_frames_in_order : out std_logic_vector(31 downto 0);
    rx_frames_bad, rx_duplicate, rx_gap_events, rx_missing_total : out std_logic_vector(31 downto 0);
    rx_expected_seq, rx_last_seq : out std_logic_vector(31 downto 0);
    rx_accepted_pulse, rx_stream_halted : out std_logic
  );
end entity;

architecture rtl of hft_v01_axis_application is
begin
  tx_inst: entity work.hft_v01_frame_tx
    generic map (G_GAP_CYCLES => G_GAP_CYCLES)
    port map (
      clk=>tx_clk, rst=>tx_rst, enable=>tx_enable,
      tdata=>tx_axis_tdata, tvalid=>tx_axis_tvalid,
      tready=>tx_axis_tready, tlast=>tx_axis_tlast,
      tuser=>tx_axis_tuser, sent_frames=>tx_frames, next_seq=>tx_next_seq
    );
  rx_inst: entity work.hft_v01_frame_rx
    port map (
      clk=>rx_clk, rst=>rx_rst, tdata=>rx_axis_tdata,
      tvalid=>rx_axis_tvalid, tlast=>rx_axis_tlast, tuser=>rx_axis_tuser,
      rx_frames_total=>rx_frames_total, rx_frames_valid=>rx_frames_valid,
      rx_frames_in_order=>rx_frames_in_order, rx_frames_bad=>rx_frames_bad,
      rx_duplicate=>rx_duplicate, rx_gap_events=>rx_gap_events,
      rx_missing_total=>rx_missing_total, rx_expected_seq=>rx_expected_seq,
      rx_last_seq=>rx_last_seq, frame_accepted_pulse=>rx_accepted_pulse, rx_stream_halted=>rx_stream_halted
    );
end architecture;
