cd [file dirname [info script]]
set_param general.maxThreads 8
create_project -in_memory -part {xcu280-fsvh2892-2L-e}
read_verilog -sv {rtl/b0002_10_hybrid_top.sv}
read_verilog -sv {rtl/cp_indexed_readout.sv}
read_verilog -sv {rtl/cp_operand_broadcast.sv}
read_verilog -sv {rtl/cp_p3_stereo_spatial_readout.sv}
read_verilog -sv {rtl/cp_p4_hybrid_bank.sv}
read_verilog -sv {rtl/cp_p4_hybrid_gemm.sv}
read_verilog -sv {rtl/cp_p4_hybrid_gemv.sv}
read_verilog -sv {rtl/cp_p4_hybrid_row.sv}
read_verilog -sv {rtl/cp_systolic_skew.sv}
read_verilog -sv {rtl/cp_wave_mac.sv}
read_verilog -sv {rtl/cp_wave_stereo_engine.sv}
synth_design -top {b0002_10_hybrid_top} -part {xcu280-fsvh2892-2L-e} -mode out_of_context
if {[llength [get_clocks -quiet]] == 0} {create_clock -name primary -period {4.0} [get_ports {clk}]}
report_utilization -file synthesis_utilization.rpt
set npu_util_file [open synthesis_utilization.rpt r]
set npu_util_text [read $npu_util_file]
close $npu_util_file
if {![regexp -line {\|\s*(DSPs|DSP48E[12])\s*\|\s*([0-9,]+)\s*\|} $npu_util_text -> npu_dsp_label npu_dsp_raw]} {error "NPU_REPORT_MISSING_DSP_COUNT: synthesis utilization is incomplete"}
set npu_synth_dsp_count [string map {, ""} $npu_dsp_raw]
if {$npu_synth_dsp_count < 3277} {error "NPU_DATAPATH_INTEGRITY: synthesized DSP count $npu_synth_dsp_count below required minimum 3277; repair real datapath observability/control"}
if {$npu_synth_dsp_count != 4096} {error "MAC_MAPPING: expected 4096 DSPs, got $npu_synth_dsp_count"}
opt_design
place_design
phys_opt_design
report_timing_summary -report_unconstrained -file pre_route_timing_summary.rpt
report_timing -max_paths 10 -path_type full_clock_expanded -file pre_route_critical_paths.rpt
report_utilization -file pre_route_utilization.rpt
report_utilization -hierarchical -file pre_route_hierarchy.rpt
catch {report_utilization -slr -file pre_route_slr_utilization.rpt}
catch {report_high_fanout_nets -max_nets 50 -file pre_route_high_fanout.rpt}
write_checkpoint -force pre_route.dcp
route_design
report_route_status -file route_status.rpt
report_utilization -file utilization.rpt
report_timing_summary -report_unconstrained -file timing_summary.rpt
report_timing -max_paths 10 -path_type full_clock_expanded -file critical_paths.rpt
report_power -file power.rpt
report_drc -file drc.rpt
set critical_drc_count 0
foreach violation [get_drc_violations] {set severity [get_property SEVERITY $violation]; if {[string equal -nocase $severity "Error"] || [string equal -nocase $severity "Critical Warning"]} {incr critical_drc_count}}
write_checkpoint -force implemented.dcp
set f [open timing.tsv w]
puts $f "vivado_version	[version -short]"
puts $f "clock_count	[llength [get_clocks]]"
puts $f "routed_fully	[report_route_status -boolean_check ROUTED_FULLY]"
puts $f "routing_errors	[report_route_status -boolean_check ERRORS_IN_ROUTES]"
puts $f "critical_drc_count	$critical_drc_count"
set setup [get_timing_paths -delay_type max -max_paths 1]
set hold [get_timing_paths -delay_type min -max_paths 1]
if {[llength $setup] != 1 || [llength $hold] != 1} {error "Missing constrained timing paths"}
puts $f "wns_ns	[get_property SLACK $setup]"
puts $f "whs_ns	[get_property SLACK $hold]"
puts $f "critical_path_delay_ns	[get_property DATAPATH_DELAY $setup]"
close $f
set f [open completed.marker w]
puts $f "VIVADO_OOC_COMPLETE"
close $f
