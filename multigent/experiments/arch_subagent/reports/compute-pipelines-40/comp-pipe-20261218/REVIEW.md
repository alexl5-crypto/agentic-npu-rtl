# Third cohort · routed comparisons

Checked 2026-12-18 12:17:47 CST. Values are ns. Higher setup and hold margins are better. First means the original report for seven designs and the first routed inspector replay for FFN and both stereo cases. An improved setup score can remain below zero. [Methods and follow-ups](README.md) · [Source-bound measurements](validated-review.json)

| Design | Trial | Status | First | Ordinary 1 | New setup | Hold | Change | Decision |
|---|---|---|---:|---:|---:|---:|---:|---|
| toy1-h01-dot96 | [r01](runs/toy1-h01-dot96/consumer-local-codex-r01/physical) | PASS | +0.333 | — | +1.771 | +0.000 | +1.438 | Improved |
| n12-01-adaptive-fir8x32 | [r01](runs/n12-01-adaptive-fir8x32/consumer-local-codex-r01/physical) | PASS | +0.179 | +0.236 | +0.513 | +0.000 | +0.334 | Improved |
| n12-03-stable-sort32 | [r01](runs/n12-03-stable-sort32/consumer-local-codex-r01/physical) | PASS | +0.149 | +0.174 | +0.548 | +0.006 | +0.399 | Improved |
| n12-05-packet-crc512 | [r01](runs/n12-05-packet-crc512/consumer-local-codex-r01/physical) | PASS | +0.795 | +1.046 | +1.646 | +0.014 | +0.851 | Improved |
| n12-08-trellis-acs64 | [r01](runs/n12-08-trellis-acs64/consumer-local-codex-r01/physical) | PASS | +0.067 | +0.234 | +0.223 | +0.023 | +0.156 | Improved |
| b0001-08-beamforming | [r01](runs/b0001-08-beamforming/consumer-local-codex-r01/physical) | TIMING_FAILED | -1.425 | -0.814 | -0.109 | +0.041 | +1.316 | Improved |
| b0002-08-beamforming | [r01](runs/b0002-08-beamforming/consumer-local-codex-r01/physical) | PASS | -11.311 | -2.390 | +0.037 | +0.039 | +11.348 | Improved |
| b0001-03-gated-ffn | [r01](runs/b0001-03-gated-ffn/consumer-local-codex-r01/physical) | TIMING_FAILED | -0.520∗ | — | -0.268 | +0.019 | +0.252 | Improved |
| b0001-04-stereo | [r01](runs/b0001-04-stereo/consumer-local-codex-r01/physical) | IMPLEMENTATION_FAILED | -1.563∗ | +0.022 | — | — | — | Review failure |
| b0001-04-stereo | [r02](runs/b0001-04-stereo/consumer-local-codex-r02/physical) | ROUTING_FAILED | -1.563∗ | +0.022 | — | — | — | Review failure |
| b0001-04-stereo | [r03](runs/b0001-04-stereo/consumer-local-codex-r03/physical) | TIMING_FAILED | -1.563∗ | +0.022 | -0.253 | +0.019 | +1.310 | Improved |
| b0002-04-stereo | [r01](runs/b0002-04-stereo/consumer-local-codex-r01/physical) | ROUTING_FAILED | -1.813∗ | -1.225 | — | — | — | Review failure |
| b0002-04-stereo | [r02](runs/b0002-04-stereo/consumer-local-codex-r02/physical) | ROUTING_FAILED | -1.813∗ | -1.225 | — | — | — | Review failure |
| b0002-04-stereo | [r03](runs/b0002-04-stereo/consumer-local-codex-r03/physical) | TIMING_FAILED | -1.813∗ | -1.225 | -0.223 | +0.015 | +1.590 | Improved |
