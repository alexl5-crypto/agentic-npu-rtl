# Read-only physical evidence. Run after place/phys_opt and before route.
set local_report [open "pre_route_local_registers.tsv" w]
puts $local_report "cell\tplaced_site"
set local_patterns {.*(g_control_tile|gen_control_col|gen_diagonal|g_weight_load).*_reg.*}
set local_registers [get_cells -quiet -hierarchical -regexp -filter {REF_NAME =~ FD*} $local_patterns]
foreach reg $local_registers {
    puts $local_report "[get_property NAME $reg]\t[get_property LOC $reg]"
}
close $local_report
puts "CONSUMER_LOCAL placed_receiver_registers=[llength $local_registers]"
if {[catch {report_high_fanout_nets -max_nets 64 -timing -file pre_route_high_fanout.rpt} reason]} {
    puts "CONSUMER_LOCAL high-fanout report unavailable: $reason"
}
