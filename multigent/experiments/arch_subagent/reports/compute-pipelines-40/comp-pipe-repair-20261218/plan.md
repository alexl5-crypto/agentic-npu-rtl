# Repair experiment, December 18

Two follow-ups to the third compute-pipeline cohort use the copied local flow. Both must strictly beat the higher historical no-block setup score, pass hold and DRC, and route fully at the archived clock and FPGA. Keep the top ports, clock, implementation recipe, latency, arithmetic and rate of the measured block parents. Require their independent full-size tests on the exact candidate RTL before implementation. The no-block trials were static-only. Compare physical results without assuming functional equivalence.

| Workload | Parent WNS | Beat | Trigger and proposed change | Protected behavior and cost |
|---|---:|---:|---|---|
| Trellis | +0.223 | +0.234 | The queue pointer drives 1,857 loads. Split the 1,622-bit queue into 13 independent 128-bit or smaller data slices sharing transactions. | Same eight credits, no added cycles, one step per clock, stable stalled replies. Duplicate local queue counters and pointers. |
| Stereo 1 | −0.253 | +0.022 | All ten reported paths end at the DSP accumulator reset. Keep the skew network's zero padding and propagate fresh-job clear one clock before each diagonal's first product. Remove per-PE busy and bulk reset gating. | One DSP per lane, 4,480 lanes, 163 compute cycles, seven-cycle scalar response, exact 48-bit sums, overlap and restart. Reset makes the next job fresh, even on accumulate. Free-running forwarding registers may change power. |

Review the post-route critical families if a target is missed. Preserve all attempts and compare with both the previous block version and the no-block target. Automatic placement only, without a board shell. The polling interval is one hour.

## Independent stereo control

The +0.022 ns no-block implementation failed the directed last-term check. Test the minimal one-cycle BRAM valid alignment fix at that design's original two-cycle output latency as a separate comparison. This leaves the archived target in place. Apply the original resource and physical settings. If the corrected version passes with higher WNS, also require the Lego variant to beat it. The corrected RTL passed the 12 directed and 4,491 full-size responses before implementation.
