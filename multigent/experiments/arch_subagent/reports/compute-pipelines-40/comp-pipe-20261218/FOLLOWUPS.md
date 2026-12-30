# Targeted follow-ups · December 18

[All revisions](REVIEW.md) · [Methods and simulation results](README.md)

## Stereo camera projections

**Trigger.** In a 2 × 40 × 56 systolic design with 4,480 concurrent signed INT16 multiply-accumulates and no other DSP arithmetic, require one DSP48E2 per processing element for the fused trial. Confirm the mapping at synthesis. In both original pipeline revisions Vivado allocated 8,960 of the U280's 9,024 DSPs. The existing integrity check only rejects mappings below 3,584. The revised check applies only to the stereo retries. It reads the already generated utilization report before optimization and stops a mismatched candidate without changing the synthesis or physical directives.

**Evidence.** Batch 1 [synthesis and route log](runs/b0001-04-stereo/consumer-local-codex-r01/physical/vivado.log) lists two distinct operations. Each unique engine has 2,240 registered products and 2,240 separate feedback adders with operation mode `(P+A:B)'`. Vivado instantiates the engine twice. [Placed utilization](runs/b0001-04-stereo/consumer-local-codex-r01/physical/pre_route_utilization.rpt) is 2,874 / 3,060 / 3,026 DSPs in SLR0 / 1 / 2. Each region uses at least 98.5% of its DSPs. The router stopped at global congestion level 7. There is no routed slack. The [stored earlier implementation](controls/b0001-04-stereo/utilization.rpt) used 4,480. [Batch 2](runs/b0002-04-stereo/consumer-local-codex-r01/physical/synthesis_utilization.rpt) also used 8,960.

**Why.** The agent inserted a registered 32-bit product before a separately cleared 48-bit accumulator. The synthesis hint on the product steered it to the DSP, but the feedback adder occupied a second DSP. This both exhausted site flexibility and exposed an extra product bus in every lane. These observations support a congestion hypothesis. They do not prove a particular product wire caused the failure. The scalar readout remained pipelined.

**Correction.** Expose a single multiply-accumulate expression with compatible enable and reset behavior and a diagonal fresh-job clear. Keep both complete grids, all signed widths, one depth step per active cycle, the existing readout and automatic placement. Re-run the same arithmetic and stall checks. Verify the mapped count before routing. The comparison uses −1.563 ns and −1.813 ns from the two earliest legal inspector replays. The original unaided builds had no legal WNS.

## Beamforming and trellis

Batch 1 beamforming improved by 1.316 ns to −0.109 ns at 300 MHz. [Engine 2's first-word bypass](runs/b0001-08-beamforming/consumer-local-codex-r01/rtl/cp_p3_beam_engine.sv) forwards an operand if its write is still pending when a job begins. Its [issuing-to-bypass path](runs/b0001-08-beamforming/consumer-local-codex-r01/physical/critical_paths.rpt) crosses SLR0 to SLR1. Routing takes 3.193 ns of 3.419 ns. The next nine sampled paths come from the same vector bit of engine 1, group 5 and terminate at product bits in the same DSP. Isolating the write-through event at launch and registering the final vector copy closer to each multiplier would address separate path families. The full build retained 4,096 DSPs. Setup improved over both the original and ordinary round one, so no retry was triggered.

Batch 2 beamforming passed at +0.037 ns, an 11.348 ns improvement. Its [slowest path](runs/b0002-08-beamforming/consumer-local-codex-r01/physical/critical_paths.rpt) drives a local BRAM enable. All 4,096 DSPs are present. The original serial multiply and add chain was replaced with registered products, four registered reduction levels and a separate complex combination pipeline.

The [trellis](runs/n12-08-trellis-acs64/consumer-local-codex-r01/physical/critical_paths.rpt) improved from +0.067 to +0.223 ns. The ordinary optimization achieved +0.234 ns, 0.011 ns better. The slowest path now comes from the reply queue's write pointer to its wide distributed storage, with 1,857 loads and 2.321 ns of wire delay. The arithmetic recurrence is absent from this worst path. Setup improved over iteration zero and hold passed.

## Gated feed-forward layer

The [new FFN route](runs/b0001-03-gated-ffn/consumer-local-codex-r01/physical/timing_summary.rpt) retains 4,096 DSPs and the 159-clock launch-to-done schedule for two 32 × 64 arrays. It improves from the first legal inspector replay at −0.520 ns to −0.268 ns, with +0.019 ns hold. Setup remains open on 282 endpoints. The [old slowest path](controls/b0001-03-gated-ffn/critical_paths.rpt) gathered a selected row of 64 words. In the new implementation, each 4 × 4 block selects one scalar and later levels merge these registered scalars. The new design also aligns row and column arrival times after the synchronous operand read.

All ten [current worst paths](runs/b0001-03-gated-ffn/consumer-local-codex-r01/physical/critical_paths.rpt) originate from diagonal clear registers. On the worst one, engine 0 clears the 32 accumulators at coordinates where row plus column equals 35. The wire to the DSP at row 4, column 31 takes 3.511 ns, even with only 32 sinks. A future physical test could duplicate the pulse within a few smaller regions of each diagonal while preserving its arrival cycle. This is a different family from the original row selector. A legal route and a 0.252 ns setup gain satisfy the iteration-zero improvement criterion.

### Stereo trial chronology

At 04:49 CST the verified K=64 correction was released after the congestion abort. Synthesis mapped 4,480 DSPs, reducing occupancy from 99.29% to 49.65%. K=96 had the same confirmed area regression, with 3,072 of 3,072 DSP sites occupied in SLR1, and reported 417,678 overlapping nodes in an intermediate routing iteration. At 06:18 CST the verified K=96 correction entered the free third slot as an independent mapping comparison. The K=96 first attempt was left running to obtain its own outcome. A count of intermediate overlaps is not a final routing verdict.

### Fusing the arithmetic was insufficient

| Workload | Initial DSPs | Fused DSPs | Initial routing outcome | Fused conflicts | Fused overlapping nodes |
|---|---:|---:|---|---:|---:|
| [Stereo K=64](runs/b0001-04-stereo/consumer-local-codex-r02/physical/route_status.rpt) | 8,960 | 4,480 | Initial routing aborted at congestion level 7 | 143,046 | 175,272 |
| [Stereo K=96](runs/b0002-04-stereo/consumer-local-codex-r02/physical/route_status.rpt) | 8,960 | 4,480 | 133,501 conflicting nets | 29,068 | 19,800 |

K=96 had 78.2% fewer conflicting nets. Neither fused implementation produced a valid routed timing score. The K=64 initial abort did not provide a final conflict count. Both fused builds placed 2,241 / 2,239 / 0 DSPs in SLR0 / 1 / 2, using about 4% of available SLR0–1 crossing capacity and none of SLR1–2. A region-crossing capacity issue is unlikely to be the main cause of the remaining congestion.

Vivado's first ten listed overlapping routing nodes include 30 competing net entries per design. Of these, 29 were accumulator DSP outputs in K=64 and 26 in K=96. Three more K=96 entries belonged to readout. This is a diagnostic sample, not a census. The 16-way linear leaves and upper merge logic mapped to 28,416 F7 / 14,208 F8 multiplexers in K=64 and 27,648 F7 / 12,480 F8 in K=96. This makes accumulator collection a strong candidate for the next intervention. Mux counts by themselves cannot diagnose failure, as QKV routed with many F8s in a different geometry.

**Next agent rule.** When conflict samples concentrate on DSP result wires despite correct MAC mapping and low boundary utilization, inspect the physical span of each readout group. Limit the first select to four adjacent coordinates in a 2 × 2 square. Register each local 48-bit scalar. Merge at most four registered scalars at every subsequent level. This reduces the number of unregistered output wires needed at each first-stage selector. Compare the increased register cost and read latency to the final routing results. Leave the two compute grids and arithmetic untouched.

### Spatial readout trials

[Batch 1 revision 03](runs/b0001-04-stereo/consumer-local-codex-r03/guide.txt) and [batch 2 revision 03](runs/b0002-04-stereo/consumer-local-codex-r03/guide.txt) launched at 10:20 CST. The compute grids, top-level ports, PE source, skew, arithmetic, and 163 / 192 clock compute schedules are unchanged. Batch 1 converts a row-major scalar address into a row and column with a small constant lookup. Batch 2 takes the existing row and column. Each engine snapshots one scalar per 2 × 2 square on the first edge after request acceptance. Six registered levels reduce 560 → 140 → 35 → 12 → 4 → 1 words. The output is held under backpressure. The request slot remains reserved until retirement. Readout latency rises from 3 to 7 clocks and the shortest request interval from 5 to 9. Each revised test, differing in latency expectation from revision 02, checked 4,491 responses. The scalar readout is for control and bring-up, so unchanged compute throughput does not imply unchanged end-to-end read bandwidth.

### Checking the congestion diagnosis against named nets

I reopened both failed revision 02 checkpoints in Vivado and retrieved the nets reported with resource conflicts using [the Tcl query](mapping-diagnostics/conflicts.tcl). The [name-based classification](mapping-diagnostics/classify.py) counted only explicit DSP accumulator output names ending in a P bit for the first category. The query returned 15 fewer names than the K=64 summary count and 9 fewer than the K=96 summary count. The percentages below use the names returned, covering over 99.9% of the summary counts.

| Failed fused build | Distinct names retrieved | Accumulator output bits | Share | Other read-selector nets |
|---|---:|---:|---:|---:|
| [K=64](mapping-diagnostics/b0001-04-stereo.conflicts.json) | 143,031 | 106,657 | 74.6% | 7,787 |
| [K=96](mapping-diagnostics/b0002-04-stereo.conflicts.json) | 29,059 | 24,741 | 85.1% | 1,562 |

This confirms that accumulator outputs constitute the majority of the conflicting nets. A conflict can involve multiple signals, so identifying the signal family alone does not prove which placement or logic decision produced the congestion.

The revision 03 synthesis reports show that the spatial readout changed the mapped structure. K=64 went from 28,416 F7 and 14,208 F8 multiplexers to 8 F7 and no F8. K=96 went from 27,648 F7 and 12,480 F8 to neither type. The respective register costs went from 95,175 to 149,072 and from 94,471 to 153,425. Both still map to 4,480 DSPs. These are synthesis counts.

### Both spatial readouts routed

| Workload | Fully routed nets | Conflicts | WNS | Hold | Change from first routed | Change from ordinary round one |
|---|---:|---:|---:|---:|---:|---:|
| [K=64](runs/b0001-04-stereo/consumer-local-codex-r03/physical/route_status.rpt) | 469,666 | 0 | −0.253 ns | +0.019 ns | +1.310 ns | −0.275 ns |
| [K=96](runs/b0002-04-stereo/consumer-local-codex-r03/physical/route_status.rpt) | 470,076 | 0 | −0.223 ns | +0.015 ns | +1.590 ns | +1.002 ns |

Both keep 4,480 DSPs and use the same clock and physical directives. Both improved on the first routed inspector replay and remain below 250 MHz setup closure. The spatial readout is supported as a routing repair on these two related workloads. It did not beat the ordinary +0.022 ns K=64 optimization. It also adds registers and reduces scalar read bandwidth.

For [K=64](runs/b0001-04-stereo/consumer-local-codex-r03/physical/critical_paths.rpt), all ten worst paths terminate on accumulator reset pins. Six begin at busy replicas, four at diagonal clear bits. The worst reaches row 37, column 19 from engine 0’s busy replica. The last wire serves 39 sinks and crosses SLR0 to SLR1 in 3.738 ns. There are 110 failing setup endpoints. For [K=96](runs/b0002-04-stereo/consumer-local-codex-r03/physical/critical_paths.rpt), the worst starts at the first column’s B memory and reaches the DSP input in row 1, column 0. Its last wire crosses SLR0 to SLR1 in 2.679 ns. The ten paths also include first-stage readout address control and reset distribution. There are 571 failing setup endpoints. A next closure test could place an additional operand register between RAM and the grid while aligning all wavefronts, and duplicate the clear pulse locally where its sinks span an SLR boundary. These are proposed tests only.
