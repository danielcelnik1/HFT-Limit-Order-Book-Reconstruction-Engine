 
# V050: Restore rising-edge RGMII TX DDR timing checks.
# These values reproduce the existing AMD TEMAC timing model.
# Final physical-board timing signoff is still required.

set_output_delay -clock [get_clocks {u_mac_a/inst_rgmii_tx_clk}] -max 0.55 -add_delay [get_ports {j10a_rgmii_txd[*] j10a_rgmii_tx_ctl}]

set_output_delay -clock [get_clocks {u_mac_a/inst_rgmii_tx_clk}] -min -0.70 -add_delay [get_ports {j10a_rgmii_txd[*] j10a_rgmii_tx_ctl}]

set_output_delay -clock [get_clocks {u_mac_b/inst_rgmii_tx_clk}] -max 0.55 -add_delay [get_ports {j10b_rgmii_txd[*] j10b_rgmii_tx_ctl}]

set_output_delay -clock [get_clocks {u_mac_b/inst_rgmii_tx_clk}] -min -0.70 -add_delay [get_ports {j10b_rgmii_txd[*] j10b_rgmii_tx_ctl}]
