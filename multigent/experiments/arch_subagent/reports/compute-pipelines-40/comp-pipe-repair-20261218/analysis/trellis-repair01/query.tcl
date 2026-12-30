set_param general.maxThreads 4
open_checkpoint {/home/alex/Documents/ppa-guidance-study-20261201/comp-pipe-repair-20261218/runs/n12-08-trellis-acs64/repair-01/physical/implemented.dcp}
set regs [get_cells -hier -filter {REF_NAME =~ FD*}]
set states [filter $regs {NAME =~ *state_q_reg*}]
set decisions [filter $regs {NAME =~ *decision_q_reg*}]
set costs [filter $regs {NAME =~ *costs_reg*}]
set inputctl [filter $regs {NAME !~ *replies/* && NAME !~ *state_q_reg* && NAME !~ *decision_q_reg* && NAME !~ *costs_reg*}]
set tail [get_cells -hier -filter {REF_NAME =~ RAM* && NAME =~ *replies/*}]
set fifoctl [filter $regs {NAME =~ *replies/* && NAME !~ *head_reg*}]
set wr [filter $fifoctl {NAME =~ *wr_ptr_reg*}]
set rd [filter $fifoctl {NAME =~ *rd_ptr_reg*}]
set head [filter $regs {NAME =~ *replies/*head_reg*}]
set names [open groups.txt w]
foreach group {regs states decisions costs inputctl tail fifoctl wr rd head} {
  set items [set $group]
  puts $names "$group [llength $items] [lrange $items 0 4]"
}
close $names
proc timinggroup {name args} {
    if {[catch {
        set p [get_timing_paths -quiet -delay_type max -max_paths 1 {*}$args]
        if {[llength $p]} {
            puts "FAMILY $name [get_property SLACK $p] [get_property STARTPOINT_PIN $p] [get_property ENDPOINT_PIN $p]"
            report_timing -quiet -delay_type max -max_paths 3 -path_type full_clock_expanded -file $name.rpt {*}$args
        } else {puts "NO PATHS $name"}
    } msg]} {puts "QUERY ERROR $name $msg"}
}
timinggroup recurrence -from $states -to $states
timinggroup decisions -from $states -to $decisions
timinggroup cost_metric -from $costs -to $states
timinggroup cost_decision -from $costs -to $decisions
timinggroup input_control -from $inputctl -to $states
timinggroup response_write -from $wr -to $tail
timinggroup response_read -from $rd -to $head
timinggroup data_to_head -from $states -to $head
timinggroup data_to_tail -from $states -to $tail
timinggroup fifo_control -from $fifoctl -to $head
timinggroup out_ready -from [get_ports out_ready]
timinggroup input_to_reg -from [get_ports -filter {DIRECTION == IN && NAME != clk}]
timinggroup out_data -to [get_ports -filter {DIRECTION == OUT}]
set f [open endpoints.tsv w]
puts $f "slack_ns\tstart_pin\tend_pin\tdelay_ns\tlevels"
set paths [get_timing_paths -quiet -delay_type max -max_paths 24000 -nworst 1 -slack_lesser_than 0.600]
puts "ENDPOINTS [llength $paths]"
foreach p $paths {
    puts $f "[get_property SLACK $p]\t[get_property STARTPOINT_PIN $p]\t[get_property ENDPOINT_PIN $p]\t[get_property DATAPATH_DELAY $p]\t[get_property LOGIC_LEVELS $p]"
}
close $f
set wfo [open write_fanout.tsv w]
foreach c $wr {set q [get_pins -of_objects $c -filter {REF_PIN_NAME == Q}]; set net [get_nets -of_objects $q]; puts $wfo "$c\t[get_property FLAT_PIN_COUNT $net]"}
close $wfo
close_design
