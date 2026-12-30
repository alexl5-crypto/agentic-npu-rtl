cd [file dirname [info script]]
set_param general.maxThreads 8
create_project -in_memory -part {xcu280-fsvh2892-2L-e}
read_verilog -sv {rtl/b0001_01_qkv_top.sv}
read_verilog -sv {rtl/cp_credit_sink.sv}
read_verilog -sv {rtl/cp_indexed_readout.sv}
read_verilog -sv {rtl/cp_systolic_skew.sv}
read_verilog -sv {rtl/qkv_gemm_engine.sv}
read_verilog -sv {rtl/readout_arbiter.sv}
read_verilog -sv {rtl/systolic_int16_pe.sv}
synth_design -top {b0001_01_qkv_top} -part {xcu280-fsvh2892-2L-e} -mode out_of_context
if {[llength [get_clocks -quiet]] == 0} {create_clock -name primary -period {4.0} [get_ports {clk}]}
report_utilization -file synthesis_utilization.rpt
report_timing_summary -report_unconstrained -file synthesis_timing_summary.rpt
report_utilization -hierarchical -file synthesis_hierarchical_utilization.rpt
report_control_sets -file synthesis_control_sets.rpt
write_checkpoint -force synthesized.dcp
set npu_util_file [open synthesis_utilization.rpt r]
set npu_util_text [read $npu_util_file]
close $npu_util_file
if {![regexp -line {\|\s*(DSPs|DSP48E[12])\s*\|\s*([0-9,]+)\s*\|} $npu_util_text -> npu_dsp_label npu_dsp_raw]} {error "NPU_REPORT_MISSING_DSP_COUNT: synthesis utilization is incomplete"}
set npu_synth_dsp_count [string map {, ""} $npu_dsp_raw]
if {$npu_synth_dsp_count < 3687} {error "NPU_DATAPATH_INTEGRITY: synthesized DSP count $npu_synth_dsp_count below required minimum 3687; repair real datapath observability/control"}
opt_design
source engine-slrs.tcl
qkv_constrain_engine_placement
place_design
phys_opt_design
qkv_check_engine_placement
report_timing_summary -report_unconstrained -file pre_route_timing_summary.rpt
report_timing -max_paths 10 -path_type full_clock_expanded -file pre_route_critical_paths.rpt
report_utilization -file pre_route_utilization.rpt
write_checkpoint -force placed.dcp
source consumer-local-pre-route.tcl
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
