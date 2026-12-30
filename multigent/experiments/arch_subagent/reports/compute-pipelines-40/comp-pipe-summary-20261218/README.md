# Compute pipeline results across 30 designs

December 18, 2026 · [Design data](designs.csv) · [All physical trials](trials.csv) · [Rebuild the tables](summarize.py)

**23 of 30 designs met timing and all 30 routed.** The unaided first builds had 7 timing passes, 19 routed setup failures and 4 routing failures. The initial block versions passed on 20 designs. Follow-ups closed QKV, attention and affine GEMM. The best block results retained all seven original passes and closed 16 of the 19 routed failures. All four originally unrouted designs still miss setup.

## Matched comparisons

Each row uses the same designs on both sides. Higher worst setup slack (WNS) is better. A timing pass requires a legal route and nonnegative setup and hold slack. The first three rows use the original agent's results alone. The last three include later no-block RTL replays with the accumulator inspector for designs that originally failed routing. The better-round comparison uses the only available result when round one is absent.

| No-block reference | Matched | Initial block version beat reference | Best block version beat reference | Median gain with best blocks (ns) | Timing passes, reference → best blocks |
|---|---:|---:|---:|---:|---:|
| First build | 26 | 24/26 | 26/26 | +1.377 | 7 → 23 |
| After one ordinary optimization | 23 | 20/23 | 22/23 | +0.653 | 8 → 20 |
| Better available round | 26 | 23/26 | 25/26 | +0.817 | 9 → 23 |
| First build including inspector replays | 30 | 26/30 | 30/30 | +1.313 | 7 → 23 |
| After one ordinary optimization including inspector replays | 26 | 21/26 | 24/26 | +0.648 | 9 → 20 |
| Better available round including inspector replays | 30 | 25/30 | 28/30 | +0.674 | 10 → 23 |

Against the best available no-block result including replays, 14 designs newly met timing and one lost it. Batch 1 stereo fell from +0.022 to −0.253 ns. Trellis also lost slack, from +0.234 to +0.223 ns, and still passed.

## Per-design timing

All values are ns. Each design links to the selected Vivado timing report. For the four original routing failures the two numbered columns show the later inspector replay, marked with an asterisk. An em dash means no measured round one. The gain is relative to the higher of the available no-block scores. Initial block failures without legal timing are labeled by stage. The affine initial version had +0.130 ns setup and failed hold at −0.033 ns.

### December 15 cohort

| Design | No-block 0 | No-block 1 | Initial block | Best block | Hold | Gain | Result | Trials |
|---|---:|---:|---:|---:|---:|---:|---|---:|
| [b0001-01-qkv](../comp-pipe-20261217/runs/b0001-01-qkv/consumer-local-codex-r02/physical/timing_summary.rpt) | -0.523 | -0.490 | Route failed | +0.024 | +0.019 | +0.514 | Pass | 5 |
| [b0001-02-attention](../comp-pipe-20261217/runs/b0001-02-attention/consumer-local-codex-r02/physical/timing_summary.rpt) | -0.986 | -0.505 | -1.657 | +0.057 | +0.028 | +0.562 | Pass | 4 |
| [b0001-06-gru](../comp-pipe-20261215/runs/b0001-06-gru/consumer-local-codex-r01/physical/timing_summary.rpt) | -1.292∗ | -1.292∗ | -1.178 | -0.650 | +0.039 | +0.642 | Setup miss | 3 |
| [b0001-09-two-tower](../comp-pipe-20261215/runs/b0001-09-two-tower/lut-reduction/physical/timing_summary.rpt) | -0.553 | -0.188 | +0.013 | +0.250 | +0.044 | +0.438 | Pass | 2 |
| [b0002-07-lstm](../comp-pipe-20261215/runs/b0002-07-lstm/fixed-source/physical/timing_summary.rpt) | -1.096 | -0.835 | -0.559 | -0.559 | +0.042 | +0.276 | Setup miss | 1 |
| [n12-02-image-window3x3](../comp-pipe-20261215/runs/n12-02-image-window3x3/r03/physical/timing_summary.rpt) | -0.183 | -0.279 | +0.894 | +0.894 | +0.014 | +1.077 | Pass | 2 |
| [n12-04-compact32](../comp-pipe-20261215/runs/n12-04-compact32/r02/physical/timing_summary.rpt) | -0.839 | -2.423 | +0.441 | +0.441 | +0.005 | +1.280 | Pass | 2 |
| [n12-10-byte-rle8](../comp-pipe-20261215/runs/n12-10-byte-rle8/r01/physical/timing_summary.rpt) | -3.324 | -3.510 | +0.758 | +0.925 | +0.015 | +4.249 | Pass | 2 |
| [n12-11-csr-spmv32x256](../comp-pipe-20261215/runs/n12-11-csr-spmv32x256/fixed-source/physical/timing_summary.rpt) | -2.785 | -2.721 | +0.913 | +0.913 | +0.002 | +3.634 | Pass | 3 |
| [toy1-d04-argmax64](../comp-pipe-20261215/runs/toy1-d04-argmax64/r03/physical/timing_summary.rpt) | +1.181 | +0.924 | +1.577 | +1.577 | +0.011 | +0.396 | Pass | 2 |

### December 17 cohort

| Design | No-block 0 | No-block 1 | Initial block | Best block | Hold | Gain | Result | Trials |
|---|---:|---:|---:|---:|---:|---:|---|---:|
| [b0001-07-lstm](../comp-pipe-20261217/runs/b0001-07-lstm/consumer-local-codex-r02/physical/timing_summary.rpt) | -2.374 | -1.638 | +0.170 | +0.170 | +0.028 | +1.808 | Pass | 1 |
| [b0002-06-gru](../comp-pipe-20261217/runs/b0002-06-gru/consumer-local-codex-r02/physical/timing_summary.rpt) | -6.652 | -1.611 | -1.422 | -1.422 | +0.045 | +0.189 | Setup miss | 1 |
| [b0002-09-two-tower](../comp-pipe-20261217/runs/b0002-09-two-tower/consumer-local-codex-r02/physical/timing_summary.rpt) | -11.098 | -2.731 | +0.236 | +0.236 | +0.037 | +2.967 | Pass | 1 |
| [n12-06-ternary-classifier128](../comp-pipe-20261217/runs/n12-06-ternary-classifier128/consumer-local-codex-r02/physical/timing_summary.rpt) | -1.914 | -1.105 | +0.373 | +0.373 | +0.005 | +1.478 | Pass | 1 |
| [n12-12-affine-gemm8x8](../comp-pipe-20261217/runs/n12-12-affine-gemm8x8/consumer-local-codex-r03/physical/timing_summary.rpt) | -3.577 | -2.509 | +0.130 | +0.167 | +0.016 | +2.676 | Pass | 2 |
| [toy1-d02-groups8x16](../comp-pipe-20261217/runs/toy1-d02-groups8x16/consumer-local-codex-r02/physical/timing_summary.rpt) | -8.877 | +0.627 | +1.555 | +1.555 | +0.000 | +0.928 | Pass | 1 |
| [toy1-d03-gemv32x128](../comp-pipe-20261217/runs/toy1-d03-gemv32x128/consumer-local-codex-r02/physical/timing_summary.rpt) | -5.073 | — | +0.577 | +0.577 | +0.000 | +5.650 | Pass | 1 |
| [toy1-d05-dot64-500mhz](../comp-pipe-20261217/runs/toy1-d05-dot64-500mhz/consumer-local-codex-r02/physical/timing_summary.rpt) | -43.624 | +0.130 | +0.440 | +0.440 | +0.000 | +0.310 | Pass | 1 |
| [toy1-h04-gemv48x192](../comp-pipe-20261217/runs/toy1-h04-gemv48x192/consumer-local-codex-r02/physical/timing_summary.rpt) | -3.362 | — | +0.575 | +0.575 | +0.000 | +3.937 | Pass | 1 |
| [toy1-h05-argmax96](../comp-pipe-20261217/runs/toy1-h05-argmax96/consumer-local-codex-r02/physical/timing_summary.rpt) | +1.086 | +1.395 | +1.639 | +1.639 | +0.010 | +0.244 | Pass | 1 |

### December 18 cohort

| Design | No-block 0 | No-block 1 | Initial block | Best block | Hold | Gain | Result | Trials |
|---|---:|---:|---:|---:|---:|---:|---|---:|
| [b0001-03-gated-ffn](../comp-pipe-20261218/runs/b0001-03-gated-ffn/consumer-local-codex-r01/physical/timing_summary.rpt) | -0.520∗ | — | -0.268 | -0.268 | +0.019 | +0.252 | Setup miss | 1 |
| [b0001-04-stereo](../comp-pipe-20261218/runs/b0001-04-stereo/consumer-local-codex-r03/physical/timing_summary.rpt) | -1.563∗ | +0.022∗ | Impl. failed | -0.253 | +0.019 | -0.275 | Setup miss | 3 |
| [b0001-08-beamforming](../comp-pipe-20261218/runs/b0001-08-beamforming/consumer-local-codex-r01/physical/timing_summary.rpt) | -1.425 | -0.814 | -0.109 | -0.109 | +0.041 | +0.705 | Setup miss | 1 |
| [b0002-04-stereo](../comp-pipe-20261218/runs/b0002-04-stereo/consumer-local-codex-r03/physical/timing_summary.rpt) | -1.813∗ | -1.225∗ | Route failed | -0.223 | +0.015 | +1.002 | Setup miss | 3 |
| [b0002-08-beamforming](../comp-pipe-20261218/runs/b0002-08-beamforming/consumer-local-codex-r01/physical/timing_summary.rpt) | -11.311 | -2.390 | +0.037 | +0.037 | +0.039 | +2.427 | Pass | 1 |
| [n12-01-adaptive-fir8x32](../comp-pipe-20261218/runs/n12-01-adaptive-fir8x32/consumer-local-codex-r01/physical/timing_summary.rpt) | +0.179 | +0.236 | +0.513 | +0.513 | +0.000 | +0.277 | Pass | 1 |
| [n12-03-stable-sort32](../comp-pipe-20261218/runs/n12-03-stable-sort32/consumer-local-codex-r01/physical/timing_summary.rpt) | +0.149 | +0.174 | +0.548 | +0.548 | +0.006 | +0.374 | Pass | 1 |
| [n12-05-packet-crc512](../comp-pipe-20261218/runs/n12-05-packet-crc512/consumer-local-codex-r01/physical/timing_summary.rpt) | +0.795 | +1.046 | +1.646 | +1.646 | +0.014 | +0.600 | Pass | 1 |
| [n12-08-trellis-acs64](../comp-pipe-20261218/runs/n12-08-trellis-acs64/consumer-local-codex-r01/physical/timing_summary.rpt) | +0.067 | +0.234 | +0.223 | +0.223 | +0.023 | -0.011 | Pass | 1 |
| [toy1-h01-dot96](../comp-pipe-20261218/runs/toy1-h01-dot96/consumer-local-codex-r01/physical/timing_summary.rpt) | +0.333 | — | +1.771 | +1.771 | +0.000 | +1.438 | Pass | 1 |

## What these results measure

The 51 Vivado attempts include 30 passing trials, 13 routed timing misses, 5 routing failures, 2 implementation failures and one placement-control timeout. Repeated trials count once per design. The initial versions are the pilot’s fixed-source arm, December 17’s r02 and December 18’s r01. The best column selects the highest legal WNS at the archived clock across all variants, including repair attempts. Failed routes never receive a numeric slack.

These are standalone implementation results. Five pilot workloads reached routed GPT‑5.3-generated RTL and passed, including one with a manual cast fix. The wider study also uses reviewed adapters and local Codex rewrites. Different retry counts, logic fixes and latency changes in some designs limit claims about automation, throughput or the specific contribution of blocks alone.

[Original pilot](../comp-pipe-20261215/STATUS.md) · [December 17 and pilot repairs](../comp-pipe-20261217/FOLLOWUPS.md) · [December 18](../comp-pipe-20261218/RESULTS.md)
