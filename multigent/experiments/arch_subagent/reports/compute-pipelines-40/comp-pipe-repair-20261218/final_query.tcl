set_param general.maxThreads 6
open_checkpoint [lindex $argv 0]
set regs [get_cells -quiet -hier -filter {REF_NAME =~ FD*}]
set dsps [get_cells -quiet -hier -filter {REF_NAME == DSP_OUTPUT || REF_NAME == DSP_A_B_DATA || REF_NAME == DSP_ALU}]
set rds [filter $regs {NAME =~ *lookup* || NAME =~ *stage0* || NAME =~ *rsp_pipe*}]
set sources [filter $regs {NAME =~ *busy_reg* || NAME =~ *state_q_reg*}]
set waves [filter $regs {NAME =~ *clear_wave_reg* || NAME =~ *clear_pending_q_reg* || NAME =~ *clear_row_q_reg*}]
set brams [get_cells -quiet -hier -filter {REF_NAME =~ RAMB*}]
puts "Groups: [llength $regs] regs, [llength $dsps] DSP parts, [llength $rds] readout, [llength $sources] controls, [llength $waves] clears, [llength $brams] RAMs"
proc family {tag args} {
 if {[catch {
   set p [get_timing_paths -quiet -delay_type max -max_paths 1 {*}$args]
   if {[llength $p]} {
       puts "FAMILY $tag [get_property SLACK $p] [get_property STARTPOINT_PIN $p] [get_property ENDPOINT_PIN $p]"
       report_timing -quiet -delay_type max -max_paths 3 -nworst 1 -path_type full_clock_expanded -file $tag.rpt {*}$args
   } else {puts "No timed paths for $tag"}
 } e]} {puts "Skip $tag: $e"}
}
if {[llength $waves]} {family clear -from $waves}
if {[llength $rds]} {family readout -to $rds}
if {[llength $sources]} {family control -from $sources}
if {[llength $brams]} {family to_memory -to $brams}
foreach {tag pat} {rstp {REF_PIN_NAME == RSTP} cep {REF_PIN_NAME == CEP} opmode {REF_PIN_NAME =~ OPMODE*} data {REF_PIN_NAME =~ A* || REF_PIN_NAME =~ B*}} {
 if {[catch {
   set pins [get_pins -quiet -of_objects $dsps -filter $pat]
   if {[llength $pins]} {family $tag -to $pins}
 } e]} {puts "Skipping $tag on $e"}
}
set ff [open paths.tsv w]
puts $ff [join {slack delay logic route levels source destination} "\t"]
foreach p [get_timing_paths -delay_type max -max_paths 10000 -nworst 1 -slack_lesser_than 0.25] {
    puts $ff [join [list [get_property SLACK $p] [get_property DATAPATH_DELAY $p] [get_property DATAPATH_LOGIC_DELAY $p] [get_property DATAPATH_NET_DELAY $p] [get_property LOGIC_LEVELS $p] [get_property STARTPOINT_PIN $p] [get_property ENDPOINT_PIN $p]] "\t"]
}
close $ff
close_design
