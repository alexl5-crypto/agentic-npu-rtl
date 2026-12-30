# FFN and hybrid patch-up regression · December 14, 2026

This campaign reruns the two failed independent lines under corrected source and mapped-design checks. GPT-5.3 generated both candidates from failing source snapshots with the prior legal implementations as references. Both outputs matched those references byte for byte. FFN starts at the first failed inspector rewrite. Hybrid starts with the staged readout-only version that aborted routing at congestion level 7.

The source inspector uses the corrected subscript parser and bounds the number of raw accumulator words per supported registered capture. It rejects FFN’s four 512-input gathers and finds the earlier hybrid’s indexed read from 128 accumulators. The regenerated FFN has 64 column captures at 32 words per register. Hybrid's generate-scoped gathers require independent review, resolved here by comparing the actual candidate to the exact previously reviewed and tested source.

The Vivado pre-route step checks mapped DSP count, command fanout and FFN hard-mux use, as well as GEMV block-memory mapping for hybrid. A rejected or unknown result stops the bundle before route. The thresholds are tied to the pinned U280 cases. Full function is unverified in this static and focused-check routing experiment.

The [final status](STATUS.md) records both legal routes and both mapped-check passes. The hourly local watcher read the queue and physical files without calling the API and exited after the second legal route. The [archived check results](archived-check-results.json) record calibration against the saved failures and legal implementations.

| Design | Clock | Setup WNS | Hold slack | Mapped evidence |
|---|---:|---:|---:|---|
| Gated FFN | 275 MHz | −0.446 ns | +0.028 ns | 4,096 DSPs, 96 BRAM tiles, 384 MUXF8s, 1,270 maximum observed matching command sinks |
| Batch 2 hybrid | 250 MHz | −2.044 ns | +0.019 ns | 4,096 DSPs, 338 BRAM tiles with 258 in GEMV, zero GEMV LUTRAM LUTs, 3,543 maximum observed matching command sinks |

Both source manifests match their result records. Vivado reported full routing, zero routing errors, and zero critical DRCs. Both complete metric records matched the earlier legal reference builds. The replay tests the corrected checks and guidance on these known repairs. Both still miss setup at the requested clocks.
