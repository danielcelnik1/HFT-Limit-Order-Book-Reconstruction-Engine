-- SPDX-License-Identifier: MIT
-- Streaming application bridge for two generated AMD TEMAC PHY-side wrappers.
-- This module does NOT instantiate an RGMII PHY wrapper or vendor MAC.
-- All custom integration ports are 8-bit AXI4-Stream, 1G MAC client style.
library ieee;
use ieee.std_logic_1164.all;

entity hft_v033_mac_data_bridge is
  generic (G_GAP_CYCLES : natural := 1024);
  port (
    tx_clk : in std_logic;
    tx_rst : in std_logic;
    rx_clk : in std_logic;
    rx_rst : in std_logic;
    phy_a_1000_full : in std_logic;
    phy_b_1000_full : in std_logic;
    mac_a_ready : in std_logic;
    mac_b_ready : in std_logic;
    tx_axis_tdata : out std_logic_vector(7 downto 0);
    tx_axis_tvalid : out std_logic;
    tx_axis_tready : in std_logic;
    tx_axis_tlast : out std_logic;
    tx_axis_tuser : out std_logic;
    rx_axis_tdata : in std_logic_vector(7 downto 0);
    rx_axis_tvalid : in std_logic;
    rx_axis_tlast : in std_logic;
    rx_axis_tuser : in std_logic;
    tx_frames : out std_logic_vector(31 downto 0);
    tx_next_seq : out std_logic_vector(31 downto 0);
    rx_frames_total : out std_logic_vector(31 downto 0);
    rx_frames_valid : out std_logic_vector(31 downto 0);
    rx_frames_in_order : out std_logic_vector(31 downto 0);
    rx_frames_bad : out std_logic_vector(31 downto 0);
    rx_duplicate : out std_logic_vector(31 downto 0);
    rx_gap_events : out std_logic_vector(31 downto 0);
    rx_missing_total : out std_logic_vector(31 downto 0);
    rx_expected_seq : out std_logic_vector(31 downto 0);
    rx_last_seq : out std_logic_vector(31 downto 0);
    rx_accepted_pulse : out std_logic;
    rx_stream_halted : out std_logic;
    tx_link_permit : out std_logic
  );
end entity;

architecture rtl of hft_v033_mac_data_bridge is
  signal permit : std_logic;
begin
  u_gate : entity work.hft_v033_link_enable
    port map(tx_clk => tx_clk, tx_rst => tx_rst,
      phy_a_1000_full => phy_a_1000_full,
      phy_b_1000_full => phy_b_1000_full,
      mac_a_ready => mac_a_ready, mac_b_ready => mac_b_ready,
      frame_start_enable => permit);

  tx_link_permit <= permit;
  u_app : entity work.hft_v01_axis_application
    generic map(G_GAP_CYCLES => G_GAP_CYCLES)
    port map(
      tx_clk => tx_clk, tx_rst => tx_rst, rx_clk => rx_clk, rx_rst => rx_rst,
      tx_enable => permit,
      tx_axis_tdata => tx_axis_tdata, tx_axis_tvalid => tx_axis_tvalid,
      tx_axis_tready => tx_axis_tready, tx_axis_tlast => tx_axis_tlast,
      tx_axis_tuser => tx_axis_tuser,
      rx_axis_tdata => rx_axis_tdata, rx_axis_tvalid => rx_axis_tvalid,
      rx_axis_tlast => rx_axis_tlast, rx_axis_tuser => rx_axis_tuser,
      tx_frames => tx_frames, tx_next_seq => tx_next_seq,
      rx_frames_total => rx_frames_total, rx_frames_valid => rx_frames_valid,
      rx_frames_in_order => rx_frames_in_order, rx_frames_bad => rx_frames_bad,
      rx_duplicate => rx_duplicate, rx_gap_events => rx_gap_events,
      rx_missing_total => rx_missing_total, rx_expected_seq => rx_expected_seq,
      rx_last_seq => rx_last_seq, rx_accepted_pulse => rx_accepted_pulse,
      rx_stream_halted => rx_stream_halted);
end architecture;
