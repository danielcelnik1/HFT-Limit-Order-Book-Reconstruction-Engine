# Newly authored runner. Source from a Vivado 2024.1 Tcl console with no project open.
# Set ::hft_selection to a list of test IDs, or leave unset for a lean regression.
# Set ::hft_allow_review 1 explicitly to try historical pairings flagged for review.
set hft_repo [file normalize [file join [file dirname [info script]] ../..]]
source [file join $hft_repo scripts simulation test_catalog.tcl]
if {![info exists ::hft_selection]} {
    set ::hft_selection {tb_hft_v049cr1_predecode_equivalence tb_hft_v049c_order_capacity tb_hft_v049b_fastpath tb_hft_v049a2b_frame_store tb_hft_v049a1_fifo_equivalence tb_hft_v049c_order_chain tb_hft_v049b_full_levels tb_hft_v048r2_perf_monitor tb_hft_v044_latency_monitor}
}
if {$::hft_selection eq {all}} { set ::hft_selection [dict keys $hft_tests] }
if {[llength [get_projects -quiet]]} { error "Close current project before running isolated tests" }
foreach id $::hft_selection {
    if {![dict exists $hft_tests $id]} { error "Unknown test ID: $id" }
    if {[dict get $hft_tests $id status] eq "review" && (![info exists ::hft_allow_review] || !$::hft_allow_review)} { error "Historical pairing needs review: $id. See testbenches/catalog.csv" }
}
set out [file join $hft_repo build regression_[clock format [clock seconds] -format %Y%m%d_%H%M%S]]
if {[file exists $out]} { error "Output exists: $out" }
file mkdir $out
set summary [open [file join $out summary.csv] w]
puts $summary "test_id,status,detail"
foreach id $::hft_selection {
    set t [dict get $hft_tests $id]
    set dir [file join $out $id]
    puts "Running $id"
    set rc [catch {
        create_project test $dir -part xck26-sfvc784-2LV-c
        set_property target_simulator XSim [current_project]
        foreach rel [dict get $t files] {
            set p [file join $hft_repo $rel]
            if {![file isfile $p]} { error "Missing $p" }
            add_files -fileset sim_1 -norecurse $p
            set_property file_type {VHDL 2008} [get_files -of_objects [get_filesets sim_1] $p]
        }
        set_property top [dict get $t top] [get_filesets sim_1]
        set_property xsim.simulate.runtime 20ms [get_filesets sim_1]
        update_compile_order -fileset sim_1
        launch_simulation -simset sim_1 -mode behavioral
        close_sim
        set log [file join $dir test.sim sim_1 behav xsim simulate.log]
        if {![file isfile $log]} { error "Missing simulation log" }
        set fh [open $log r]; set contents [read $fh]; close $fh
        if {[string first [dict get $t marker] $contents] < 0} { error "Expected PASS marker absent" }
        if {[regexp -nocase {(^|\n)\s*(ERROR:|FAILURE:|FATAL:)} $contents]} { error "Failure in simulation log" }
    } message]
    catch {close_sim}
    catch {close_project}
    if {$rc} {
        puts $summary "$id,FAIL,inspect test directory"; close $summary
        error "$id failed: $message. Logs: $dir"
    }
    puts $summary "$id,PASS,expected marker observed"; flush $summary
}
close $summary
puts "All selected tests passed: $out"
