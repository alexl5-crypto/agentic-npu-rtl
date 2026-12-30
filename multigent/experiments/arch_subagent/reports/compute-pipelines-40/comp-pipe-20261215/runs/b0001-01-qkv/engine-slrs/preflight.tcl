cd [file dirname [info script]]
set_param general.maxThreads 2
open_checkpoint ../fixed-source/physical/synthesized.dcp
source physical/engine-slrs.tcl
qkv_constrain_engine_placement
puts "QKV_SLR_PREFLIGHT_PASS"
