-- SPDX-License-Identifier: MIT
-- KR260 HFT v0.4.5: ticker-to-locate multi-stock test feed and RX-to-BBO latency.
-- Cloned from the v0.3.6 proven Ethernet top; its RTL remains untouched.
-- J10A maps AAPL/MSFT/NVDA in hardware before transmitting ITCH A,D frames.
-- J10B parses these over the physical Ethernet cable. Not a production feed.
-- v0.3.5: IDELAYCTRL REFCLK-domain reset sequencing correction.
-- VHDL-2008 custom RTL. AMD RGMII DDR physical logic is in the existing XCI IP.
-- J10A PHY address 3 (HPB) TX source; J10B PHY address 2 (HPA) RX sink.
-- REQUIRES: manual board XDC, matching Vivado IP and license, and timing preflight.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
library unisim;
use unisim.vcomponents.all;

entity hft_v050_hft_top is
  port (
    clk_25mhz : in std_logic;
    j10a_mdc : out std_logic;
    j10a_mdio : inout std_logic;
    j10a_phy_reset_n : out std_logic;
    j10b_mdc : out std_logic;
    j10b_mdio : inout std_logic;
    j10b_phy_reset_n : out std_logic;
    j10a_rgmii_txd : out std_logic_vector(3 downto 0);
    j10a_rgmii_tx_ctl : out std_logic;
    j10a_rgmii_txc : out std_logic;
    j10a_rgmii_rxd : in std_logic_vector(3 downto 0);
    j10a_rgmii_rx_ctl : in std_logic;
    j10a_rgmii_rxc : in std_logic;
    j10b_rgmii_txd : out std_logic_vector(3 downto 0);
    j10b_rgmii_tx_ctl : out std_logic;
    j10b_rgmii_txc : out std_logic;
    j10b_rgmii_rxd : in std_logic_vector(3 downto 0);
    j10b_rgmii_rx_ctl : in std_logic;
    j10b_rgmii_rxc : in std_logic
  );
end entity;

architecture rtl of hft_v050_hft_top is
  -- Verify the generated clock wizard instantiation template before synthesis.
  component hft_v031_clk125_ref333 is
    port (
      clk_out1 : out std_logic;
      clk_out2 : out std_logic;
      reset : in std_logic;
      locked : out std_logic;
      clk_in1 : in std_logic
    );
  end component;
  component hft_v03_temac_j10a is
    port (
      gtx_clk : in std_logic;
      glbl_rstn : in std_logic;
      rx_axi_rstn : in std_logic;
      tx_axi_rstn : in std_logic;
      rx_statistics_vector : out std_logic_vector(27 downto 0);
      rx_statistics_valid : out std_logic;
      rx_mac_aclk : out std_logic;
      rx_reset : out std_logic;
      rx_axis_mac_tdata : out std_logic_vector(7 downto 0);
      rx_axis_mac_tvalid : out std_logic;
      rx_axis_mac_tlast : out std_logic;
      rx_axis_mac_tuser : out std_logic;
      tx_ifg_delay : in std_logic_vector(7 downto 0);
      tx_statistics_vector : out std_logic_vector(31 downto 0);
      tx_statistics_valid : out std_logic;
      tx_mac_aclk : out std_logic;
      tx_reset : out std_logic;
      tx_axis_mac_tdata : in std_logic_vector(7 downto 0);
      tx_axis_mac_tvalid : in std_logic;
      tx_axis_mac_tlast : in std_logic;
      tx_axis_mac_tuser : in std_logic;
      tx_axis_mac_tready : out std_logic;
      pause_req : in std_logic;
      pause_val : in std_logic_vector(15 downto 0);
      speedis100 : out std_logic;
      speedis10100 : out std_logic;
      rgmii_txd : out std_logic_vector(3 downto 0);
      rgmii_tx_ctl : out std_logic;
      rgmii_txc : out std_logic;
      rgmii_rxd : in std_logic_vector(3 downto 0);
      rgmii_rx_ctl : in std_logic;
      rgmii_rxc : in std_logic;
      inband_link_status : out std_logic;
      inband_clock_speed : out std_logic_vector(1 downto 0);
      inband_duplex_status : out std_logic;
      rx_configuration_vector : in std_logic_vector(79 downto 0);
      tx_configuration_vector : in std_logic_vector(79 downto 0)
    );
  end component;
  component hft_v03_temac_j10b is
    port (
      gtx_clk : in std_logic;
      glbl_rstn : in std_logic;
      rx_axi_rstn : in std_logic;
      tx_axi_rstn : in std_logic;
      rx_statistics_vector : out std_logic_vector(27 downto 0);
      rx_statistics_valid : out std_logic;
      rx_mac_aclk : out std_logic;
      rx_reset : out std_logic;
      rx_axis_mac_tdata : out std_logic_vector(7 downto 0);
      rx_axis_mac_tvalid : out std_logic;
      rx_axis_mac_tlast : out std_logic;
      rx_axis_mac_tuser : out std_logic;
      tx_ifg_delay : in std_logic_vector(7 downto 0);
      tx_statistics_vector : out std_logic_vector(31 downto 0);
      tx_statistics_valid : out std_logic;
      tx_mac_aclk : out std_logic;
      tx_reset : out std_logic;
      tx_axis_mac_tdata : in std_logic_vector(7 downto 0);
      tx_axis_mac_tvalid : in std_logic;
      tx_axis_mac_tlast : in std_logic;
      tx_axis_mac_tuser : in std_logic;
      tx_axis_mac_tready : out std_logic;
      pause_req : in std_logic;
      pause_val : in std_logic_vector(15 downto 0);
      speedis100 : out std_logic;
      speedis10100 : out std_logic;
      rgmii_txd : out std_logic_vector(3 downto 0);
      rgmii_tx_ctl : out std_logic;
      rgmii_txc : out std_logic;
      rgmii_rxd : in std_logic_vector(3 downto 0);
      rgmii_rx_ctl : in std_logic;
      rgmii_rxc : in std_logic;
      inband_link_status : out std_logic;
      inband_clock_speed : out std_logic_vector(1 downto 0);
      inband_duplex_status : out std_logic;
      rx_configuration_vector : in std_logic_vector(79 downto 0);
      tx_configuration_vector : in std_logic_vector(79 downto 0)
    );
  end component;

  -- Generated Xilinx ILA 6.2 IP: independent clock domains.
  component hft_v033_ila_phy is
    port (clk : in std_logic;
      probe0, probe1, probe2, probe3, probe4, probe5 : in std_logic_vector(15 downto 0);
      probe6 : in std_logic_vector(7 downto 0));
  end component;
  component hft_v033_ila_tx is
    port (clk : in std_logic;
      probe0, probe1, probe2, probe3, probe4 : in std_logic_vector(31 downto 0);
      probe5, probe6 : in std_logic_vector(7 downto 0));
  end component;
  component hft_v033_ila_rx is
    port (clk : in std_logic;
      probe0, probe1, probe2, probe3, probe4, probe5 : in std_logic_vector(31 downto 0);
      probe6, probe7 : in std_logic_vector(7 downto 0));
  end component;

  -- VIO v3.0 probes: strictly read-only until a Tcl command flips a toggle.
  component hft_v035_vio_phy is
    port (clk : in std_logic;
      probe_in0, probe_in1, probe_in2, probe_in3 : in std_logic_vector(15 downto 0);
      probe_in4, probe_in5 : in std_logic_vector(7 downto 0);
      probe_in6, probe_in7 : in std_logic_vector(15 downto 0);
      probe_out0, probe_out1, probe_out2 : out std_logic_vector(0 downto 0);
      probe_out3 : out std_logic_vector(7 downto 0));
  end component;

  signal clk125, ref333, mmcm_locked, idelay_ready : std_logic;
  signal idelayctrl_rst : std_logic;
  signal raw_mac_allow : std_logic;
  signal mac_resetn : std_logic;
  signal rst25 : std_logic := '1';
  signal startup_ctr : natural range 0 to 249999 := 0;
  signal mac_a_rx_clk, mac_a_tx_clk, mac_b_rx_clk, mac_b_tx_clk : std_logic;
  signal mac_a_rx_reset, mac_a_tx_reset, mac_b_rx_reset, mac_b_tx_reset : std_logic;
  signal mac_a_ready, mac_b_ready : std_logic;
  signal tx_rst, rx_rst : std_logic;
  signal tx_data : std_logic_vector(7 downto 0);
  signal tx_valid, tx_last, tx_user, tx_ready : std_logic;
  signal rx_data : std_logic_vector(7 downto 0);
  signal rx_valid_axis, rx_last_axis, rx_user_axis : std_logic;
  constant C_MAC_CFG_1G : std_logic_vector(79 downto 0) := x"00000000000000002002";

  signal a_id1, a_id2, a_physts, b_id1, b_id2, b_physts, a_errors, b_errors : std_logic_vector(15 downto 0);
  signal a_rgmiictl, b_rgmiictl, a_rgmiidctl, b_rgmiidctl : std_logic_vector(15 downto 0);
  signal a_diag_valid, b_diag_valid, a_diag_done, b_diag_done, a_diag_ok, b_diag_ok : std_logic;
  signal a_diag_writes, b_diag_writes : std_logic_vector(15 downto 0);
  signal vio_toggle, vio_target, vio_regsel : std_logic_vector(0 downto 0);
  signal vio_value : std_logic_vector(7 downto 0);
  signal diag_toggle_a, diag_toggle_b : std_logic;
  signal a_rx_axi_resetn, b_rx_axi_resetn : std_logic;
  signal a_timing_ready, b_timing_ready, app_rx_resetn : std_logic;
  -- v0.4.2r4: CDC-10 fix. PHY readiness originates in the 25 MHz domain;
  -- synchronize each bit separately into the J10B RX domain before combining
  -- with local MAC reset status. The async-reset release request is driven by
  -- one RX-domain flop, not a multi-input combinational LUT.
  signal app_rx_allow_nreset : std_logic := '0';
  -- Source-ready flops ensure synchronizer D pins have registered 25 MHz sources.
  signal a_ready_src, b_ready_src : std_logic := '0';
  signal a_ready_meta, a_ready_sync : std_logic := '0';
  signal b_ready_meta, b_ready_sync : std_logic := '0';
  attribute ASYNC_REG : string;
  attribute ASYNC_REG of a_ready_meta, a_ready_sync,
                         b_ready_meta, b_ready_sync : signal is "TRUE";
  attribute SHREG_EXTRACT : string;
  attribute SHREG_EXTRACT of a_ready_meta, a_ready_sync,
                             b_ready_meta, b_ready_sync : signal is "NO";

  signal a_polls, b_polls, tx_frames, tx_next_seq, rx_total, rx_valid, rx_in_order, rx_bad, rx_duplicate, rx_gaps, rx_missing, rx_expected, rx_last_seq, tx_accepted_bytes, tx_stall_cycles, tx_handshake_frames, rx_mac_bytes, rx_mac_frames, rx_mac_error_frames : std_logic_vector(31 downto 0);
  signal a_id_ok, b_id_ok, a_link, b_link, a_gig, b_gig, rx_accepted, rx_halted, tx_link_permit : std_logic;

  -- Feed RX/ITCH/order telemetry is entirely J10B RX-clock local.
  signal feed_ready, feed_fatal : std_logic;
  signal feed_reason : std_logic_vector(3 downto 0);
  signal feed_seen, feed_accepted, feed_ignored, feed_messages, feed_issued : std_logic_vector(31 downto 0);
  signal feed_seq, feed_id : std_logic_vector(31 downto 0);
  signal feed_type : std_logic_vector(7 downto 0);
  signal book_active, book_completed, book_rejected, book_reused, book_collisions : std_logic_vector(31 downto 0);
  signal feed_tx_data : std_logic_vector(7 downto 0);
  signal feed_tx_valid, feed_tx_last, feed_tx_user : std_logic;
  signal feed_tx_count, feed_tx_bytes, feed_tx_seq : std_logic_vector(31 downto 0);
  signal tx_event_idx : std_logic_vector(4 downto 0);
  signal map_requests : std_logic_vector(31 downto 0);
  signal map_ticker : std_logic_vector(63 downto 0);
  signal map_locate : std_logic_vector(15 downto 0);
  signal map_hit, map_error : std_logic;
  signal lat_last, lat_min, lat_max, lat_commits, lat_rx_frames : std_logic_vector(31 downto 0);
  signal lat_pending, lat_peak : std_logic_vector(7 downto 0);
  signal lat_overflow, lat_underflow : std_logic;
  signal rx_frame_done : std_logic;
  -- Registered BBO for the last changed ITCH stock-locate identifier.
  -- These are top-level internal quote outputs accessible by ILA now and
  -- available to map into an AXI register block without pin assignment.
  signal bbo_snapshot_valid, bbo_bid_valid, bbo_ask_valid : std_logic;
  signal bbo_symbol : std_logic_vector(15 downto 0);
  signal best_bid_price, best_bid_qty, best_ask_price, best_ask_qty : std_logic_vector(31 downto 0);
  signal bbo_sequence, bbo_levels, fifo_frames_in, fifo_frames_out : std_logic_vector(31 downto 0);
  signal fifo_occupancy, fifo_high_watermark : std_logic_vector(7 downto 0);
  signal scan_stock : std_logic_vector(15 downto 0);
  signal scan_bp, scan_bq, scan_ap, scan_aq : std_logic_vector(31 downto 0);
  signal scan_seq, scan_updates : std_logic_vector(31 downto 0);
  signal scan_flags : std_logic_vector(7 downto 0);
  signal event_bp, event_bq, event_ap, event_aq : std_logic_vector(31 downto 0);
  signal event_seq : std_logic_vector(31 downto 0);
  signal event_sym : std_logic_vector(15 downto 0);
  signal event_flags, event_index : std_logic_vector(7 downto 0);
  signal event_count : std_logic_vector(31 downto 0);

  -- R2 instrumentation lives only in J10B MAC RX clock domain.
  signal perf_path_valid, perf_path_fast, perf_path_fallback : std_logic;
  signal perf_lookup_count, perf_fast_count, perf_fallback_count : unsigned(31 downto 0);
  signal perf_unclassified_count, perf_accepted_count, perf_completed_count : unsigned(31 downto 0);
  signal perf_latency_samples, perf_min_lat, perf_max_lat : unsigned(31 downto 0);
  signal perf_fifo_high : unsigned(7 downto 0);
  signal perf_hist_flat : std_logic_vector(511 downto 0);
  signal perf_path_bad, perf_counter_sat : std_logic;
  signal perf_hist_slot : unsigned(3 downto 0) := (others=>'0');
  signal perf_hist_word : std_logic_vector(31 downto 0);
  signal lat_commits_prior : std_logic_vector(31 downto 0) := (others=>'0');
  signal lat_new_sample : std_logic;

  attribute mark_debug : string;
  -- Stable symbolic names for hardware CSV probing and automatic trigger mapping.
  attribute mark_debug of bbo_snapshot_valid, bbo_symbol,
    bbo_bid_valid, bbo_ask_valid, best_bid_price, best_bid_qty,
    best_ask_price, best_ask_qty, bbo_sequence, bbo_levels,
    fifo_frames_in, fifo_frames_out, fifo_occupancy,
    fifo_high_watermark : signal is "TRUE";
  attribute mark_debug of event_bp, event_bq, event_ap, event_aq, event_seq,
    event_sym, event_flags, event_index : signal is "TRUE";
  attribute mark_debug of feed_seen, feed_accepted, feed_issued,
      feed_fatal, book_active, book_completed, feed_seq : signal is "true";

  attribute mark_debug of perf_fast_count, perf_fallback_count,
    perf_hist_word, perf_lookup_count, perf_latency_samples,
    perf_accepted_count, perf_hist_slot, perf_path_bad,
    perf_counter_sat : signal is "TRUE";
  attribute IODELAY_GROUP : string;
  attribute IODELAY_GROUP of u_idelayctrl : label is "tri_mode_ethernet_mac_iodelay_grp";
begin
  -- Common MMCM: 25 MHz board input -> 125 MHz GTX + 333.333 MHz IDELAYCTRL.
  u_clocks : hft_v031_clk125_ref333
    port map(clk_in1 => clk_25mhz, reset => '0', locked => mmcm_locked,
             clk_out1 => clk125, clk_out2 => ref333);

  -- IDELAYCTRL reset is asserted asynchronously when MMCM loses lock,
  -- held High for 64 REFCLK rising edges after lock, and then synchronously
  -- deasserted. A flip-flop in the REFCLK domain drives the RST input.
  -- This avoids REQP-1817 and allows Vivado's IDELAYCTRL replication.
  u_idelayctrl_reset : entity work.hft_v034_idelayctrl_reset
    port map (refclk => ref333, clock_locked => mmcm_locked,
              rst => idelayctrl_rst);

  -- One group/controller; Vivado may replicate across I/O banks if required.
  u_idelayctrl : IDELAYCTRL
    generic map (SIM_DEVICE => "ULTRASCALE")
    port map (REFCLK => ref333, RST => idelayctrl_rst, RDY => idelay_ready);

  -- Startup reset in stable, always-running 25 MHz domain. This guarantees
  -- well-defined PHY monitor initialization even before the MMCM locks.
  process(clk_25mhz)
  begin
    if rising_edge(clk_25mhz) then
      if startup_ctr = 249999 then
        rst25 <= '0';
      else
        startup_ctr <= startup_ctr + 1;
        rst25 <= '1';
      end if;
    end if;
  end process;

  -- V050: the previous three-input LUT fed the asynchronous clear of
  -- all global MAC reset-release flops (LUTAR-1). A 25 MHz clocked,
  -- single-output qualifier replaces that combinational reset request.
  -- Loss of MMCM LOCKED asynchronously clears the qualifier; loss of
  -- IDELAY READY and startup reset assert after qualification on clk25.
  -- See V050 reset verification for those deliberately different latencies.
  u_v050_mac_reset_qualifier : entity work.hft_v050_mac_reset_qualifier
    port map (clk25 => clk_25mhz, mmcm_locked => mmcm_locked,
              idelay_ready => idelay_ready, rst25 => rst25,
              allow_nreset => raw_mac_allow);
  u_mac_reset_release : entity work.hft_v033_reset_release
    port map(clk => clk125, allow_nreset => raw_mac_allow,
             resetn => mac_resetn);

  -- Application RX reset deasserts on J10B RX clock, not TX clock.
  -- RX-AXI reset deassertions occur locally in each PHY-derived clock domain.
  -- The vendor's glbl_rstn still intentionally feeds its internal reset
  -- synchronizers; its CDC-11 paths require review, not blanket false paths.
  u_mac_a_rx_release : entity work.hft_v033_reset_release
    port map(clk => mac_a_rx_clk, allow_nreset => mac_resetn,
             resetn => a_rx_axi_resetn);
  u_mac_b_rx_release : entity work.hft_v033_reset_release
    port map(clk => mac_b_rx_clk, allow_nreset => mac_resetn,
             resetn => b_rx_axi_resetn);
  tx_rst <= (not mac_resetn) or mac_a_tx_reset;
  -- Do not release the order-sequence checker until BOTH PHY monitors
  -- are ready and J10A's 1.50 ns TX delay has been read back. The reset
  -- is asserted asynchronously but released synchronously in J10B RXCLK.
  -- PHY monitor status is generated in clk_25mhz. Register it there first,
  -- avoiding the CDC-10 combinational cone into an ASYNC_REG synchronizer.
  source_register_phy_ready : process(clk_25mhz)
  begin
    if rising_edge(clk_25mhz) then
      if rst25 = '1' then
        a_ready_src <= '0';
        b_ready_src <= '0';
      else
        a_ready_src <= a_timing_ready;
        b_ready_src <= b_timing_ready;
      end if;
    end if;
  end process;
  sync_phy_ready_to_rx : process(mac_b_rx_clk)
  begin
    if rising_edge(mac_b_rx_clk) then
      a_ready_meta <= a_ready_src;
      a_ready_sync <= a_ready_meta;
      b_ready_meta <= b_ready_src;
      b_ready_sync <= b_ready_meta;
    end if;
  end process;
  -- V050: J10B RX clock may stop. The gate must not retain an asserted
  -- allow_nreset through loss of the GLOBAL MAC reset while the RX clock
  -- is stopped. Direct global-reset asynchronous assertion achieves this
  -- without a LUT on the gate flip-flop's asynchronous clear.
  u_v050_app_reset_gate : entity work.hft_v050_app_reset_gate
    port map (rx_clk => mac_b_rx_clk, global_mac_resetn => mac_resetn,
              rx_axi_resetn => b_rx_axi_resetn,
              rx_mac_reset => mac_b_rx_reset,
              phy_a_ready => a_ready_sync, phy_b_ready => b_ready_sync,
              allow_nreset => app_rx_allow_nreset);
  u_app_rx_release : entity work.hft_v033_reset_release
    port map(clk => mac_b_rx_clk, allow_nreset => app_rx_allow_nreset,
             resetn => app_rx_resetn);
  rx_rst <= not app_rx_resetn;

  -- Preserve each MAC-ready indication in its *own* clock domain.
  -- J10B readiness crosses to TX through the per-input CDC in link_enable.
  mac_a_ready <= not mac_a_tx_reset;
  -- This ready goes through the two-stage TX-domain synchronizer already
  -- in hft_v033_link_enable, blocking TX until the RX checker is released.
  mac_b_ready <= app_rx_resetn;

  -- PG051 configuration-vector bits, confirmed from vendor config_vector_sm:
  -- [0] soft reset=0; [1] enable=1; [13:12] 1Gb/s=10;
  -- [3] in-band FCS forwarding=0; no VLAN, no jumbo or flow-control.
  -- Remaining bits zero and pause address zeros (flow-control disabled).

  -- Existing v0.3 PHY + framed-data application remains in separate
  -- 25 MHz PHY, TX user clock, RX user clock domains (no PS datapath).
  u_application : entity work.hft_v036_eth_application
    generic map (G_GAP_CYCLES => 1024)
    port map (
      clk_25mhz => clk_25mhz, rst_25 => rst25,
      tx_mac_clk => mac_a_tx_clk, tx_mac_rst => tx_rst,
      rx_mac_clk => mac_b_rx_clk, rx_mac_rst => rx_rst,
      mac_a_ready => mac_a_ready, mac_b_ready => mac_b_ready,
      j10a_mdc => j10a_mdc, j10a_mdio => j10a_mdio,
      j10a_phy_reset_n => j10a_phy_reset_n,
      j10b_mdc => j10b_mdc, j10b_mdio => j10b_mdio,
      j10b_phy_reset_n => j10b_phy_reset_n,
      tx_axis_tdata => tx_data, tx_axis_tvalid => tx_valid,
      tx_axis_tready => '0', tx_axis_tlast => tx_last,
      tx_axis_tuser => tx_user,
      rx_axis_tdata => rx_data, rx_axis_tvalid => rx_valid_axis,
      rx_axis_tlast => rx_last_axis, rx_axis_tuser => rx_user_axis,
      a_id1 => a_id1,
      a_id2 => a_id2,
      a_physts => a_physts,
      b_id1 => b_id1,
      b_id2 => b_id2,
      b_physts => b_physts,
      a_id_ok => a_id_ok,
      b_id_ok => b_id_ok,
      a_link => a_link,
      b_link => b_link,
      a_1000_full => a_gig,
      b_1000_full => b_gig,
      a_mdio_errors => a_errors,
      b_mdio_errors => b_errors,
      a_poll_count => a_polls,
      b_poll_count => b_polls,
      tx_frames => tx_frames,
      tx_next_seq => tx_next_seq,
      rx_total => rx_total,
      rx_valid => rx_valid,
      rx_in_order => rx_in_order,
      rx_bad => rx_bad,
      rx_duplicate => rx_duplicate,
      rx_gaps => rx_gaps,
      rx_missing => rx_missing,
      rx_expected => rx_expected,
      rx_last_seq => rx_last_seq,
      rx_accepted => rx_accepted,
      rx_halted => rx_halted,
      tx_link_permit => tx_link_permit,
      tx_accepted_bytes => tx_accepted_bytes,
      tx_stall_cycles => tx_stall_cycles,
      tx_handshake_frames => tx_handshake_frames,
      rx_mac_bytes => rx_mac_bytes,
      rx_mac_frames => rx_mac_frames,
      rx_mac_error_frames => rx_mac_error_frames,
      diag_toggle_a => diag_toggle_a, diag_toggle_b => diag_toggle_b,
      diag_reg_sel => vio_regsel(0), diag_value => vio_value,
      a_rgmiictl => a_rgmiictl, b_rgmiictl => b_rgmiictl,
      a_rgmiidctl => a_rgmiidctl, b_rgmiidctl => b_rgmiidctl,
      a_diag_valid => a_diag_valid, b_diag_valid => b_diag_valid,
      a_diag_done => a_diag_done, b_diag_done => b_diag_done,
      a_diag_ok => a_diag_ok, b_diag_ok => b_diag_ok,
      a_diag_writes => a_diag_writes, b_diag_writes => b_diag_writes,
      a_timing_ready => a_timing_ready,
      b_timing_ready => b_timing_ready
    );

  -- Source independent of legacy v0.3.6 synthetic TX. Its PHY readiness
  -- comes through the existing multi-input TX-domain hft_v033_link_enable.
  -- Only start test frames after both PHYs and J10B MAC are settled.
  u_feed_tx : entity work.hft_v048r2_compressed_tx
    generic map(G_INTERFRAME_GAP => 16, G_GROUP_GAP => 32768)
    port map(clk => mac_a_tx_clk, rst => tx_rst,
      rate_control_async => vio_value,
      enable => tx_link_permit, tready => tx_ready,
      tdata => feed_tx_data, tvalid => feed_tx_valid,
      tlast => feed_tx_last, tuser => feed_tx_user,
      frames_sent => feed_tx_count, bytes_sent => feed_tx_bytes,
      next_seq_low => feed_tx_seq, event_index => tx_event_idx,
      map_requests => map_requests, map_last_ticker => map_ticker,
      map_last_locate => map_locate, map_hit => map_hit,
      map_error => map_error);

  u_mac_a : hft_v03_temac_j10a
    port map (
      gtx_clk => clk125, glbl_rstn => mac_resetn,
      rx_axi_rstn => a_rx_axi_resetn, tx_axi_rstn => mac_resetn,
      rx_statistics_vector => open, rx_statistics_valid => open,
      rx_mac_aclk => mac_a_rx_clk, rx_reset => mac_a_rx_reset,
      rx_axis_mac_tdata => open, rx_axis_mac_tvalid => open,
      rx_axis_mac_tlast => open, rx_axis_mac_tuser => open,
      tx_ifg_delay => (others => '0'),
      tx_statistics_vector => open, tx_statistics_valid => open,
      tx_mac_aclk => mac_a_tx_clk, tx_reset => mac_a_tx_reset,
      tx_axis_mac_tdata => feed_tx_data, tx_axis_mac_tvalid => feed_tx_valid,
      tx_axis_mac_tlast => feed_tx_last, tx_axis_mac_tuser => feed_tx_user,
      tx_axis_mac_tready => tx_ready,
      pause_req => '0', pause_val => (others => '0'),
      speedis100 => open, speedis10100 => open,
      rgmii_txd => j10a_rgmii_txd,
      rgmii_tx_ctl => j10a_rgmii_tx_ctl,
      rgmii_txc => j10a_rgmii_txc,
      rgmii_rxd => j10a_rgmii_rxd,
      rgmii_rx_ctl => j10a_rgmii_rx_ctl,
      rgmii_rxc => j10a_rgmii_rxc,
      inband_link_status => open,
      inband_clock_speed => open, inband_duplex_status => open,
      rx_configuration_vector => C_MAC_CFG_1G,
      tx_configuration_vector => C_MAC_CFG_1G
    );

  u_mac_b : hft_v03_temac_j10b
    port map (
      gtx_clk => clk125, glbl_rstn => mac_resetn,
      rx_axi_rstn => b_rx_axi_resetn, tx_axi_rstn => mac_resetn,
      rx_statistics_vector => open, rx_statistics_valid => open,
      rx_mac_aclk => mac_b_rx_clk, rx_reset => mac_b_rx_reset,
      rx_axis_mac_tdata => rx_data, rx_axis_mac_tvalid => rx_valid_axis,
      rx_axis_mac_tlast => rx_last_axis, rx_axis_mac_tuser => rx_user_axis,
      tx_ifg_delay => (others => '0'),
      tx_statistics_vector => open, tx_statistics_valid => open,
      tx_mac_aclk => mac_b_tx_clk, tx_reset => mac_b_tx_reset,
      tx_axis_mac_tdata => (others => '0'), tx_axis_mac_tvalid => '0',
      tx_axis_mac_tlast => '0', tx_axis_mac_tuser => '0',
      tx_axis_mac_tready => open,
      pause_req => '0', pause_val => (others => '0'),
      speedis100 => open, speedis10100 => open,
      rgmii_txd => j10b_rgmii_txd,
      rgmii_tx_ctl => j10b_rgmii_tx_ctl,
      rgmii_txc => j10b_rgmii_txc,
      rgmii_rxd => j10b_rgmii_rxd,
      rgmii_rx_ctl => j10b_rgmii_rx_ctl,
      rgmii_rxc => j10b_rgmii_rxc,
      inband_link_status => open,
      inband_clock_speed => open, inband_duplex_status => open,
      rx_configuration_vector => C_MAC_CFG_1G,
      tx_configuration_vector => C_MAC_CFG_1G
    );

  -- Toggle is forwarded only to the selected PHY. Each PHY is the sole
  -- owner of its own MDIO master, so no bus contention or polling conflict.
  u_vio_dispatch : entity work.hft_v035_vio_dispatch
    port map (clk => clk_25mhz, rst => rst25,
      vio_toggle => vio_toggle(0), vio_target => vio_target(0),
      command_a => diag_toggle_a, command_b => diag_toggle_b);

  u_vio_phy : hft_v035_vio_phy
    port map (
      clk => clk_25mhz,
      probe_in0 => a_rgmiictl, probe_in1 => a_rgmiidctl,
      probe_in2 => b_rgmiictl, probe_in3 => b_rgmiidctl,
      probe_in4 => a_timing_ready & "000" & a_diag_valid & a_diag_ok & a_diag_done & '0',
      probe_in5 => b_timing_ready & "000" & b_diag_valid & b_diag_ok & b_diag_done & '0',
      probe_in6 => a_diag_writes, probe_in7 => b_diag_writes,
      probe_out0 => vio_toggle, probe_out1 => vio_target,
      probe_out2 => vio_regsel, probe_out3 => vio_value
    );

  -- PHY monitoring, clocked at board 25 MHz.
  u_ila_phy : hft_v033_ila_phy
    port map (
      clk => clk_25mhz,
      probe0 => a_id1, probe1 => b_id1,
      probe2 => a_physts, probe3 => b_physts,
      probe4 => a_errors, probe5 => b_errors,
      probe6 => "00" & a_id_ok & b_id_ok & a_link & b_link & a_gig & b_gig
    );

  -- J10A real-format test packet transmitter. Distinct from legacy v0.3.6
  -- frame counters (which no longer describe physical J10A traffic).
  u_ila_tx : hft_v033_ila_tx
    port map (
      clk => mac_a_tx_clk,
      probe0 => feed_tx_count, probe1 => feed_tx_seq,
      probe2 => feed_tx_bytes, probe3 => std_logic_vector(resize(unsigned(tx_event_idx),32)),
      probe4 => feed_tx_count, probe5 => feed_tx_data,
      probe6 => "000" & tx_link_permit & feed_tx_valid & tx_ready & feed_tx_last & mac_resetn
    );

  -- J10B MAC RX and feed parser counters; the legacy custom-frame validator
  -- sees noncustom packets and is not the authoritative ITCH quality signal.
  u_ila_rx : hft_v033_ila_rx
    port map (
      clk => mac_b_rx_clk,
      probe0 => feed_seen,
      probe1 => feed_accepted,
      probe2 => feed_ignored,
      probe3 => rx_mac_frames,
      probe4 => rx_mac_error_frames,
      probe5 => feed_seq,
      probe6 => rx_data,
      probe7 => "0000" & feed_fatal & rx_user_axis & rx_last_axis & rx_valid_axis
    );

  -- Actual Ethernet/IPv4/UDP/MoldUDP64/ITCH 5.0 receive path. Single RX clock
  -- covers the parser, command handshake and order-index BRAM.
  u_book : entity work.hft_v049c_feed_book
    generic map(G_MAX_FRAME_BYTES => 1536, G_UDP_PORT => 26477,
                G_BUCKET_BITS => 12, G_RECORD_BITS => 12)
    port map (
      clk => mac_b_rx_clk, rst => rx_rst,
      rx_tdata => rx_data, rx_tvalid => rx_valid_axis,
      rx_tlast => rx_last_axis, rx_tuser => rx_user_axis,
      feed_ready => feed_ready, feed_fatal => feed_fatal,
      fatal_reason => feed_reason,
      packets_seen => feed_seen, packets_accepted => feed_accepted,
      packets_ignored => feed_ignored, itch_messages => feed_messages,
      commands_issued => feed_issued, next_sequence_low => feed_seq,
      last_order_id_low => feed_id, last_itch_type => feed_type,
      active_orders => book_active, completed_ops => book_completed,
      rejected_ops => book_rejected, collisions => book_collisions,
      reused_slots => book_reused,
      bbo_snapshot_valid=>bbo_snapshot_valid, bbo_symbol=>bbo_symbol,
      bid_valid=>bbo_bid_valid, ask_valid=>bbo_ask_valid,
      best_bid_price=>best_bid_price, best_bid_qty=>best_bid_qty,
      best_ask_price=>best_ask_price, best_ask_qty=>best_ask_qty,
      bbo_sequence=>bbo_sequence, bbo_levels=>bbo_levels,
      fifo_frames_in=>fifo_frames_in, fifo_frames_out=>fifo_frames_out,
      fifo_occupancy=>fifo_occupancy, fifo_high_watermark=>fifo_high_watermark,
      perf_path_valid=>perf_path_valid, perf_path_fast=>perf_path_fast,
      perf_path_fallback=>perf_path_fallback
    );

  -- Fourth ILA uses existing RX-clock ILA IP (no new vendor IP).
  -- Probe map is fixed and checked by post-program Tcl validation.
  u_ila_book : hft_v033_ila_rx
    port map (
      clk => mac_b_rx_clk,
      probe0 => book_completed,
      probe1 => book_active,
      probe2 => feed_accepted,
      probe3 => feed_messages,
      probe4 => feed_seq,
      probe5 => feed_seen,
      probe6 => feed_type,
      probe7 => "000" & feed_fatal & feed_reason
    );
  -- Diagnostic timestamps are *both* in J10B RX clock domain. An RX MAC
  -- frame completion is paired with one later committed BBO event via a
  -- 16-entry timestamp queue. The interval excludes external cable/PHY and
  -- is not a wall-clock system latency guarantee.
  rx_frame_done <= rx_valid_axis and rx_last_axis and not rx_user_axis;
  u_latency : entity work.hft_v044_latency_monitor
    generic map(G_PENDING_BITS => 4)
    port map(clk => mac_b_rx_clk, rst => rx_rst,
      frame_end => rx_frame_done, quote_commit => bbo_snapshot_valid,
      last_cycles => lat_last, min_cycles => lat_min, max_cycles => lat_max,
      measured_count => lat_commits, rx_frame_count => lat_rx_frames,
      pending_count => lat_pending, pending_peak => lat_peak,
      overflow_sticky => lat_overflow, underflow_sticky => lat_underflow);

  -- One new ILA instance reuses the existing 8-probe RX ILA IP/XCI.
  -- Probe6 bits: [7:5]=0, [4]=overflow, [3]=underflow,
  -- [2]=feed_fatal, [1]=quote_commit, [0]=rx_frame_done.
  u_ila_latency : hft_v033_ila_rx
    port map(clk => mac_b_rx_clk,
      probe0 => lat_last, probe1 => lat_max, probe2 => lat_min,
      probe3 => lat_commits, probe4 => lat_rx_frames,
      probe5 => bbo_sequence,
      probe6 => "000" & lat_overflow & lat_underflow & feed_fatal &
                bbo_snapshot_valid & rx_frame_done,
      probe7 => lat_peak);

  -- Registered, stock-local shadow quotes. One time-multiplexed ILA readout
  -- shows AAPL/MSFT/NVDA independently, avoiding three 12-BRAM ILA cores.
  u_stock_bank : entity work.hft_v045_bbo_snapshot_bank
    port map(clk=>mac_b_rx_clk, rst=>rx_rst,
      commit_valid=>bbo_snapshot_valid, commit_symbol=>bbo_symbol,
      commit_bid_valid=>bbo_bid_valid, commit_ask_valid=>bbo_ask_valid,
      commit_bid_price=>best_bid_price, commit_bid_qty=>best_bid_qty,
      commit_ask_price=>best_ask_price, commit_ask_qty=>best_ask_qty,
      commit_seq=>bbo_sequence,
      scan_symbol=>scan_stock,scan_bid_price=>scan_bp,
      scan_bid_qty=>scan_bq,scan_ask_price=>scan_ap,scan_ask_qty=>scan_aq,
      scan_last_seq=>scan_seq,scan_updates=>scan_updates,
      scan_flags=>scan_flags);
  -- One captured registered row = one stock. Probe5=full 32-bit last commit
  -- sequence, probe6=8-bit laboratory stock locate (0x42/43/44), probe7
  -- [7]=unknown ID sticky, [2]=initialized, [1]=bid, [0]=ask.
  -- This preserves the full sequence even during long ROM stress tests.
  u_ila_stocks : hft_v033_ila_rx
    port map(clk=>mac_b_rx_clk,
      probe0=>scan_bp,probe1=>scan_bq,probe2=>scan_ap,probe3=>scan_aq,
      probe4=>scan_updates,probe5=>scan_seq,
      probe6=>scan_stock(7 downto 0),probe7=>scan_flags);

  -- TX-domain mapping evidence, reuse existing eight-probe ILA IP.
  -- Probe4/5 form the exact ASCII8 ticker used to construct the packet.
  -- Probe6 bits [4:0] = mapping_error, hit, valid, ready, link_permit.
  u_ila_map : hft_v033_ila_rx
    port map(clk=>mac_a_tx_clk,
      probe0=>map_requests, probe1=>feed_tx_count,
      probe2=>feed_tx_seq, probe3=>x"0000" & map_locate,
      probe4=>map_ticker(63 downto 32), probe5=>map_ticker(31 downto 0),
      probe6=>"000" & map_error & map_hit & feed_tx_valid & tx_ready & tx_link_permit,
      probe7=>"000" & tx_event_idx);

  -- Replaying registered 64-entry event journal on the EXISTING BBO ILA.
  -- Each row is one coherent quote commit, tagged with its original global
  -- commit sequence. No need to catch rare events in a 2048-clock window.
  -- The newest 64 commits remain readable; older commits wrap explicitly.
  u_bbo_event_log : entity work.hft_v046_bbo_event_log
    generic map(G_HISTORY_BITS=>6)
    port map(clk=>mac_b_rx_clk,rst=>rx_rst,
      commit_valid=>bbo_snapshot_valid,commit_seq=>bbo_sequence,
      commit_symbol=>bbo_symbol,commit_bid_valid=>bbo_bid_valid,
      commit_ask_valid=>bbo_ask_valid,
      commit_bid_price=>best_bid_price,commit_bid_qty=>best_bid_qty,
      commit_ask_price=>best_ask_price,commit_ask_qty=>best_ask_qty,
      scan_bid_price=>event_bp,scan_bid_qty=>event_bq,
      scan_ask_price=>event_ap,scan_ask_qty=>event_aq,
      scan_seq=>event_seq,scan_symbol=>event_sym,
      scan_flags=>event_flags,scan_index=>event_index,
      event_count=>event_count);
  -- probe0..3=bid/ask prices and quantities; 4=commit sequence;
  -- probe5=0x0000 & locate; probe6=[7]=valid [6]=bid [5]=ask;
  -- probe7=ring slot index, all read data aligned to that index.
  u_ila_bbo : hft_v033_ila_rx
    port map(clk=>mac_b_rx_clk,
      probe0=>event_bp,probe1=>event_bq,
      probe2=>event_ap,probe3=>event_aq,
      probe4=>event_seq,probe5=>x"0000" & event_sym,
      probe6=>event_flags,probe7=>event_index);

  -- Histogram ticks only when the RX clock latency monitor actually
  -- completes a timing measurement. Differencing lat_commits ensures
  -- lat_last corresponds to this new sample (no stale previous value).
  lat_new_sample <= '1' when lat_commits /= lat_commits_prior else '0';
  process(mac_b_rx_clk)
  begin
    if rising_edge(mac_b_rx_clk) then
      if rx_rst='1' then
        lat_commits_prior <= (others=>'0');
        perf_hist_slot <= (others=>'0');
      else
        lat_commits_prior <= lat_commits;
        perf_hist_slot <= perf_hist_slot + 1;
      end if;
    end if;
  end process;
  perf_hist_word <= perf_hist_flat((to_integer(perf_hist_slot)+1)*32-1
                                    downto to_integer(perf_hist_slot)*32);
  u_perf : entity work.hft_v048r2_perf_monitor
    port map(clk_i=>mac_b_rx_clk,rst_i=>rx_rst,
      lookup_valid_i=>perf_path_valid,
      lookup_fast_i=>perf_path_fast,
      lookup_fallback_i=>perf_path_fallback,
      accepted_event_i=>rx_frame_done,
      completed_event_i=>bbo_snapshot_valid,
      latency_valid_i=>lat_new_sample,
      latency_cycles_i=>unsigned(lat_last),
      fifo_occupancy_i=>unsigned(fifo_occupancy),
      lookup_count_o=>perf_lookup_count,
      fast_count_o=>perf_fast_count,
      fallback_count_o=>perf_fallback_count,
      unclassified_count_o=>perf_unclassified_count,
      accepted_count_o=>perf_accepted_count,
      completed_count_o=>perf_completed_count,
      latency_samples_o=>perf_latency_samples,
      latency_min_cycles_o=>perf_min_lat,
      latency_max_cycles_o=>perf_max_lat,
      fifo_high_water_o=>perf_fifo_high,
      latency_hist_flat_o=>perf_hist_flat,
      path_violation_o=>perf_path_bad,
      counter_saturated_o=>perf_counter_sat);
  -- An existing eight-probe ILA type, no new vendor IP generated.
  -- 16 histogram slots are repeatedly scanned. A complete coherent
  -- set requires identical perf_latency_samples on the 16 rows.
  -- Probe6 = histogram slot (0..15).
  -- Probe7 = [7] counter saturated [6] path violation [5] latency
  -- overflow [4] latency underflow [3] feed fatal [2:0] reserved.
  u_ila_perf : hft_v033_ila_rx
    port map(clk=>mac_b_rx_clk,
      probe0=>std_logic_vector(perf_fast_count),
      probe1=>std_logic_vector(perf_fallback_count),
      probe2=>perf_hist_word,
      probe3=>std_logic_vector(perf_lookup_count),
      probe4=>std_logic_vector(perf_latency_samples),
      probe5=>std_logic_vector(perf_accepted_count),
      probe6=>"0000" & std_logic_vector(perf_hist_slot),
      probe7=>perf_counter_sat & perf_path_bad & lat_overflow &
              lat_underflow & feed_fatal & "000");

  -- FIFO and resource diagnostics are same RX domain, safely sampled.
  u_ila_fifo : hft_v033_ila_rx
    port map(clk=>mac_b_rx_clk,
      probe0=>fifo_frames_in, probe1=>fifo_frames_out,
      probe2=>bbo_levels, probe3=>bbo_sequence,
      probe4=>feed_seen, probe5=>feed_accepted,
      probe6=>fifo_high_watermark,
      probe7=>"000" & feed_fatal & feed_reason);
end architecture;
