# Run in the Vivado 2024.1 Tcl console. Creates a new project only.
set repo [file normalize [file join [file dirname [info script]] ../..]]
set out [file join $repo build vivado]
if {[llength [get_projects -quiet]]} { error "Close the existing project first" }
if {[file exists $out]} { error "Build directory already exists: $out (rename or remove manually)" }
if {![string match 2024.1* [version -short]]} { puts "WARNING: original tool was Vivado 2024.1; IP compatibility must be checked" }
create_project HFT $out -part xck26-sfvc784-2LV-c
set board xilinx.com:kr260_som:part0:1.1
if {[llength [get_board_parts -quiet $board]] != 1} { error "Install the KR260 SOM board definition: $board" }
set_property board_part $board [current_project]
set_property target_language VHDL [current_project]
set_property simulator_language Mixed [current_project]
set_property target_simulator XSim [current_project]
proc hft_add_vhdl {repo fs paths} {
    foreach rel $paths {
        set p [file join $repo $rel]
        if {![file isfile $p]} { error "Missing $p" }
        add_files -fileset $fs -norecurse $p
        set obj [get_files -of_objects [get_filesets $fs] $p]
        if {[llength $obj] != 1} { error "Ambiguous source: $p" }
        set_property file_type {VHDL 2008} $obj
    }
}
hft_add_vhdl $repo sources_1 [list \
    {rtl/ethernet/hft_v02_mdio_clause22.vhd} \
    {rtl/monitoring/hft_v03_axis_telemetry.vhd} \
    {rtl/clocking_reset/hft_v033_link_enable.vhd} \
    {rtl/ethernet/hft_v033_mac_data_bridge.vhd} \
    {rtl/clocking_reset/hft_v033_reset_release.vhd} \
    {rtl/clocking_reset/hft_v034_idelayctrl_reset.vhd} \
    {rtl/monitoring/hft_v035_vio_dispatch.vhd} \
    {rtl/ethernet/hft_v036_eth_application.vhd} \
    {rtl/ethernet/hft_v036_phy_monitor.vhd} \
    {rtl/market_data/hft_v042_rom_pkg.vhd} \
    {rtl/order_book/hft_v043_atomic_delta.vhd} \
    {rtl/monitoring/hft_v044_latency_monitor.vhd} \
    {rtl/monitoring/hft_v045_bbo_snapshot_bank.vhd} \
    {rtl/feed_handler/hft_v045_ticker_to_locate.vhd} \
    {rtl/monitoring/hft_v046_bbo_event_log.vhd} \
    {rtl/market_data/hft_v047_recipe_rom.vhd} \
    {rtl/market_data/hft_v048r2_compressed_tx.vhd} \
    {rtl/monitoring/hft_v048r2_perf_monitor.vhd} \
    {rtl/feed_handler/hft_v049a2b_frame_store.vhd} \
    {rtl/order_book/hft_v049b_level_book.vhd} \
    {rtl/order_book/hft_v049c_feed_book.vhd} \
    {rtl/order_book/hft_v049c_order_index.vhd} \
    {rtl/feed_handler/hft_v049a2_stream_predecode.vhd} \
    {rtl/top/hft_v050_hft_top.vhd} \
    {rtl/clocking_reset/hft_v050_mac_reset_qualifier.vhd} \
    {rtl/clocking_reset/hft_v050_app_reset_gate.vhd} \
    {rtl/ethernet/hft_v01_axis_application.vhd} \
    {rtl/ethernet/hft_v01_frame_rx.vhd} \
    {rtl/ethernet/hft_v01_frame_tx.vhd} \
    {rtl/common/hft_v01_pkg.vhd}]
# Work on local IP copies; never regenerate output into tracked ip/.
foreach rel [list \
    {ip/hft_v031_clk125_ref333/hft_v031_clk125_ref333.xci} \
    {ip/hft_v033_ila_phy/hft_v033_ila_phy.xci} \
    {ip/hft_v033_ila_rx/hft_v033_ila_rx.xci} \
    {ip/hft_v033_ila_tx/hft_v033_ila_tx.xci} \
    {ip/hft_v035_vio_phy/hft_v035_vio_phy.xci} \
    {ip/hft_v03_temac_j10a/hft_v03_temac_j10a.xci} \
    {ip/hft_v03_temac_j10b/hft_v03_temac_j10b.xci}] {
    set src [file join $repo $rel]
    set dst [file join $out ip [file tail [file dirname $src]] [file tail $src]]
    file mkdir [file dirname $dst]
    file copy $src $dst
    read_ip $dst
}
if {[llength [get_ips]] != 7} { error "Expected seven IP definitions" }
generate_target all [get_ips]
# Original XPR explicitly disabled the clock wizard's generated XDC.
# Never proceed silently if it cannot be identified after generation.
set clk_xdc [get_files -all -quiet *hft_v031_clk125_ref333.xdc]
if {[llength $clk_xdc] != 1} { error "Locate the original clock wizard XDC in Vivado; disable only hft_v031_clk125_ref333.xdc as in the original project before building" }
set_property IS_ENABLED false $clk_xdc
proc hft_add_xdc {repo rel synth impl order} {
    set p [file join $repo $rel]
    add_files -fileset constrs_1 -norecurse $p
    set obj [get_files -of_objects [get_filesets constrs_1] $p]
    if {[llength $obj] != 1} { error "Ambiguous constraint: $p" }
    set_property USED_IN_SYNTHESIS $synth $obj
    set_property USED_IN_IMPLEMENTATION $impl $obj
    set_property PROCESSING_ORDER $order $obj
}
hft_add_xdc $repo {constraints/hft_v032_dual_temac_pins_MANUAL.xdc} 0 1 NORMAL
hft_add_xdc $repo {constraints/hft_v050_tx_ddr_late.xdc} 1 1 LATE
hft_add_xdc $repo {constraints/MANUAL_V050R1_SCOPED_RX_RESET_CDC_IMPL_ONLY.xdc} 0 1 NORMAL
hft_add_xdc $repo {constraints/HFT_V050R1_CDC11_REVIEW_WAIVERS.xdc} 0 1 LATE
hft_add_xdc $repo {constraints/HFT_V050R1_PHYB_TXC_DELAY_ECO.xdc} 0 1 LATE
set_property top hft_v050_hft_top [get_filesets sources_1]
set_property strategy {Vivado Synthesis Defaults} [get_runs synth_1]
set_property strategy {Vivado Implementation Defaults} [get_runs impl_1]
set_property STEPS.PLACE_DESIGN.TCL.PRE [file join $repo scripts/build/pre_place_allow_idelayctrl_rdy.tcl] [get_runs impl_1]
hft_add_vhdl $repo sim_1 [list \
    {testbenches/unit/tb_hft_v02_mdio.vhd} \
    {testbenches/unit/tb_hft_v03_axis_telemetry.vhd} \
    {testbenches/unit/tb_hft_v033_link_enable.vhd} \
    {testbenches/unit/tb_hft_v033_reset_release.vhd} \
    {testbenches/unit/tb_hft_v034_idelayctrl_reset.vhd} \
    {testbenches/unit/tb_hft_v035_vio_dispatch.vhd} \
    {testbenches/unit/tb_hft_v036_phy_autoconfig.vhd} \
    {testbenches/unit/tb_hft_v036_startup_gate.vhd} \
    {testbenches/unit/tb_hft_v01.vhd} \
    {testbenches/unit/hft_v043r3/tb_hft_v043_atomic_delta.vhd} \
    {testbenches/unit/tb_hft_v044_latency_monitor.vhd} \
    {testbenches/unit/tb_hft_v045_snapshot_bank.vhd} \
    {testbenches/unit/tb_hft_v045_ticker_map.vhd} \
    {testbenches/unit/tb_hft_v046_event_log.vhd} \
    {testbenches/unit/hft_v047r2/tb_hft_v047_recipe_rom.vhd} \
    {testbenches/unit/tb_hft_v048r2_perf_monitor.vhd} \
    {testbenches/stress/tb_hft_v048r2_tx_stress.vhd} \
    {testbenches/unit/tb_hft_v049a2_predecode.vhd} \
    {testbenches/unit/tb_hft_v049a2b_frame_store.vhd} \
    {testbenches/unit/tb_hft_v049b_fastpath.vhd} \
    {testbenches/stress/tb_hft_v049b_full_levels.vhd} \
    {testbenches/stress/tb_hft_v049c_order_capacity.vhd} \
    {testbenches/reference/hft_v049cr1/hft_v049cr1_reference_predecode.vhd} \
    {testbenches/equivalence/tb_hft_v049cr1_predecode_equivalence.vhd}]
set_property top tb_hft_v049cr1_predecode_equivalence [get_filesets sim_1]
update_compile_order -fileset sources_1
update_compile_order -fileset sim_1
puts "Project created: $out/HFT.xpr. Review IP status, constraint order, clock XDC disable and run settings before synthesis."
# No synthesis, implementation, or programming is launched.
