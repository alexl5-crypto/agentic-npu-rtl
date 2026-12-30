set_param general.maxThreads 4
foreach c {b0002-04-stereo b0001-04-stereo} {
  open_checkpoint [file normalize "../runs/$c/consumer-local-codex-r02/physical/implemented.dcp"]
  set nets [report_route_status -return_nets -route_type CONFLICTS]
  set out [open "$c.conflicts.txt" w]
  foreach signal $nets { puts $out [get_property NAME $signal] }
  close $out
  puts "DONE $c [llength $nets] conflicting nets"
  unset nets
  close_design
}
exit
