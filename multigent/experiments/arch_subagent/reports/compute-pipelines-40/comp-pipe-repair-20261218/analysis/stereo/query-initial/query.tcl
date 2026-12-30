set_param general.maxThreads 4
open_checkpoint {/home/alex/Documents/ppa-guidance-study-20261201/comp-pipe-20261218/runs/b0001-04-stereo/consumer-local-codex-r03/physical/implemented.dcp}
set ff [open paths.tsv w]
puts $ff [join {slack delay logic route levels source destination} "\t"]
set paths [get_timing_paths -delay_type max -max_paths 10000 -nworst 1]
report_property [lindex $paths 0]
foreach p $paths {
    puts $ff [join [list [get_property SLACK $p] [get_property DATAPATH_DELAY $p] [get_property LOGIC_DELAY $p] [get_property ROUTE_DELAY $p] [get_property LOGIC_LEVELS $p] [get_property STARTPOINT_PIN $p] [get_property ENDPOINT_PIN $p]] "\t"]
}
close $ff
report_timing -delay_type max -slack_lesser_than 0.0 -max_paths 1000 -nworst 1 -path_type full_clock_expanded -file setup_misses.rpt
foreach {tag pat} {rstp */RSTP cep */CEP operand_ce */CE[A-B][12] DSPdata */A\[* readout *lookup*} {
 if {[catch {
   set pins [get_pins -hier -quiet -filter "NAME =~ $pat"]
   puts "GROUP $tag [llength $pins]"
   if {[llength $pins]} {report_timing -delay_type max -to $pins -max_paths 5 -nworst 1 -path_type full_clock_expanded -file group_$tag.rpt}
 } e]} {puts "skipping $tag on $e"}
}
close_design
