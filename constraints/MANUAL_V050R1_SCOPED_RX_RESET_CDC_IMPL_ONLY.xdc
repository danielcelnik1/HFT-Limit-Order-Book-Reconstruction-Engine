# HFT V050R1 candidate: FOR MANUAL REVIEW / MANUAL IMPORT ONLY.
# Do not source as Tcl before reviewing RTL and this file.
# No clock-wide false paths, no replacement PHY clocks, no DDR change.
# From the single 125 MHz global MAC reset register to the asynchronous
# CLR pins of the 4-stage RX reset-release synchronizers on PHY A and PHY B.
# Synchronizer recovery/removal on CLR is intentionally not timed between
# unrelated clocks; *local* D/Q synchronization paths remain timed.
# The separately synchronized TEMAC internal reset chains already have
# vendor IP exceptions and are deliberately NOT covered by this file.
# Prerequisite: install V050R1 application reset gate (see README).
# Expected: exactly 1 source cell and exactly 8 destination pins.

set_false_path -from [get_cells -quiet {u_mac_reset_release/pipe_reg[3]}] -to [get_pins -quiet {
  u_mac_a_rx_release/pipe_reg[0]/CLR
  u_mac_a_rx_release/pipe_reg[1]/CLR
  u_mac_a_rx_release/pipe_reg[2]/CLR
  u_mac_a_rx_release/pipe_reg[3]/CLR
  u_mac_b_rx_release/pipe_reg[0]/CLR
  u_mac_b_rx_release/pipe_reg[1]/CLR
  u_mac_b_rx_release/pipe_reg[2]/CLR
  u_mac_b_rx_release/pipe_reg[3]/CLR
}]
