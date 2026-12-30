# Follow-up trials under automatic placement

[Review table](REVIEW.md) · [Frozen initial cohort](STATUS.md) · [Poll history](review.jsonl) · [Validated result records](validated-review.json)

Compare routed setup slack with the same workload’s original unoptimized implementation. Check setup and hold separately, and reject timing scores for illegal routes. A gain in setup below zero is an improvement with open timing. An earlier ordinary optimization is a secondary comparison. A case with a newly introduced hold failure gets a separate repair trial even if setup improved. The same-RTL QKV run is a placement control for the fresh QKV build.

Each repair retains the original archived FPGA, period, I/O constraints and implementation recipe. Its own guide, verification receipt and manifest are kept with its source. No trials add floorplans or relax constraints. Local Codex authored the candidates. The archived baselines had static verification, so the timing comparisons do not establish functional equivalence or board throughput.

Monitoring ended at 00:31 CST on December 18 after the last worker returned. The [validation script](drivers/validate_review.py) checked all 14 input bundles against the archived targets, matched the simulated RTL hashes, and reparsed all seven reports from each of the 13 completed implementations. The remaining trial is an unscored QKV control timeout.

## Results for the twelve agent designs

All twelve initial revisions beat their iteration-zero setup WNS. Ten passed both checks immediately. With the separate affine repair, eleven passed. GRU still missed setup. All ten workloads with ordinary round-one WNS values also improved over those values. Argmax96 was already passing at iteration zero. The QKV placement-only control is tracked separately in the [review table](REVIEW.md). Values are ns, and the change uses the evaluated revision minus iteration zero.

| Design | Iteration 0 | Ordinary 1 | Agent r02 | Evaluated | Setup | Change | Hold | Status |
|---|---:|---:|---:|---|---:|---:|---:|---|
| [toy1-d02-groups8x16](runs/toy1-d02-groups8x16/consumer-local-codex-r02/physical/timing_summary.rpt) | -8.877 | +0.627 | +1.555 | r02 | +1.555 | +10.432 | +0.000 | PASS |
| [toy1-d05-dot64-500mhz](runs/toy1-d05-dot64-500mhz/consumer-local-codex-r02/physical/timing_summary.rpt) | -43.624 | +0.130 | +0.440 | r02 | +0.440 | +44.064 | +0.000 | PASS |
| [toy1-h05-argmax96](runs/toy1-h05-argmax96/consumer-local-codex-r02/physical/timing_summary.rpt) | +1.086 | +1.395 | +1.639 | r02 | +1.639 | +0.553 | +0.010 | PASS |
| [toy1-d03-gemv32x128](runs/toy1-d03-gemv32x128/consumer-local-codex-r02/physical/timing_summary.rpt) | -5.073 | — | +0.577 | r02 | +0.577 | +5.650 | +0.000 | PASS |
| [toy1-h04-gemv48x192](runs/toy1-h04-gemv48x192/consumer-local-codex-r02/physical/timing_summary.rpt) | -3.362 | — | +0.575 | r02 | +0.575 | +3.937 | +0.000 | PASS |
| [n12-06-ternary-classifier128](runs/n12-06-ternary-classifier128/consumer-local-codex-r02/physical/timing_summary.rpt) | -1.914 | -1.105 | +0.373 | r02 | +0.373 | +2.287 | +0.005 | PASS |
| [n12-12-affine-gemm8x8](runs/n12-12-affine-gemm8x8/consumer-local-codex-r03/physical/timing_summary.rpt) | -3.577 | -2.509 | +0.130 | r03 | +0.167 | +3.744 | +0.016 | PASS |
| [b0001-07-lstm](runs/b0001-07-lstm/consumer-local-codex-r02/physical/timing_summary.rpt) | -2.374 | -1.638 | +0.170 | r02 | +0.170 | +2.544 | +0.028 | PASS |
| [b0002-06-gru](runs/b0002-06-gru/consumer-local-codex-r02/physical/timing_summary.rpt) | -6.652 | -1.611 | -1.422 | r02 | -1.422 | +5.230 | +0.045 | TIMING_FAILED |
| [b0002-09-two-tower](runs/b0002-09-two-tower/consumer-local-codex-r02/physical/timing_summary.rpt) | -11.098 | -2.731 | +0.236 | r02 | +0.236 | +11.334 | +0.037 | PASS |
| [b0001-01-qkv](runs/b0001-01-qkv/consumer-local-codex-r02/physical/timing_summary.rpt) | -0.523 | -0.490 | +0.024 | r02 | +0.024 | +0.547 | +0.019 | PASS |
| [b0001-02-attention](runs/b0001-02-attention/consumer-local-codex-r02/physical/timing_summary.rpt) | -0.986 | -0.505 | +0.057 | r02 | +0.057 | +1.043 | +0.028 | PASS |

## Affine 8×8 GEMM at 350 MHz

The original implementation used no DSPs and had −3.577 ns setup and +0.033 ns hold. Ordinary round one used 64 DSPs with −2.509 ns setup and +0.003 ns hold. [Revision 02](runs/n12-12-affine-gemm8x8/consumer-local-codex-r02/physical/timing_summary.rpt) reached +0.130 ns setup but −0.033 ns hold. There were 3,072 failing hold endpoints, consistent with 64 physical 48-bit DSP outputs. The worst reported path runs internally from the ALU to the output register of the same DSP, with 0.133 ns logic delay, zero routing delay, 0.011 ns skew and 0.100 ns uncertainty. The router cannot lengthen a wire that does not exist outside the DSP. Mapping the multiplier and feedback accumulator into a single DSP exposed this path. The ordinary round-one result shows that using 64 DSPs alone does not imply the failure.

For this specific internal hold path, leave the registered product in the DSP and implement the signed 25-bit accumulation in fabric. Keep the same arithmetic, enable, latency, initiation interval and clock uncertainty. Check the routed resource mix and setup as well as hold because the fabric addition can cost setup margin. This is a trial-specific mapping rule, not a general ban on DSP accumulation.

[Revision 03 guide](runs/n12-12-affine-gemm8x8/consumer-local-codex-r03/guide.txt) · [Simulation](runs/n12-12-affine-gemm8x8/consumer-local-codex-r03/functional/run.log) · [Physical bundle](runs/n12-12-affine-gemm8x8/consumer-local-codex-r03/physical)

At 18:35 CST, revision 03 joined the same three-slot queue. Its test passed 576 responses over nine completed jobs with 378 stalled cycles and two aborts. Only the outer-product RTL changed.

**Routed result** · [Timing](runs/n12-12-affine-gemm8x8/consumer-local-codex-r03/physical/timing_summary.rpt) · [Utilization](runs/n12-12-affine-gemm8x8/consumer-local-codex-r03/physical/utilization.rpt) · [Synthesis log](runs/n12-12-affine-gemm8x8/consumer-local-codex-r03/physical/vivado.log)

| Implementation | Setup (ns) | Hold (ns) | LUTs | FFs | DSPs | CARRY8 blocks |
|---|---:|---:|---:|---:|---:|---:|
| Revision 02, fused | +0.130 | −0.033 | 869 | 1,159 | 64 | 37 |
| Revision 03, separate | +0.167 | +0.016 | 2,470 | 3,591 | 64 | 293 |

Revision 03 passed at 350 MHz. It recovered 0.049 ns of hold margin and eliminated all 3,072 violations. Setup improved another 0.037 ns, for a gain of 3.744 ns over iteration zero. The synthesis log identifies registered products at the DSPs. The 256 extra carry blocks match four per lane for 64 lanes. The worst hold path is now in the response queue counter. The added 1,601 LUTs and 2,432 flip-flops are the cost of this repair. Retain the split as a targeted option for internal DSP hold failures.

## Batch 1 QKV at 250 MHz

[Revision 02](runs/b0001-01-qkv/consumer-local-codex-r02/guide.txt) passed with +0.024 ns setup and +0.019 ns hold, a 0.547 ns setup gain against the original −0.523 ns. [All 441,859 routable nets](runs/b0001-01-qkv/consumer-local-codex-r02/physical/route_status.rpt) routed successfully. The [full test](runs/b0001-01-qkv/consumer-local-codex-r02/functional/run.log) checked 9,217 results. The earlier revision with assigned placement regions had failed routing. The matched placement-only control uses its original RTL with those regions removed.

The [placement-only control](runs/b0001-01-qkv/same-rtl-auto-place/physical/result.json) hit its eight-hour wall-clock limit at 00:24 CST on December 18. Its [log](runs/b0001-01-qkv/same-rtl-auto-place/physical/vivado.log) reports congestion warning 35-447 and ends in phase 3.6 of initial routing. No final routing or timing report exists. Removing the placement regions alone did not yield a legal route within that budget. The control was given eight hours and revision 02 had a twelve-hour ceiling, but revision 02 finished in 2 hours 50 minutes, within either budget. A timeout leaves open whether the control could eventually route. The successful revision 02 was the parallel corrective run for this design, so the timed-out control was not duplicated.

The agent restored one forwarding enable per engine so that tiling no longer forces different control sets on neighboring registers. It also disconnected response-capacity logic from the low row and column bits of the first data selector. Later stages still carry the valid and error information for accepted requests. Against the same-RTL automatic control, revision 02 reduced placed fabric registers from 116,440 to 95,724 with the same 4,608 DSPs. The control placed 1,988 / 2,620 / 0 DSPs across SLR0 / 1 / 2, while revision 02 placed 0 / 2,623 / 1,985. Both use two regions. Register pressure and placement changed together, so this is evidence for the combined change and does not isolate each edit.

The [final critical path](runs/b0001-01-qkv/consumer-local-codex-r02/physical/timing_summary.rpt) still goes from a copy of engine 1's busy bit through one LUT to the accumulator reset at row 23, column 47 of that engine. The last reset wire serves 307 sinks and takes 3.526 ns. The complete data path takes 3.742 ns, including 3.614 ns of routing. Only 24 ps of setup margin remains under this out-of-context recipe. The busy-to-reset family remains a sensitivity even in the successful run.

## Batch 2 GRU at 250 MHz

[Revision 02](runs/b0002-06-gru/consumer-local-codex-r02/physical/timing_summary.rpt) legally routed all 489,277 nets at −1.422 ns setup and +0.045 ns hold. This is 5.230 ns better than iteration zero (−6.652 ns) and 0.189 ns better than ordinary round one (−1.611 ns). It qualifies as a setup improvement, with timing still open. The test checked 18,624 input writes and 578 replies.

The original slowest path accumulated products through a series of DSP adders. The agent used a registered reduction tree and replicated vector delivery across twelve eight-row groups in each engine. It kept the [original loader](runs/b0002-06-gru/consumer-local-codex-r02/rtl/gru_loader_ctrl.sv). A load carries an engine number, vector or weight selection, row and word address. The loader picks that engine’s busy bit, combines it with the address checks to decide whether to accept the load, then decodes the target again to produce a write pulse. Logically only the addressed engine's busy state matters. That shared calculation admits a physical path from an unrelated engine through the decision to the destination memory.

All [ten reported paths](runs/b0002-06-gru/consumer-local-codex-r02/physical/critical_paths.rpt) start at a copy of engine 0’s busy bit and end on write-enable pins of engine 1’s weight RAM in group 1, local row 2 (row 10). On the worst path the first net crosses SLR1 to SLR0 in 1.617 ns. One LUT combines the controls and the final 32-sink net takes 3.265 ns. In total 4.882 of 4.998 ns is routing. The ten entries are samples of this family, not an explanation of all 50,587 failing setup endpoints.

A future test could decode one independent write request per engine and qualify it only with that engine’s own idle bit. Combine those decisions to acknowledge the input, without feeding the combined acknowledgement back to RAM enables. Preserve same-edge load and launch forwarding and check the post-synthesis cone for foreign busy bits. No GRU retry was triggered because setup beat both comparisons and hold passed.
