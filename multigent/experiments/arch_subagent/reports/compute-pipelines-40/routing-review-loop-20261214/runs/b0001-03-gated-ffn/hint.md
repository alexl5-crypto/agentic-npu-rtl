Begin with the exact legally routed 275 MHz reference RTL supplied as current source.
The 4x4 tree with 16-input leaves failed at congestion level 7, including 12,288 MUXF8s
and 49,152 sinks on each of two column bits. Keep the legal column-oriented topology.
Change only gemm_engine.sv. In always_ff, remove only the reset and read_stage0_v gated
writes to temporary read_row_reg. Capture read_row_comb for every column unconditionally
in its own posedge block with a local iteration variable. Keep the staged read metadata,
read_stage0_v, read_stage1_v, request snapshot cadence and all other statements unchanged.
The captured row is consumed only with read_stage1_v, so bubbled/reset payload is unobserved.
Keep result_selector, top, PE, operand loading, compute startup and arithmetic unchanged.
This case is a specific control-distribution variant of the prior legal routing repair.
