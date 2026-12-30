# Ten more compute-pipeline designs on the U280

Final review on 2026-12-18 12:18:50 CST. All 14 physical trials ended. All 10 workloads now have a legal route and higher worst setup slack than their first routed reference. **Six pass setup and hold, up from five.** Batch 2 beamforming is the new timing pass. It moved from −11.311 ns to +0.037 ns at 300 MHz.

Eight first attempts improved. Both stereo builds required two corrections each. All attempts used automatic placement at the archived target. No timing exceptions were added. Each timing value below comes from a legal Vivado route. The comparisons measure past and present implementations, including changes to correctness and latency.

## One row per workload

All slack values are ns. Positive change means an improvement. The first reference is the original iteration zero for seven cases. A star identifies the three first legal inspector replays, because the corresponding unaided builds did not route. These three recovered routes and also improved over those earlier legal replays.

| Workload | MHz | First | Ordinary round 1 | Revision | Setup | Hold | Δ vs first | Δ vs round 1 | Timing |
|---|---:|---:|---:|---|---:|---:|---:|---:|---|
| [toy1-h01-dot96](runs/toy1-h01-dot96/consumer-local-codex-r01/guide.txt) | 300 | +0.333 | — | [r01](runs/toy1-h01-dot96/consumer-local-codex-r01/physical/timing_summary.rpt) | +1.771 | +0.000 | +1.438 | — | Pass |
| [n12-01-adaptive-fir8x32](runs/n12-01-adaptive-fir8x32/consumer-local-codex-r01/guide.txt) | 350 | +0.179 | +0.236 | [r01](runs/n12-01-adaptive-fir8x32/consumer-local-codex-r01/physical/timing_summary.rpt) | +0.513 | +0.000 | +0.334 | +0.277 | Pass |
| [n12-03-stable-sort32](runs/n12-03-stable-sort32/consumer-local-codex-r01/guide.txt) | 350 | +0.149 | +0.174 | [r01](runs/n12-03-stable-sort32/consumer-local-codex-r01/physical/timing_summary.rpt) | +0.548 | +0.006 | +0.399 | +0.374 | Pass |
| [n12-05-packet-crc512](runs/n12-05-packet-crc512/consumer-local-codex-r01/guide.txt) | 300 | +0.795 | +1.046 | [r01](runs/n12-05-packet-crc512/consumer-local-codex-r01/physical/timing_summary.rpt) | +1.646 | +0.014 | +0.851 | +0.600 | Pass |
| [n12-08-trellis-acs64](runs/n12-08-trellis-acs64/consumer-local-codex-r01/guide.txt) | 350 | +0.067 | +0.234 | [r01](runs/n12-08-trellis-acs64/consumer-local-codex-r01/physical/timing_summary.rpt) | +0.223 | +0.023 | +0.156 | -0.011 | Pass |
| [b0001-08-beamforming](runs/b0001-08-beamforming/consumer-local-codex-r01/guide.txt) | 300 | -1.425 | -0.814 | [r01](runs/b0001-08-beamforming/consumer-local-codex-r01/physical/timing_summary.rpt) | -0.109 | +0.041 | +1.316 | +0.705 | Setup miss |
| [b0002-08-beamforming](runs/b0002-08-beamforming/consumer-local-codex-r01/guide.txt) | 300 | -11.311 | -2.390 | [r01](runs/b0002-08-beamforming/consumer-local-codex-r01/physical/timing_summary.rpt) | +0.037 | +0.039 | +11.348 | +2.427 | Pass |
| [b0001-03-gated-ffn](runs/b0001-03-gated-ffn/consumer-local-codex-r01/guide.txt) | 275 | -0.520∗ | — | [r01](runs/b0001-03-gated-ffn/consumer-local-codex-r01/physical/timing_summary.rpt) | -0.268 | +0.019 | +0.252 | — | Setup miss |
| [b0001-04-stereo](runs/b0001-04-stereo/consumer-local-codex-r03/guide.txt) | 250 | -1.563∗ | +0.022 | [r03](runs/b0001-04-stereo/consumer-local-codex-r03/physical/timing_summary.rpt) | -0.253 | +0.019 | +1.310 | -0.275 | Setup miss |
| [b0002-04-stereo](runs/b0002-04-stereo/consumer-local-codex-r03/guide.txt) | 250 | -1.813∗ | -1.225 | [r03](runs/b0002-04-stereo/consumer-local-codex-r03/physical/timing_summary.rpt) | -0.223 | +0.015 | +1.590 | +1.002 | Setup miss |

Six of eight designs with an ordinary round-one score beat it. The trellis trailed by 0.011 ns and batch 1 stereo by 0.275 ns. The latter passed at +0.022 ns in the earlier ordinary round. This experiment therefore does not show uniformly better results than ordinary optimization. Dot96 and FIR reported hold slack of 0.000 ns at report precision.

## What changed

- Dot96 and FIR reserved space for each reply before accepting work, removing downstream stalls from the multiply and add pipelines. The sorter separated comparison from data exchange and sustained a full batch per cycle at the 32-cycle latency bound. CRC separated the pipelined data transform from its recurring state update. Trellis kept the entire 64-state recurrence on a single edge and queued output snapshots.
- Both beamformers use registered multiplication, a four-level reduction and separate complex combination logic. The batch 1 build still misses the 300 MHz target by 0.109 ns. The final FFN paths now involve accumulator clear distribution.
- Both stereo designs first used 8,960 DSPs where 4,480 were intended. Fusing the MACs fixed the resource count. The next trial still failed routing. A registered spatial readout using four adjacent accumulators per leaf then routed both designs. This trades more registers and longer scalar reads for legal routing. The compute schedules remain 163 and 192 clocks.

[Per-trial results](REVIEW.md) · [Physical diagnosis, tradeoffs and failed attempts](FOLLOWUPS.md) · [Simulation checks and methodology](README.md) · [Verified metrics](validated-review.json)

The new RTL was assembled by local Codex agents and checked with independent top-level simulations. The baseline archives had static verification. These are standalone Vivado results, with different numbers of attempts per case. They do not establish board throughput, functional equivalence or an autonomous GPT-5.3 success rate.
