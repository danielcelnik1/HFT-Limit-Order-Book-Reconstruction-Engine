# HFT v0.3.2 targeted recovery, invoked before place_design.
# Do not modify XDC or other MARK_DEBUG nets.
set ctrls [get_cells -quiet -hierarchical -filter {REF_NAME == IDELAYCTRL}]
if {[llength $ctrls] < 1} {
    error "HFT_V032: no IDELAYCTRL cells in optimized netlist"
}
set target_nets {}
foreach ctrl $ctrls {
    set ctrl_name [get_property NAME $ctrl]
    set rdy [get_pins -quiet "${ctrl_name}/RDY"]
    if {[llength $rdy] != 1} {
        error "HFT_V032: could not resolve one RDY pin on $ctrl_name"
    }
    set connected [get_nets -quiet -segments -of_objects $rdy]
    if {[llength $connected] < 1} {
        error "HFT_V032: no net connected to $ctrl_name/RDY"
    }
    foreach net $connected {
        if {[lsearch -exact $target_nets $net] < 0} {
            lappend target_nets $net
        }
    }
}
puts "HFT_V032: inspecting [llength $target_nets] IDELAYCTRL RDY net segment(s)"
foreach net $target_nets {
    set name [get_property NAME $net]
    set before [get_property DONT_TOUCH $net]
    set marked [get_property MARK_DEBUG $net]
    puts "HFT_V032: RDY net=$name DONT_TOUCH_before=$before MARK_DEBUG=$marked"
    set_property DONT_TOUCH false $net
    if {[get_property DONT_TOUCH $net]} {
        error "HFT_V032: DONT_TOUCH remains asserted on $name"
    }
    puts "HFT_V032: RDY net=$name DONT_TOUCH_after=false"
}
puts "HFT_V032: RDY-only DONT_TOUCH override complete before place_design"
