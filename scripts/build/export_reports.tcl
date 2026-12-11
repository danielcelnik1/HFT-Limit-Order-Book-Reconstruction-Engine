# Newly authored report export. Requires an already-open routed design.
# No run launch, XDC modifications, or FPGA programming.
set repo [file normalize [file join [file dirname [info script]] ../..]]
if {[catch {current_design} d] || $d eq ""} { error "Open implemented design first" }
set out [file join $repo build reports_[clock format [clock seconds] -format %Y%m%d_%H%M%S]]
if {[file exists $out]} { error "Output directory exists: $out" }
file mkdir $out
report_timing_summary -file [file join $out timing_summary.rpt]
report_utilization -hierarchical -file [file join $out utilization.rpt]
report_clock_interaction -file [file join $out clock_interaction.rpt]
report_cdc -file [file join $out cdc.rpt]
report_methodology -file [file join $out methodology.rpt]
report_drc -file [file join $out drc.rpt]
report_compile_order -constraints -file [file join $out constraint_order.rpt]
puts "Reports: $out"
