# J10B RX global-clock routing root
set_property USER_CLOCK_ROOT {X1Y3} [get_nets -of_objects [get_pins u_mac_b/inst/rgmii_interface/bufg_rgmii_rx_clk/O]]

# J10B RX control IDELAY
set_property DELAY_VALUE 1100 [get_cells u_mac_b/inst/rgmii_interface/delay_rgmii_rx_ctl]

# J10B RX data IDELAYs, four bits
set_property DELAY_VALUE 1100 [get_cells -hier -filter {REF_NAME == IDELAYE3 && NAME =~ "*u_mac_b/inst/rgmii_interface/rxdata_bus*delay_rgmii_rxd"}]
# ============================================================
# KR260 HFT v0.3.3 - DUAL TEMAC BOARD CONSTRAINTS
# Vivado 2024.1
#
# J10A: PHY address 3, HPB
# J10B: PHY address 2, HPA
#
# Single primary reference clock: 25 MHz
# All physical I/O: LVCMOS18
#
# IMPORTANT:
# - Keep the old v0.2 PHY-only XDC disabled.
# - Disable the Clock Wizard's duplicate primary-clock XDC
#   separately in Vivado (instructions below).
# - Retain AMD TEMAC IP-scoped timing constraints.
# - Do not add global false paths between Ethernet clocks.
# - RGMII I/O timing still requires separate verification.
# ============================================================


# ============================================================
# 1. FPGA REFERENCE CLOCK
# ============================================================

set_property PACKAGE_PIN C3 [get_ports clk_25mhz]
set_property IOSTANDARD LVCMOS18 [get_ports clk_25mhz]

create_clock -period 40.000 -name clk25 [get_ports clk_25mhz]

# Retain the Clock Wizard's original input jitter setting.
# Verify against the physical oscillator specification.
set_input_jitter [get_clocks clk25] 0.400


# ============================================================
# 2. J10A - PHY ADDRESS 3 - HPB
# ============================================================

# PHY management
set_property PACKAGE_PIN R8 [get_ports j10a_mdc]
set_property IOSTANDARD LVCMOS18 [get_ports j10a_mdc]

set_property PACKAGE_PIN T8 [get_ports j10a_mdio]
set_property IOSTANDARD LVCMOS18 [get_ports j10a_mdio]

set_property PACKAGE_PIN K1 [get_ports j10a_phy_reset_n]
set_property IOSTANDARD LVCMOS18 [get_ports j10a_phy_reset_n]


# J10A RGMII transmit
set_property PACKAGE_PIN Y8 [get_ports j10a_rgmii_tx_ctl]
set_property IOSTANDARD LVCMOS18 [get_ports j10a_rgmii_tx_ctl]

set_property PACKAGE_PIN J1 [get_ports j10a_rgmii_txc]
set_property IOSTANDARD LVCMOS18 [get_ports j10a_rgmii_txc]

set_property PACKAGE_PIN U9 [get_ports {j10a_rgmii_txd[0]}]
set_property IOSTANDARD LVCMOS18 [get_ports {j10a_rgmii_txd[0]}]

set_property PACKAGE_PIN V9 [get_ports {j10a_rgmii_txd[1]}]
set_property IOSTANDARD LVCMOS18 [get_ports {j10a_rgmii_txd[1]}]

set_property PACKAGE_PIN U8 [get_ports {j10a_rgmii_txd[2]}]
set_property IOSTANDARD LVCMOS18 [get_ports {j10a_rgmii_txd[2]}]

set_property PACKAGE_PIN V8 [get_ports {j10a_rgmii_txd[3]}]
set_property IOSTANDARD LVCMOS18 [get_ports {j10a_rgmii_txd[3]}]


# J10A RGMII receive
set_property PACKAGE_PIN H3 [get_ports j10a_rgmii_rx_ctl]
set_property IOSTANDARD LVCMOS18 [get_ports j10a_rgmii_rx_ctl]

set_property PACKAGE_PIN K4 [get_ports j10a_rgmii_rxc]
set_property IOSTANDARD LVCMOS18 [get_ports j10a_rgmii_rxc]

set_property PACKAGE_PIN H1 [get_ports {j10a_rgmii_rxd[0]}]
set_property IOSTANDARD LVCMOS18 [get_ports {j10a_rgmii_rxd[0]}]

set_property PACKAGE_PIN K2 [get_ports {j10a_rgmii_rxd[1]}]
set_property IOSTANDARD LVCMOS18 [get_ports {j10a_rgmii_rxd[1]}]

set_property PACKAGE_PIN J2 [get_ports {j10a_rgmii_rxd[2]}]
set_property IOSTANDARD LVCMOS18 [get_ports {j10a_rgmii_rxd[2]}]

set_property PACKAGE_PIN H4 [get_ports {j10a_rgmii_rxd[3]}]
set_property IOSTANDARD LVCMOS18 [get_ports {j10a_rgmii_rxd[3]}]


# ============================================================
# 3. J10B - PHY ADDRESS 2 - HPA
# ============================================================

# PHY management
set_property PACKAGE_PIN G3 [get_ports j10b_mdc]
set_property IOSTANDARD LVCMOS18 [get_ports j10b_mdc]

set_property PACKAGE_PIN F3 [get_ports j10b_mdio]
set_property IOSTANDARD LVCMOS18 [get_ports j10b_mdio]

set_property PACKAGE_PIN B1 [get_ports j10b_phy_reset_n]
set_property IOSTANDARD LVCMOS18 [get_ports j10b_phy_reset_n]


# J10B RGMII transmit
set_property PACKAGE_PIN F1 [get_ports j10b_rgmii_tx_ctl]
set_property IOSTANDARD LVCMOS18 [get_ports j10b_rgmii_tx_ctl]

set_property PACKAGE_PIN A2 [get_ports j10b_rgmii_txc]
set_property IOSTANDARD LVCMOS18 [get_ports j10b_rgmii_txc]

set_property PACKAGE_PIN E1 [get_ports {j10b_rgmii_txd[0]}]
set_property IOSTANDARD LVCMOS18 [get_ports {j10b_rgmii_txd[0]}]

set_property PACKAGE_PIN D1 [get_ports {j10b_rgmii_txd[1]}]
set_property IOSTANDARD LVCMOS18 [get_ports {j10b_rgmii_txd[1]}]

set_property PACKAGE_PIN F2 [get_ports {j10b_rgmii_txd[2]}]
set_property IOSTANDARD LVCMOS18 [get_ports {j10b_rgmii_txd[2]}]

set_property PACKAGE_PIN E2 [get_ports {j10b_rgmii_txd[3]}]
set_property IOSTANDARD LVCMOS18 [get_ports {j10b_rgmii_txd[3]}]


# J10B RGMII receive
set_property PACKAGE_PIN A4 [get_ports j10b_rgmii_rx_ctl]
set_property IOSTANDARD LVCMOS18 [get_ports j10b_rgmii_rx_ctl]

set_property PACKAGE_PIN D4 [get_ports j10b_rgmii_rxc]
set_property IOSTANDARD LVCMOS18 [get_ports j10b_rgmii_rxc]

set_property PACKAGE_PIN A1 [get_ports {j10b_rgmii_rxd[0]}]
set_property IOSTANDARD LVCMOS18 [get_ports {j10b_rgmii_rxd[0]}]

set_property PACKAGE_PIN B3 [get_ports {j10b_rgmii_rxd[1]}]
set_property IOSTANDARD LVCMOS18 [get_ports {j10b_rgmii_rxd[1]}]

set_property PACKAGE_PIN A3 [get_ports {j10b_rgmii_rxd[2]}]
set_property IOSTANDARD LVCMOS18 [get_ports {j10b_rgmii_rxd[2]}]

set_property PACKAGE_PIN B4 [get_ports {j10b_rgmii_rxd[3]}]
set_property IOSTANDARD LVCMOS18 [get_ports {j10b_rgmii_rxd[3]}]


# ============================================================
# 4. TIMING NOTES
# ============================================================

# The 125 MHz and 333.333 MHz clocks must be derived from
# the single 25 MHz primary clock by the Clock Wizard.
#
# J10A/J10B receive clocks are independently sourced from
# their Ethernet PHYs.
#
# Keep the vendor TEMAC RGMII timing constraints enabled.
# Do not define replacement clocks over their clock trees.
#
# Do not globally disable timing between related clocks.
#
# Verify input/output DDR timing, PHY clock delays,
# CDC synchronization and unconstrained paths before
# programming the new dual-TEMAC bitstream.

# ============================================================
# END OF HFT v0.3.3 BOARD XDC
# ============================================================
# PHY A ready: 25 MHz to J10B RX

# PHY B ready: 25 MHz to J10B RX

# J10B RX ready: RX clock to 125 MHz

set_property DONT_TOUCH false [get_nets idelay_ready]
set_false_path -from [get_cells -quiet a_ready_src_reg] -to [get_pins -quiet a_ready_meta_reg/D]
set_false_path -from [get_cells -quiet b_ready_src_reg] -to [get_pins -quiet b_ready_meta_reg/D]
set_false_path -from [get_cells -quiet {u_app_rx_release/pipe_reg[3]}] -to [get_pins -quiet u_application/u_app/u_gate/mac_b_meta_reg/D]

set_property C_CLK_INPUT_FREQ_HZ 300000000 [get_debug_cores dbg_hub]
set_property C_ENABLE_CLK_DIVIDER false [get_debug_cores dbg_hub]
set_property C_USER_SCAN_CHAIN 1 [get_debug_cores dbg_hub]
connect_debug_port dbg_hub/clk [get_nets clk_25mhz_IBUF_BUFG]
