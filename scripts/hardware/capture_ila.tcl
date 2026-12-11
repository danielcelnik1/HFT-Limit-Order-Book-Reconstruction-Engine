# Newly authored diagnostic helper, not the original benchmark capture procedure.
# Source with Hardware Manager connected and the correct bitstream/LTX already loaded.
# No FPGA programming, VIO updates, or link traffic configuration.
set hft_hw_repo [file normalize [file join [file dirname [info script]] ../..]]
proc hft_ila_inventory {} {
    set dev [current_hw_device]
    foreach ila [get_hw_ilas -of_objects $dev] {
        puts "$ila : [get_property CELL_NAME $ila]"
        foreach probe [get_hw_probes -of_objects $ila] { puts "    $probe" }
    }
}
proc hft_capture_ila {instance} {
    global hft_hw_repo
    set dev [current_hw_device]
    if {[get_property PARAM.FREQUENCY [current_hw_target]] != 2000000} {
        error "Set KR260 JTAG to 2 MHz in Hardware Manager before capture"
    }
    set matches {}
    foreach ila [get_hw_ilas -of_objects $dev] {
        if {[lindex [split [get_property CELL_NAME $ila] /] end] eq $instance} { lappend matches $ila }
    }
    if {[llength $matches] != 1} { error "Expected exactly one matching ILA: $instance" }
    set ila [lindex $matches 0]
    set out [file join $hft_hw_repo build captures_[clock format [clock seconds] -format %Y%m%d_%H%M%S]]
    file mkdir $out
    set path [file join $out ${instance}.csv]
    if {[file exists $path]} { error "Capture already exists: $path" }
    run_hw_ila -trigger_now $ila
    wait_on_hw_ila -timeout 1 $ila
    set data [upload_hw_ila_data $ila]
    write_hw_ila_data -csv_file $path $data
    puts "Immediate diagnostic capture: $path"
    return $path
}
puts "Use hft_ila_inventory or hft_capture_ila u_ila_perf. Immediate captures do not replace sustained-load benchmarking."
