# Ten additional U280 designs · December 18

Updated 2026-12-18 12:19:08 CST.

Timing values are in ns. A positive change indicates better worst setup slack. FFN and the two stereo baselines had no original route. Their comparisons use the first legal inspector replay, marked with an asterisk. Only legal routes receive timing scores. Each retry has a separate row. [Experiment notes](README.md)

| Workload | Trial | State | First routed | Ordinary round 1 | Setup | Hold | Change |
|---|---|---|---:|---:|---:|---:|---:|
| [toy1-h01-dot96](runs/toy1-h01-dot96/consumer-local-codex-r01) | r01 | PASS | +0.333 | — | +1.771 | +0.000 | +1.438 |
| [n12-01-adaptive-fir8x32](runs/n12-01-adaptive-fir8x32/consumer-local-codex-r01) | r01 | PASS | +0.179 | +0.236 | +0.513 | +0.000 | +0.334 |
| [n12-03-stable-sort32](runs/n12-03-stable-sort32/consumer-local-codex-r01) | r01 | PASS | +0.149 | +0.174 | +0.548 | +0.006 | +0.399 |
| [n12-05-packet-crc512](runs/n12-05-packet-crc512/consumer-local-codex-r01) | r01 | PASS | +0.795 | +1.046 | +1.646 | +0.014 | +0.851 |
| [n12-08-trellis-acs64](runs/n12-08-trellis-acs64/consumer-local-codex-r01) | r01 | PASS | +0.067 | +0.234 | +0.223 | +0.023 | +0.156 |
| [b0001-08-beamforming](runs/b0001-08-beamforming/consumer-local-codex-r01) | r01 | TIMING_FAILED | -1.425 | -0.814 | -0.109 | +0.041 | +1.316 |
| [b0002-08-beamforming](runs/b0002-08-beamforming/consumer-local-codex-r01) | r01 | PASS | -11.311 | -2.390 | +0.037 | +0.039 | +11.348 |
| [b0001-03-gated-ffn](runs/b0001-03-gated-ffn/consumer-local-codex-r01) | r01 | TIMING_FAILED | -0.520∗ | — | -0.268 | +0.019 | +0.252 |
| [b0001-04-stereo](runs/b0001-04-stereo/consumer-local-codex-r01) | r01 | IMPLEMENTATION_FAILED | -1.563∗ | +0.022 | — | — | — |
| [b0001-04-stereo](runs/b0001-04-stereo/consumer-local-codex-r02) | r02 | ROUTING_FAILED | -1.563∗ | +0.022 | — | — | — |
| [b0001-04-stereo](runs/b0001-04-stereo/consumer-local-codex-r03) | r03 | TIMING_FAILED | -1.563∗ | +0.022 | -0.253 | +0.019 | +1.310 |
| [b0002-04-stereo](runs/b0002-04-stereo/consumer-local-codex-r01) | r01 | ROUTING_FAILED | -1.813∗ | -1.225 | — | — | — |
| [b0002-04-stereo](runs/b0002-04-stereo/consumer-local-codex-r02) | r02 | ROUTING_FAILED | -1.813∗ | -1.225 | — | — | — |
| [b0002-04-stereo](runs/b0002-04-stereo/consumer-local-codex-r03) | r03 | TIMING_FAILED | -1.813∗ | -1.225 | -0.223 | +0.015 | +1.590 |
