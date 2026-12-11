# Project-specific V050R1 PHY B TXC ODELAY micro-adjustment.
# Must be evaluated in implementation ONLY, processing order LATE.
# Based on postroute STA trial; independently verify board-level RGMII margin.
set_property DELAY_VALUE 900 [get_cells {u_mac_b/inst/rgmii_interface/delay_rgmii_tx_clk}]
