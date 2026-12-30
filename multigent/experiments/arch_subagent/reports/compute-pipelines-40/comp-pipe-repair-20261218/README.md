# Why Trellis and stereo lost timing margin with compute blocks

December 18, 2026 · [Trellis path analysis](analysis/trellis.md) · [Stereo path analysis](analysis/stereo.md) · [Stereo correctness test](analysis/stereo-control-check/README.md) · [Physical review](STATUS.md)

**Both designs beat their best earlier no-block setup slack in the first repair round.** All three fresh physical builds passed setup, hold, routing and design-rule checks. The stereo comparison includes a newly corrected no-block design because the archived one computed a wrong result. The new margin is just 9 picoseconds, so treat the ordering as a single-placement observation.

| Design | Best tested no-block | Previous Lego | Repaired Lego | Gain vs no-block | Gain vs previous Lego | Repaired hold |
|---|---:|---:|---:|---:|---:|---:|
| [Trellis, 350 MHz](analysis/trellis.md#repair-01-measured-result) | +0.234 | +0.223 | **+0.307** | +0.073 | +0.084 | +0.013 |
| [Batch 1 stereo, 250 MHz](analysis/stereo.md#repair-01-and-the-corrected-no-block-control) | +0.037 | −0.253 | **+0.046** | +0.009 | +0.299 | +0.011 |

All measurements are in ns. Across the [updated 30-design set](updated-30.csv), the best measured Lego results now beat the higher available no-block score on **30 of 30** (previously 28) and meet timing on **24 of 30** (previously 23). The median setup gain is +0.674 ns. The remaining six misses are both GRUs, batch 2 LSTM, batch 1 gated FFN, batch 1 beamforming and batch 2 stereo. They improved over the archived controls and were outside this repair request.

The study now has 53 block implementation attempts across 30 designs, plus the separate corrected stereo control. Follow-up designs were selected because they had regressed. This is a best-of-retries comparison on the same study set, with unequal numbers of attempts and varied implementation workflows. It does not estimate the probability of winning on a fresh prompt. The [hourly record](review.jsonl) shows the launch check and both hourly checks. No further repair was triggered.

## Before the repairs

These were the two designs out of 30 for which the best prior Lego build trailed the better available no-block round. Worst negative slack (WNS) is the smallest setup margin in a timing report. A larger number is better. The two designs had very different problems. Trellis traded a single stalled reply register for a queue with an expensive address wire. Stereo fixed an unroutable result selector and then ran into the physical distance between an engine's control logic and its arithmetic units.

| Standalone U280 design | First no-block | Optimized no-block | Previous Lego | Difference vs optimized | Timing target |
|---|---:|---:|---:|---:|---:|
| Trellis, 350 MHz | +0.067 | +0.234 | +0.223 | −0.011 | Strictly above +0.234 |
| Batch 1 stereo, 250 MHz | −1.563* | +0.022* | −0.253 | −0.275 | Strictly above +0.022 |

All values are ns. The asterisk marks stereo's no-block replay with the earlier accumulator inspector. The original unaided stereo implementation never routed. The +0.022 ns build has a confirmed arithmetic bug. Its slack remains a useful physical target but cannot establish an advantage between functionally equivalent implementations.

**Trellis repair 01 won.** It reached +0.307 ns setup and +0.013 ns hold. The worst write-address net dropped from 1,857 to 152 loads. Its path family improved from +0.223 to +0.863 ns, leaving the state recurrence as the limit. The gain over the best no-block design was 73 ps. [Measured repair and area costs](analysis/trellis.md#repair-01-measured-result)

## Reading the evidence

The detailed reports map high-level operations to RTL, Vivado start and end pins, fanout, logic delay, routing delay, setup and hold margins. A ten-path sample can describe many pins fed by one physical wire. We also reopened the previous routed Lego checkpoints to look behind those top-ten lists. Previously recorded scores and all new attempts remain separate. The [initial study](../comp-pipe-summary-20261218/README.md) counts one result per design.

### Trellis

On every accepted step, all 64 states choose the cheaper of two predecessor metrics plus costs. Every new metric must be available for the very next step. The no-block optimization used one output register and stopped taking steps when that register could not advance. Its worst path controlled whether to replace a decision bit. The earlier Lego design reserved space for each accepted result so the recurrence could finish without waiting for the receiver. Every result is 1,622 bits wide. One bit of the write address drove 1,857 loads. Its 2.321 ns routing delay accounted for 96.7% of the critical data path. The memory pin's setup requirement consumed the apparent advantage of its shorter data path.

A checkpoint scan found 33 pins below the no-block target. Of those, 32 came from the same queue address bit and one came from a state-to-state update at +0.225 ns. Eliminating the address delay alone would leave a 9 ps deficit at that placement.

The [first repair](runs/n12-08-trellis-acs64/repair-01/rtl/cp_striped_credit_sink.sv) divides the queue into twelve 128-bit pieces and an 86-bit piece. Each has local pointers. They accept, commit and retire together and have identical occupancy by induction from reset. The aggregate capacity is still eight whole responses. There is no new pipeline stage. The independent checker observes one result per clock with a ready sink after three cycles, compared with one cycle in the no-block versions. Both are inside the 16-cycle bound. Simulation records cover [no-block round 0](control-checks/n12-08-trellis-acs64/r0/functional/run.log), [round 1](control-checks/n12-08-trellis-acs64/r1/functional/run.log) and [repair 01](runs/n12-08-trellis-acs64/repair-01/functional/run.log).

### Stereo

The two camera engines each multiply a 40 × 64 panel by a 64 × 56 panel. The optimized no-block version's longest path enabled accumulation within one engine. The Lego version delivered a fresh-job clear one diagonal at a time but still qualified each clear with engine busy and global reset. For the worst endpoint, an engine 0 busy register drove a small gate and a 39-load net that crossed the die boundary to row 37, column 19. The last wire cost 3.738 ns by itself. This path ends at the register that holds the DSP's running sum. All ten worst paths ended at such reset pins.

The [first repair](runs/b0001-04-stereo/repair-01/rtl/cp_wave_stereo_engine.sv) leaves admission, operand banks, the two grids and registered 2 × 2 result collection intact. A and B propagate every clock. The feed network already supplies zeros outside the valid interval. When a fresh job starts at edge T, the [MAC](runs/b0001-04-stereo/repair-01/rtl/cp_wave_mac.sv) at row r and column c clears at T+1+r+c. Its first product arrives at T+2+r+c. The final product at the far corner arrives at T+159. The engine still completes at T+163. A simultaneous old-result request snapshots the old sum at T+1 before any clear takes effect. A normal accumulation launch skips clear. Reset invalidates the result and forces the next launch to clear each accumulator before its first new product, including immediate restart after an aborted job. This avoids driving busy and global reset into every MAC. It can change switching activity.

The [full-size repair test](runs/b0001-04-stereo/repair-01/functional/run.log) checks 4,491 replies including simultaneous restart, accumulation, stalls and abort. Scalar response latency remains seven clocks in the Lego version versus two in the optimized no-block control. Equal compute schedules do not imply equal readout bandwidth.

### Why the stereo control needed a separate check

The original memory read takes a cycle. The no-block design used the request signal as if the data arrived immediately. For three jobs that depended only on the last term, both cameras returned 0, 35, 77 instead of 35, 77, 0. The preceding term passed all six checks. Delaying only the valid bit fixed every directed result. [Archived simulation](analysis/stereo-control-check/run-archive.log) · [Minimal change](analysis/stereo-control-check/issue_to_reply.diff) · [Corrected simulation](analysis/stereo-control-check/run-delayed.log) · [Previous Lego](analysis/stereo-control-check/run-lego03.log) · [Repaired Lego](analysis/stereo-tail-repair01/run-repair.log)

The [corrected no-block control](control-checks/b0001-04-stereo/delayed/physical/timing.tsv) uses that exact one-bit change and passed the [4,491-response test](control-checks/b0001-04-stereo/delayed/functional/run.log). It reached +0.037 ns setup and +0.027 ns hold. The [repaired Lego version](runs/b0001-04-stereo/repair-01/physical/timing.tsv) reached +0.046 ns setup and +0.011 ns hold. The old failure had 108 of 110 late endpoints on accumulator reset pins. The [worst accumulator reset path](analysis/stereo-repair01/rstp.rpt) now has +0.152 ns slack, a 405 ps improvement. All ten new worst paths carry readout addresses. The worst one crosses from SLR2 to SLR1 and spends 3.853 of 3.932 ns on a wire.

The Lego implementation uses 34.6% fewer LUTs but adds five clocks of scalar latency relative to the corrected no-block implementation. Vivado estimates 19.547 W versus 11.769 W using default activity. No workload power was measured. [Post-repair evidence and tradeoffs](analysis/stereo.md#repair-01-and-the-corrected-no-block-control)

## Changes to the flow

[Isolated copy and reproduction instructions](../../../../../comp_pipe/REPAIR.md) · [Experiment plan](plan.md) · [82 passing tests](flow-tests-with-verilator.log) · [Detector replay over all 30 designs](detector-replay.csv) · [Launch log](launch-01.log)

The local flow reads the routed report, identifies the path family, checks the original component sources and binds a compatible replacement from the copied catalog. It verifies the resulting top and sends the exact sources to Vivado. Replaying the detector on the prior 30 reports found three physical matches. QKV already beat its no-block score, leaving only Trellis and stereo eligible. The decision uses the older score as an explicit target. This replay is a retrospective check on the same population that motivated the rules.

The copied native agent also has design and RTL instructions and a corrected WNS comparison. Its old best-candidate comparison minimized every metric, including WNS. The copy maximizes setup and hold and continues minimizing area and delay. The previous local pilot selected the highest legal WNS independently. That comparator did not cause these two physical regressions.

The measured repairs use the local deterministic flow and reviewed components. No external GPT-5.3 generation was run. These are standalone implementations with automatic placement, the archived constraints and simulation of the candidate RTL. They do not demonstrate board throughput, a placement-independent advantage or autonomous model success.

## Reproducibility

The [flow patch](flow.patch) applies to the original local working tree, including its pre-existing uncommitted compute library. The patch passed a dry run with `git apply --check`. The [source hashes](flow-sources.json) identify its before and after files. This experiment did not change the original checkout. The [new copy](../../../../../../README.md) contains the code used here.

[Full comparison table](updated-30.csv) · [Table generator](updated_scores.py) · [Routed evidence review](review.py) · [Corrected control driver](measure_controls.py) · [Checkpoint queries](final_query.tcl)
