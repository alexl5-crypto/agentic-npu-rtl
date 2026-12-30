# Third compute pipeline cohort · December 18, 2026

[Final results](RESULTS.md) · [Implementation status](STATUS.md) · [Baseline timing values](references.json) · [Agent instructions](drivers/consumer-local-rule.md) · [Local worker](drivers/campaign.py)

This cohort contains ten design IDs absent from the two prior compute pipeline cohorts. Five are large matrix workloads and five are streaming or recurrent workloads. The local Codex agents inspect the public contract, source and critical paths, select or build a reusable pipeline, integrate it, and check full-size arithmetic and control before implementation. These local tests are separate from the archived static-only runs. No external model calls are needed.

The original targets, clock periods, I/O constraints and Vivado recipe are retained. Placement is automatic. Up to three workers share the implementation queue. Setup improvement means strictly higher routed worst setup slack than iteration zero. Routing recovery is tracked separately for the two stereo designs and FFN, whose initial runs lacked legal timing. For those three a new run is also compared with the first legal inspector replay. Negative hold or a missing legal route triggers review. A positive setup gain with a remaining timing violation is an improvement with timing still open.

The ten designs include five passing references, so preserving the original clock alone does not count as improvement. Revisions are recorded separately. Tests use standalone U280 implementations and cannot establish board throughput or the success rate of an autonomous model.

[Verified builds](verified-inputs.json) · [Half-hour comparisons](REVIEW.md) · [Poll history](review.jsonl)

## Simulation checks

| Workload and design guide | First routed WNS (ns) | Reference | Full-size simulation |
|---|---:|---|---|
| [toy1-h01-dot96](runs/toy1-h01-dot96/consumer-local-codex-r01/guide.txt) | +0.333 | original | PASS dot96 checked 959 results, flushed 16 |
| [n12-01-adaptive-fir8x32](runs/n12-01-adaptive-fir8x32/consumer-local-codex-r01/guide.txt) | +0.179 | original | PASS FIR checked=978 channels=7824 aborted=16 |
| [n12-03-stable-sort32](runs/n12-03-stable-sort32/consumer-local-codex-r01/guide.txt) | +0.149 | original | PASS stable sort checked=751 records=24032 max_ready_latency=32 aborted=64 |
| [n12-05-packet-crc512](runs/n12-05-packet-crc512/consumer-local-codex-r01/guide.txt) | +0.795 | original | PASS CRC beats=2740 packets=587 max_ready_latency=6 aborted=10 |
| [n12-08-trellis-acs64](runs/n12-08-trellis-acs64/consumer-local-codex-r01/guide.txt) | +0.067 | original | PASS trellis jobs=23 responses=1518 aborted=2 max_ready_latency=3 |
| [b0001-08-beamforming](runs/b0001-08-beamforming/consumer-local-codex-r01/guide.txt) | -1.425 | original | PASS beamforming K=512 checked 771 results, panel writes 8320 plus repeated load at launch |
| [b0002-08-beamforming](runs/b0002-08-beamforming/consumer-local-codex-r01/guide.txt) | -11.311 | original | PASS beamforming K=1024 checked 771 results, panel writes 16640 plus repeated load at launch |
| [b0001-03-gated-ffn](runs/b0001-03-gated-ffn/consumer-local-codex-r01/guide.txt) | -0.520 | inspector replay | PASS FFN two concurrent 32x64 K=64 engines, exact results=12288, loads=768, response stall cycles=19706, request stall cycles=93373, reset drops=1, launch-to-done=159 |
| [b0001-04-stereo](runs/b0001-04-stereo/consumer-local-codex-r01/guide.txt) | -1.563 | inspector replay | PASS stereo K=64 4480 lanes, 4491 replies, 280 stall cycles, 163 compute clocks, overlap, reset and accumulation |
| [b0002-04-stereo](runs/b0002-04-stereo/consumer-local-codex-r01/guide.txt) | -1.813 | inspector replay | PASS stereo K=96 4480 lanes, 4491 replies, 309 stall cycles, 192 compute clocks, overlap, reset and accumulation |

Both stereo variants and FFN also correct operand timing issues found during integration. Stereo K=64 uses three response cycles instead of two. Stereo K=96 signals busy at launch with the same completion edge. Batch 2 beamforming waits for valid results before accepting early reads. Treat these as combined function and timing interventions. Full-size simulation is a sampled check, not a proof of equivalence.

[Failure analysis and corrective runs](FOLLOWUPS.md)
