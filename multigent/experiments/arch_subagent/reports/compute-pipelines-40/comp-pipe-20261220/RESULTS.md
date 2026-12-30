# Ten additional compute pipeline results

December 21, 2026 · [Run records](STATUS.md) · [All 14 builds](review.csv) · [Combined 40 designs](updated-40.csv) · [Selection and tests](README.md)

**Nine designs met timing on their first Lego build. All ten met timing after one retry.** Eight had a valid routed no-block comparison and all eight improved setup slack, by 0.065 to 1.246 ns. The median gain was about 0.576 ns. Two more reached timing closure where the matched no-block build never produced a routed score.

Vivado 2023.2 ran standalone U280 implementations. Each selected build passed its full-size simulation, met its resource checks, routed with zero errors and had no critical design-rule violations. WNS is the setup time left on the slowest path after routing. Positive is better. All slack figures below are in nanoseconds. Hold is the margin against data changing too soon.

| Design | MHz | No-block WNS | First Lego | Final Lego | Gain | Hold |
|---|---:|---:|---:|---:|---:|---:|
| [Dot64](runs/toy1-d01-dot64/lego-r01/physical/timing_summary.rpt) | 300 | +0.467 | +1.713 | +1.713 | +1.246 | 0.000 |
| [H06 dot128](runs/h06-dot128-500mhz/lego-r01/physical/timing_summary.rpt) | 500 | +0.223 | +0.513 | +0.513 | +0.290 | 0.000 |
| [C02 four scores](runs/c02-upfront-bundle/lego-r01/physical/timing_summary.rpt) | 500 | +0.033 | +0.647 | +0.647 | +0.614 | 0.000 |
| [C04 dual scores](runs/c04-upfront-pipeline/lego-r01/physical/timing_summary.rpt) | 500 | +0.035 | +0.619 | +0.619 | +0.584 | 0.000 |
| [C05 convolution](runs/c05-upfront-conv/lego-r01/physical/timing_summary.rpt) | 500 | +0.352 | +0.417 | +0.417 | +0.065 | 0.000 |
| [Histogram](runs/n12-07-histogram16x512/lego-r01/physical/timing_summary.rpt) | 300 | +0.034 corrected | +0.601 | +0.601 | +0.567 | +0.007 |
| [Batch 1 tracking](runs/b0001-05-tracking/lego-r01/physical/timing_summary.rpt) | 225 | −0.572 | +0.061 | +0.061 | +0.633 | +0.019 |
| [Batch 2 tracking](runs/b0002-05-tracking/lego-r02/physical/timing_summary.rpt) | 225 | −0.242 corrected | −1.316 | +0.069 | +0.311 | +0.019 |
| [C03 lookup](runs/c03-upfront-lookup/lego-r01/physical/timing_summary.rpt) | 500 | Synthesis failed | +0.372 | +0.372 | — | +0.018 |
| [Hybrid](runs/b0002-10-hybrid/lego-r01/physical/timing_summary.rpt) | 250 | Corrected control failed routing | +0.107 | +0.107 | — | +0.019 |

## What changed

**Batch 2 tracking was the only retry.** A single coordinate bit had to reach 27,648 selector inputs. The repair captured the low address bits separately in each 4×4 tile. On the next clock each tile sampled its four local 2×2 groups. This preserved the old result on a simultaneous read and restart. All 15,428 failing setup endpoints cleared while the 196-cycle job and 12-cycle reply stayed unchanged. The [path analysis](runs/b0002-05-tracking/diagnosis.md) includes the new limiting path.

**Two controls yielded no comparison in nanoseconds.** C03 had exceeded the synthesis limit for one 2,097,152-bit array. Sixteen independent banks and registered selection routed using 64 BRAM tiles. Hybrid's old control repeated one vector group, missed another and leaked partial sums across reset. The [corrected version](diagnostics/b0002-10-hybrid/README.md) passed simulation but ran into unreachable DSP cascade pins. It is a routing recovery for this placement. The histogram's original +1.612 ns also came from incorrect RTL that dropped updates. Its corrected reference reached +0.034 ns.

## Scope of the claim

Together with the [first 30](../comp-pipe-repair-20261218/updated-30.csv), there are **40 distinct workload IDs, 38 measured WNS gains, two recoveries without numeric comparisons and 34 builds meeting timing**. Six earlier designs improved but still miss setup. The 40 include five supplemental benchmarks. Several workloads share a compute kernel or differ in dimensions. The combined table copies the earlier results without rerunning them.

This local Codex study used a copy of the repaired flow. It did not call GPT-5.3. The baseline is the strongest applicable prior no-block implementation, including guided and inspector runs where available, with corrected controls for confirmed arithmetic faults. The counts use the best tested build for each ID. They do not establish an autonomous first-pass success rate or a repeatable advantage across placements. Five new builds have 0.000 ns reported hold margin. Some designs spend more cycles within their allowed latency. For example, histogram readout takes 585 clocks versus 512. A slack gain alone does not measure application speedup.
