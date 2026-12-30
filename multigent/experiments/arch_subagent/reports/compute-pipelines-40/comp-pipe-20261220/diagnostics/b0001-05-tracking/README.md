# Batch 1 tracking control passed

The archived no-block control and the new block design passed the same independent, full-size Verilator test. The test checked both 48 × 48 engines at K = 64, all 4,608 result coordinates, 4,625 legal replies and 278 cycles of output stalls. It also exercised a new start alongside a read, mid-compute reset, idle-engine loading and sticky errors. Both designs asserted completion after 161 clocks and delivered a legal response 9 clocks after accepting its request.

The original [engine](rtl/gemm_engine.sv) already compensates for the time operands spend moving through the grid. In the address-generation loops, row r reads A at step − r and column c reads B at step − c. The boundary logic supplies zeros outside each lane's valid window. Both inputs therefore reach PE (r,c) with the same depth index. No control repair is needed.

The [archive and source hashes](source-check.json), [simulation log](functional/run.log) and [verification receipt](verification.json) record this diagnostic. The archived Vivado WNS was −0.572 ns. This test adds a functional check for the archived RTL, with no new physical build.
