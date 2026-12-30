set_param general.maxThreads 6
open_checkpoint {/home/alex/Documents/ppa-guidance-study-20261201/comp-pipe-20261218/runs/b0001-04-stereo/consumer-local-codex-r03/physical/implemented.dcp}
set ff [open paths.tsv w]
puts $ff [join {slack delay logic route levels source destination} "\t"]
set paths [get_timing_paths -delay_type max -max_paths 10000 -nworst 1]
report_property [lindex $paths 0]
foreach p $paths {
    puts $ff [join [list [get_property SLACK $p] [get_property DATAPATH_DELAY $p] [get_property DATAPATH_LOGIC_DELAY $p] [get_property DATAPATH_NET_DELAY $p] [get_property LOGIC_LEVELS $p] [get_property STARTPOINT_PIN $p] [get_property ENDPOINT_PIN $p]] "\t"]
}
close $ff
report_timing -delay_type max -slack_lesser_than 0.0 -max_paths 1000 -nworst 1 -path_type full_clock_expanded -file setup_misses.rpt
set dsps [get_cells -quiet -hier -filter {REF_NAME == DSP_OUTPUT || REF_NAME == DSP_A_B_DATA || REF_NAME == DSP48E2}]
set rds [get_cells -quiet -hier -filter {REF_NAME =~ FD* && NAME =~ *lookup*}]
puts "GROUPS [llength $dsps] dsp spans [llength $rds] readout registers"
proc group_timing {tag args} {
 if {[catch {
    set p [get_timing_paths -quiet -delay_type max -max_paths 1 {*}$args]
    if {[llength $p]} {
       puts "FAMILY $tag [get_property SLACK $p] [get_property STARTPOINT_PIN $p] [get_property ENDPOINT_PIN $p]"
       report_timing -quiet -delay_type max -max_paths 5 -nworst 1 -path_type full_clock_expanded -file group_$tag.rpt {*}$args
    } else {puts "NO PATHS $tag"}
 } e]} {puts "Skipping $tag on $e"}
}
if {[llength $rds]} {group_timing readout -to $rds}
if {[llength $dsps]} {
  foreach {tag filt} {rstp {REF_PIN_NAME == RSTP} cep {REF_PIN_NAME == CEP} operand_ce {REF_PIN_NAME =~ CEA* || REF_PIN_NAME =~ CEB*} dsp_data {REF_PIN_NAME =~ A* || REF_PIN_NAME =~ B*}} {
   if {[catch {
     set pins [get_pins -quiet -of_objects $dsps -filter $filt]
     puts "PIN GROUP $tag [llength $pins]"
     if {[llength $pins]} {group_timing $tag -to $pins}
   } e]} {puts "Skipping $tag on $e"}
  }
}
close_design
