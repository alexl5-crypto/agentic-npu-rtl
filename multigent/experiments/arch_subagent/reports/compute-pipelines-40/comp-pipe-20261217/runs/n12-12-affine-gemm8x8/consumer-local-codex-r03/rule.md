# Consumer-local controls and automatic placement

Trace worst paths through the original RTL. Select matching compute pipelines or registered transport. Keep admission separate from local commits. Send operands and tags to local receivers, keep reductions pipelined and propagate valid alongside them. Preserve the public ports, arithmetic, legal startup and drain, ordered response and rate. Reserve output space on acceptance or use elastic boundaries. Use automatic placement without engine regions or site constraints. Match the archive clock and resource checks. Test the exact candidate against an independent arithmetic and protocol check before implementation.

## Conditional repair for this trial

Affine GEMM 8×8, local follow-up r03

Trigger
The 350 MHz r02 route has +0.130 ns setup margin but fails hold at 3,072 endpoints with −0.033 ns worst hold slack and −101.376 ns total hold slack. The representative path starts and ends inside DSP48E2_X20Y21 on macs row 0 column 0. DSP_ALU_INST/CLK launches into DSP_OUTPUT_INST/ALU_OUT[0]. The data delay is 0.133 ns with zero interconnect. Arrival is 0.163 ns against a 0.196 ns hold requirement, which includes the experiment’s 0.100 ns clock uncertainty. An external routing change cannot insert delay on this internal connection.

Vivado’s synthesis log identifies 64 inferred ((C:0x0) or P)+(A*B)' operations. It absorbed both product_q and sum_q into each DSP, using a registered mode to select fresh product or accumulator feedback. The endpoint count equals all 48 output bits across 64 DSPs and the total hold slack equals 3,072 × −0.033 ns. The saved timing summary shows one example in detail. This combination is the trigger for this experiment. A negative WNS, a long routed enable or an ordinary short routed hold path alone does not qualify.

Reference evidence
../consumer-local-codex-r02/physical/timing_summary.rpt lines 142 and 285–331
../consumer-local-codex-r02/physical/vivado.log lines 148–467
../consumer-local-codex-r02/physical/utilization.rpt lines 126–129

Revision
Only the local copy of rtl/cp_p2_outer_product.sv changes. Each lane still has a USE_DSP=yes signed 9×9 multiply and the original signed 18-bit product register. A one-register cp_p2_fabric_accumulator leaf receives its sign-extended term. USE_DSP=no on this leaf and its adder, together with a preserved synthesis hierarchy boundary, directs the 25-bit feedback into fabric. The first valid term adds to zero, later valid terms add to the stored sum, and the sum holds when valid is low. The internal timing boundary, input throughput, 128-term schedule, result tree and response credits are unchanged. This is a local mapping trial. No hard or soft placement directives, delay exceptions or altered clocks are involved.

Verification
The original tb_p2_affine8x8.sv passed on this revision with 9 completed jobs, 576 exact replies, 2 reset aborts, 378 stalled cycles and 201 clocks for the longest continuously ready job, matching r02. verification.json binds the simulation to all RTL hashes. The top module, the other two RTL files and the testbench are byte-identical to r02. The archived Vivado configuration and constraints match its original 2.857142857143 ns period, 0.10 ns uncertainty and 0.25 ns I/O delays. The benchmark driver will copy the same XDC at preparation.

A physical trial must still check that the synthesis log shows 64 multiplier-only DSPs and separate fabric adders, that routing is legal, and that setup and hold both meet the target. Additional fabric adders may create new setup or enable paths. No r03 Vivado result is claimed here.
