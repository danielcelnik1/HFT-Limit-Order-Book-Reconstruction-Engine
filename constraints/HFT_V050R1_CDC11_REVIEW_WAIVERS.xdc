# HFT V050R1: FOUR EXACT CDC-11 WAIVER RECORDS ONLY.
# User requested guarded automatic XDC import instead of manual import.
# This XDC only creates CDC waiver records; it does NOT change hardware,
# timing exceptions, clocks, I/O delays, or guarantee CDC safety.
# Four reset endpoints were identified in routed V050R1 and a local
# reset-interlock simulation passed. The simulation did NOT model all
# AMD TEMAC internal reset behavior; that evidence gap remains for final review.
# A waived critical warning does not establish a formally safe crossing.
# All procedural preflight/guard checks are in the companion .tcl installer,
# because the Vivado XDC parser supports only a restricted command subset.
# Synthesis use: disabled. Implementation use: enabled. Order: LATE.
create_waiver -type CDC -id {CDC-11} -user {HFT_V050R1_review} -description {PHY A vendor TEMAC internal asynchronous reset synchronizer; independently reset PHY A local release chain; a RX user datapath unused; reset-asserts asynchronously; interlock reviewed} -from [get_pins {u_mac_reset_release/pipe_reg[3]/C}] -to [get_pins {u_mac_a/inst/hft_v03_temac_j10a_core/sync_glbl_rstn_rx_clk/async_rst0_reg/CLR}]
create_waiver -type CDC -id {CDC-11} -user {HFT_V050R1_review} -description {PHY A local 4-stage ASYNC_REG release chain; synchronized release in PHY A RX clock; TEMAC has separate vendor reset chain; independent reset fanout reviewed} -from [get_pins {u_mac_reset_release/pipe_reg[3]/C}] -to [get_pins {u_mac_a_rx_release/pipe_reg[0]/CLR}]
create_waiver -type CDC -id {CDC-11} -user {HFT_V050R1_review} -description {PHY B vendor TEMAC internal reset synchronizer; application gating requires vendor rx_reset deassertion and local RX synchronizer; interlock test verified staggered release and vendor reassertion} -from [get_pins {u_mac_reset_release/pipe_reg[3]/C}] -to [get_pins {u_mac_b/inst/hft_v03_temac_j10b_core/sync_glbl_rstn_rx_clk/async_rst0_reg/CLR}]
create_waiver -type CDC -id {CDC-11} -user {HFT_V050R1_review} -description {PHY B local 4-stage ASYNC_REG release chain; app gate CLR driven from local B reset; interlock blocks until vendor reset, PHY readiness, and own release complete} -from [get_pins {u_mac_reset_release/pipe_reg[3]/C}] -to [get_pins {u_mac_b_rx_release/pipe_reg[0]/CLR}]
