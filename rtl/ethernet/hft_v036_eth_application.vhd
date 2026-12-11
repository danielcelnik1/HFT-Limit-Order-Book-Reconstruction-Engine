-- SPDX-License-Identifier: MIT
-- Fully synthesizable VHDL-2008 application-side module for TWO AMD TEMAC RGMII
-- generated physical wrappers. This is not an FPGA top: the AMD-generated PHY-
-- side MAC wrapper, its clocking, and dedicated RGMII input/output delay are
-- deliberately owned by the Vivado-generated example design.
--
-- J10A/PHY 3 is the sender. J10B/PHY 2 is the receiver. A physical cable
-- connects the ports. There is no fabric AXIS loopback in this module.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
library unisim;
use unisim.vcomponents.all;

entity hft_v036_eth_application is
  generic (G_GAP_CYCLES : natural := 1024);
  port (
    clk_25mhz, rst_25 : in std_logic;
    tx_mac_clk, tx_mac_rst : in std_logic;
    rx_mac_clk, rx_mac_rst : in std_logic;
    -- Only assert ready after vendor MAC configuration, timing and clocks settle.
    mac_a_ready, mac_b_ready : in std_logic;
    j10a_mdc : out std_logic;
    j10a_mdio : inout std_logic;
    j10a_phy_reset_n : out std_logic;
    j10b_mdc : out std_logic;
    j10b_mdio : inout std_logic;
    j10b_phy_reset_n : out std_logic;
    -- J10A TX MAC AXI client (125 MHz in 1G/RGMII mode)
    tx_axis_tdata : out std_logic_vector(7 downto 0);
    tx_axis_tvalid : out std_logic;
    tx_axis_tready : in std_logic;
    tx_axis_tlast, tx_axis_tuser : out std_logic;
    -- J10B RX MAC AXI client (its independent MAC RX clock)
    rx_axis_tdata : in std_logic_vector(7 downto 0);
    rx_axis_tvalid, rx_axis_tlast, rx_axis_tuser : in std_logic;
    -- PHY diagnostics: registered in clk_25mhz domain
    a_id1, a_id2, a_physts : out std_logic_vector(15 downto 0);
    b_id1, b_id2, b_physts : out std_logic_vector(15 downto 0);
    a_id_ok, b_id_ok, a_link, b_link, a_1000_full, b_1000_full : out std_logic;
    a_mdio_errors, b_mdio_errors : out std_logic_vector(15 downto 0);
    a_poll_count, b_poll_count : out std_logic_vector(31 downto 0);
    -- TX counters in tx_mac_clk, RX counters in rx_mac_clk: ILA each domain.
    tx_frames, tx_next_seq : out std_logic_vector(31 downto 0);
    rx_total, rx_valid, rx_in_order, rx_bad : out std_logic_vector(31 downto 0);
    rx_duplicate, rx_gaps, rx_missing : out std_logic_vector(31 downto 0);
    rx_expected, rx_last_seq : out std_logic_vector(31 downto 0);
    rx_accepted, rx_halted, tx_link_permit : out std_logic;
    tx_accepted_bytes, tx_stall_cycles, tx_handshake_frames : out std_logic_vector(31 downto 0);
    rx_mac_bytes, rx_mac_frames, rx_mac_error_frames : out std_logic_vector(31 downto 0);
    diag_toggle_a, diag_toggle_b : in std_logic;
    diag_reg_sel : in std_logic;
    diag_value : in std_logic_vector(7 downto 0);
    a_rgmiictl, b_rgmiictl, a_rgmiidctl, b_rgmiidctl : out std_logic_vector(15 downto 0);
    a_diag_valid, b_diag_valid, a_diag_done, b_diag_done : out std_logic;
    a_diag_ok, b_diag_ok : out std_logic;
    a_diag_writes, b_diag_writes : out std_logic_vector(15 downto 0);
    a_timing_ready, b_timing_ready : out std_logic
  );
end entity;

architecture rtl of hft_v036_eth_application is
  signal a_in, a_out, a_oe, b_in, b_out, b_oe : std_logic;
  signal a_gig_q, b_gig_q : std_logic;
  signal a_id_q, b_id_q, a_link_q, b_link_q : std_logic;
  signal a_status_valid, b_status_valid : std_logic;
  signal a_timing_ready_q, b_timing_ready_q : std_logic;
  signal tx_d : std_logic_vector(7 downto 0);
  signal tx_v, tx_l, tx_u : std_logic;
  attribute mark_debug : string;
  attribute mark_debug of a_gig_q, b_gig_q, a_id_q, b_id_q, a_link_q, b_link_q : signal is "true";
  attribute mark_debug of tx_d, tx_v, tx_l, tx_u : signal is "true";
begin
  u_io_a : IOBUF port map(I => a_out, O => a_in, T => not a_oe, IO => j10a_mdio);
  u_io_b : IOBUF port map(I => b_out, O => b_in, T => not b_oe, IO => j10b_mdio);

  u_phy_a : entity work.hft_v036_phy_monitor
    generic map(G_CLK_HZ => 25000000, G_PHY_ADDR => 3, G_AUTO_TX_DELAY_1500PS => true)
    port map(clk => clk_25mhz, rst => rst_25, phy_reset_n => j10a_phy_reset_n,
      mdc => j10a_mdc, mdio_i => a_in, mdio_o => a_out, mdio_oe => a_oe,
      id1_o => a_id1, id2_o => a_id2, physts_o => a_physts,
      phy_id_ok => a_id_q, link_up => a_link_q, link_1000_full => a_gig_q,
      status_valid => a_status_valid, mdio_error_count => a_mdio_errors,
      poll_count => a_poll_count,
      diag_request_toggle => diag_toggle_a, diag_reg_ctl_select => diag_reg_sel,
      diag_value => diag_value, rgmii_ctl => a_rgmiictl,
      rgmii_delay => a_rgmiidctl, diag_valid => a_diag_valid,
      diag_done_toggle => a_diag_done, diag_last_ok => a_diag_ok,
      diag_writes => a_diag_writes, auto_timing_ready => a_timing_ready_q);
  u_phy_b : entity work.hft_v036_phy_monitor
    generic map(G_CLK_HZ => 25000000, G_PHY_ADDR => 2)
    port map(clk => clk_25mhz, rst => rst_25, phy_reset_n => j10b_phy_reset_n,
      mdc => j10b_mdc, mdio_i => b_in, mdio_o => b_out, mdio_oe => b_oe,
      id1_o => b_id1, id2_o => b_id2, physts_o => b_physts,
      phy_id_ok => b_id_q, link_up => b_link_q, link_1000_full => b_gig_q,
      status_valid => b_status_valid, mdio_error_count => b_mdio_errors,
      poll_count => b_poll_count,
      diag_request_toggle => diag_toggle_b, diag_reg_ctl_select => diag_reg_sel,
      diag_value => diag_value, rgmii_ctl => b_rgmiictl,
      rgmii_delay => b_rgmiidctl, diag_valid => b_diag_valid,
      diag_done_toggle => b_diag_done, diag_last_ok => b_diag_ok,
      diag_writes => b_diag_writes, auto_timing_ready => b_timing_ready_q);
  a_id_ok <= a_id_q;
  b_id_ok <= b_id_q;
  a_link <= a_link_q;
  b_link <= b_link_q;
  a_1000_full <= a_gig_q;
  b_1000_full <= b_gig_q;
  a_timing_ready <= a_timing_ready_q;
  b_timing_ready <= b_timing_ready_q and b_status_valid and b_id_q;

  u_app : entity work.hft_v033_mac_data_bridge
    generic map(G_GAP_CYCLES => G_GAP_CYCLES)
    port map(
      tx_clk => tx_mac_clk, tx_rst => tx_mac_rst,
      rx_clk => rx_mac_clk, rx_rst => rx_mac_rst,
      -- TX is held until the J10A auto-write has been read back and
      -- verified; RX reset release is independently confirmed by the top.
      phy_a_1000_full => (a_gig_q and a_timing_ready_q),
      phy_b_1000_full => b_gig_q,
      mac_a_ready => mac_a_ready, mac_b_ready => mac_b_ready,
      tx_axis_tdata => tx_d, tx_axis_tvalid => tx_v,
      tx_axis_tready => tx_axis_tready, tx_axis_tlast => tx_l,
      tx_axis_tuser => tx_u,
      rx_axis_tdata => rx_axis_tdata, rx_axis_tvalid => rx_axis_tvalid,
      rx_axis_tlast => rx_axis_tlast, rx_axis_tuser => rx_axis_tuser,
      tx_frames => tx_frames, tx_next_seq => tx_next_seq,
      rx_frames_total => rx_total, rx_frames_valid => rx_valid,
      rx_frames_in_order => rx_in_order, rx_frames_bad => rx_bad,
      rx_duplicate => rx_duplicate, rx_gap_events => rx_gaps,
      rx_missing_total => rx_missing, rx_expected_seq => rx_expected,
      rx_last_seq => rx_last_seq, rx_accepted_pulse => rx_accepted,
      rx_stream_halted => rx_halted, tx_link_permit => tx_link_permit);
  tx_axis_tdata <= tx_d;
  tx_axis_tvalid <= tx_v;
  tx_axis_tlast <= tx_l;
  tx_axis_tuser <= tx_u;

  u_counters : entity work.hft_v03_axis_telemetry
    port map(tx_clk => tx_mac_clk, tx_rst => tx_mac_rst,
      tx_tvalid => tx_v, tx_tready => tx_axis_tready, tx_tlast => tx_l,
      rx_clk => rx_mac_clk, rx_rst => rx_mac_rst,
      rx_tvalid => rx_axis_tvalid, rx_tlast => rx_axis_tlast, rx_tuser => rx_axis_tuser,
      tx_accepted_bytes => tx_accepted_bytes,
      tx_backpressure_cycles => tx_stall_cycles,
      tx_completed_frames => tx_handshake_frames,
      rx_received_bytes => rx_mac_bytes,
      rx_completed_frames => rx_mac_frames,
      rx_error_frames => rx_mac_error_frames);
end architecture;
