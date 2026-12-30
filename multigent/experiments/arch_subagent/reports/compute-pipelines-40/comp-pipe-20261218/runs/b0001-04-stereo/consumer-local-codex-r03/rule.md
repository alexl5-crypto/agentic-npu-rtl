# Consumer-local controls and automatic placement

Trace worst paths through the original RTL. Select matching compute pipelines or registered transport. Keep admission separate from local commits. Send operands and tags to local receivers, keep reductions pipelined and propagate valid alongside them. Preserve the public ports, arithmetic, legal startup and drain, ordered response and rate. Reserve output space on acceptance or use elastic boundaries. Use automatic placement without engine regions or site constraints. Match the archive clock and resource checks. Test the exact candidate against an independent arithmetic and protocol check before implementation.

## Workload instructions

Stereo K=64 local r03. Limit each registered readout selector to four spatially adjacent children.

Evidence and trigger

Use this rule after confirming that the design already maps to one fused MAC per lane. The r02 arm has 4,480 DSP48E2s and 192 RAMB18s across two concurrent 40×56 arrays, yet routing failed with 143,046 conflicting nets and 175,272 overlapping physical nodes. The former counts signals and the latter counts shared routing resources. In the first ten overlapping nodes printed in ../consumer-local-codex-r02/physical/vivado.log at line 35198, 29 of the 30 listed contenders were PE accumulator P outputs, counting repeated appearances. The first example is INT_X44Y382, where three engine 0 DSP outputs for coordinates (39,33), (33,40) and (35,50) competed. Its next entry also contains three sum bits. This is a diagnostic sample, not an estimate of the entire conflict distribution.

In r02, one 48-bit register picked among 16 consecutive flat words before another 16-way selection. That ties many DSP outputs to the same small group of slices. See the old cp_p3_stereo_readout.sv and compare ../consumer-local-codex-r02/physical/utilization.rpt with the archived inspector replay's synthesis/av2-r1-p1-v0-attempt10/utilization.rpt. R02 had 28,416 F7 and 14,208 F8 multiplexers. The legally routed round-one replay used 8×8 hit-and-select groups with registered words and only 440 F7 and zero F8 multiplexers. Its setup slack was +0.022 ns. The physical hypothesis is that wide mux packing makes local routing difficult. The replay is a reference for this hypothesis, not a controlled proof that readout is the only cause.

Intervention

When accumulator outputs dominate the conflict sample and the current read tree infers thousands of wide mux primitives, change just the readout. Connect each of the 2,240 live sum words per engine to its actual row and column. Use the existing cp_indexed_readout with TILE_ROWS=2 and TILE_COLS=2. Every output bit of a full node has four data inputs and two select bits and can fit in one LUT6. Registers separate all levels. The leaf now reaches only a 2×2 patch. Subsequent stages consume only previously registered words. The larger register count and the fanout of the two low address bits are residual risks. Inspect post-synthesis F7/F8 and FF counts, congestion and route status to test the hypothesis.

K64 receives the linear index I = 56 × row + column. For g = I >> 3, a 512-entry constant table stores the pair floor(g / 7) and g modulo 7. The first 280 entries cover all legal groups. The top rejects indices above 2239. At acceptance, register the quotient as the row and concatenate the three remainder bits with I[2:0] for the column. The division in the ROM initializer uses only elaboration constants.

Latency and functional checks

On rising edge T the wrapper reserves the single output slot and the selected engine registers the address. T+1 samples the previous job's sums before the first clear from a simultaneous new start takes effect. The 560 leaf registers form a 20×28 grid of selected words. T+2 through T+6 reduce that grid through 10×14, 5×7, 3×4, 2×2 and 1×1. At T+7 the selected 48-bit word enters the held response and valid asserts. The sign-extended 64-bit payload remains stable until acceptance, which can first occur at T+8. With the unchanged single reservation, the next request can first be accepted at T+9. Relative to r02 this changes response latency from three to seven cycles and best scalar request spacing from five to nine cycles. Compute throughput and completion are unchanged. Both engines still consume one k per cycle and finish 163 clocks after launch. Read stalls never freeze the arrays.

The new tb_p3_stereo1_spatial.sv differs from tb_p3_stereo1.sv only in the module name and the exact pre-response wait inside check_reply, from repeat(3) to repeat(7). The oracle still rejects early and late valid, wrong data, duplicate admission and payload movement during stalls. The arithmetic model, all 4,480 coordinates plus 11 extra responses, extreme signed values, retained sums, simultaneous restart and read, partial loading, resets, watchdog and expected compute cycles are unchanged. See functional/run.log and verification.json for the result and exact source hashes.

The top, fused PE and skew library are byte-identical to r02. Only the sum wiring and readout change inside the engine. Keep the original U280 target, 4.000 ns clock, 4,480 fused lanes and automatic placement. Physical success requires a legal route. Only then interpret setup and hold slack.
