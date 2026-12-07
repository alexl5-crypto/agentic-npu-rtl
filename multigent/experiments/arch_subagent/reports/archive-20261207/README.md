# December 7 archive scorecard

The four slots are implemented baseline RTL, legally routed baseline PPA, implemented round-one RTL and legally routed round-one PPA. The native-tuple count also requires a changed RTL set, matching physical configuration and an optimizer plan bound to the baseline. Archived standalone measurements and controlled-arm comparisons have their own populations.

| Population | Records | Implementation entries | Routed datapoints | Complete native tuples |
|---|---:|---:|---:|---:|
| gemm_original | 20 | 36 | 18 | 9 |
| historical_guidance_arm | 10 | 10 | 8 | 0 |
| inspector_replay | 7 | 11 | 7 | 3 |
| native_shell | 1 | 1 | 0 | 0 |
| routing_recovery_debug | 1 | 3 | 0 | 0 |
| supplemental_measurement | 9 | 9 | 9 | 0 |
| temporary_generation | 2 | 0 | 0 | 0 |
| temporary_selector_arm | 4 | 4 | 3 | 0 |
| toy_original | 10 | 13 | 13 | 5 |

[All trajectory rows](trajectories.csv) · [Attempts and metrics](attempts.csv) · [Paired comparisons](pairs.csv)

| Record | Historical status | Four slots | WNS0 (ns) | WNS1 (ns) |
|---|---|---|---:|---:|
| [b0001-01-qkv](../../data/trajectories/b0001-01-qkv.json) | PPA_TARGET_UNMET_UNVERIFIED | yes, yes, yes, yes | -0.523 | -0.490 |
| [b0001-02-attention](../../data/trajectories/b0001-02-attention.json) | PPA_TARGET_UNMET_UNVERIFIED | yes, yes, yes, yes | -0.986 | -0.505 |
| [b0001-03-gated-ffn](../../data/trajectories/b0001-03-gated-ffn.json) | VIVADO_REPORT_INCOMPLETE | yes, —, —, — | — | — |
| [b0001-04-stereo](../../data/trajectories/b0001-04-stereo.json) | VIVADO_REPORT_INCOMPLETE | yes, —, —, — | — | — |
| [b0001-05-tracking](../../data/trajectories/b0001-05-tracking.json) | VIVADO_REPORT_INCOMPLETE | yes, —, —, — | — | — |
| [b0001-06-gru](../../data/trajectories/b0001-06-gru.json) | VIVADO_REPORT_INCOMPLETE | yes, —, —, — | — | — |
| [b0001-07-lstm](../../data/trajectories/b0001-07-lstm.json) | PPA_TARGET_UNMET_UNVERIFIED | yes, yes, yes, yes | -2.374 | -1.638 |
| [b0001-08-beamforming](../../data/trajectories/b0001-08-beamforming.json) | PPA_TARGET_UNMET_UNVERIFIED | yes, yes, yes, yes | -1.425 | -0.814 |
| [b0001-09-two-tower](../../data/trajectories/b0001-09-two-tower.json) | PPA_TARGET_UNMET_UNVERIFIED | yes, yes, yes, yes | -0.553 | -0.188 |
| [b0001-10-hybrid](../../data/trajectories/b0001-10-hybrid.json) | CONTRACT_REVIEW_BUDGET_EXHAUSTED | —, —, —, — | — | — |
| [b0002-01-qkv](../../data/trajectories/b0002-01-qkv.json) | FAILED | —, —, —, — | — | — |
| [b0002-02-attention](../../data/trajectories/b0002-02-attention.json) | FAILED | —, —, —, — | — | — |
| [b0002-03-gated-ffn](../../data/trajectories/b0002-03-gated-ffn.json) | FAILED | —, —, —, — | — | — |
| [b0002-04-stereo](../../data/trajectories/b0002-04-stereo.json) | VIVADO_REPORT_INCOMPLETE | yes, —, —, — | — | — |
| [b0002-05-tracking](../../data/trajectories/b0002-05-tracking.json) | VIVADO_REPORT_INCOMPLETE | yes, —, —, — | — | — |
| [b0002-06-gru](../../data/trajectories/b0002-06-gru.json) | PPA_TARGET_UNMET_UNVERIFIED | yes, yes, yes, yes | -6.652 | -1.611 |
| [b0002-07-lstm](../../data/trajectories/b0002-07-lstm.json) | PPA_TARGET_UNMET_UNVERIFIED | yes, yes, yes, yes | -1.096 | -0.835 |
| [b0002-08-beamforming](../../data/trajectories/b0002-08-beamforming.json) | PPA_TARGET_UNMET_UNVERIFIED | yes, yes, yes, yes | -11.311 | -2.390 |
| [b0002-09-two-tower](../../data/trajectories/b0002-09-two-tower.json) | PPA_TARGET_UNMET_UNVERIFIED | yes, yes, yes, yes | -11.098 | -2.731 |
| [b0002-10-hybrid](../../data/trajectories/b0002-10-hybrid.json) | VIVADO_REPORT_INCOMPLETE | yes, —, —, — | — | — |
| [c02-control](../../data/trajectories/c02-control.json) | TIMING_FAILED | yes, yes, —, — | -66.312 | — |
| [c02-guided](../../data/trajectories/c02-guided.json) | PASS | yes, yes, —, — | 0.033 | — |
| [c03-control](../../data/trajectories/c03-control.json) | IMPLEMENTATION_FAILED | yes, —, —, — | — | — |
| [c03-guided](../../data/trajectories/c03-guided.json) | IMPLEMENTATION_FAILED | yes, —, —, — | — | — |
| [c04-control](../../data/trajectories/c04-control.json) | TIMING_FAILED | yes, yes, —, — | -54.615 | — |
| [c04-guided](../../data/trajectories/c04-guided.json) | PASS | yes, yes, —, — | 0.035 | — |
| [c05-control](../../data/trajectories/c05-control.json) | TIMING_FAILED | yes, yes, —, — | -4.872 | — |
| [c05-guided](../../data/trajectories/c05-guided.json) | PASS | yes, yes, —, — | 0.352 | — |
| [debug-routing-gated-ffn](../../data/trajectories/debug-routing-gated-ffn.json) | SYNTHESIS_REPAIR_BUDGET_EXHAUSTED | yes, —, —, — | — | — |
| [fixed-fixed-bench-d01-baseline-v1](../../data/trajectories/fixed-fixed-bench-d01-baseline-v1.json) | PASS | —, —, —, — | — | — |
| [fixed-fixed-bench-d01-lut-reduction](../../data/trajectories/fixed-fixed-bench-d01-lut-reduction.json) | PASS | —, —, —, — | — | — |
| [fixed-fixed-bench-d03-balanced-reduction](../../data/trajectories/fixed-fixed-bench-d03-balanced-reduction.json) | TIMING_FAILED | —, —, —, — | — | — |
| [fixed-fixed-bench-d03-gemv32x128-fixed-adapter-first](../../data/trajectories/fixed-fixed-bench-d03-gemv32x128-fixed-adapter-first.json) | TIMING_FAILED | —, —, —, — | — | — |
| [fixed-fixed-bench-d05-dot64-500mhz-replay-first](../../data/trajectories/fixed-fixed-bench-d05-dot64-500mhz-replay-first.json) | TIMING_FAILED | —, —, —, — | — | — |
| [fixed-fixed-bench-d05-retimed-reduction](../../data/trajectories/fixed-fixed-bench-d05-retimed-reduction.json) | PASS | —, —, —, — | — | — |
| [fixed-lstm512-qualification-cofactor-v1](../../data/trajectories/fixed-lstm512-qualification-cofactor-v1.json) | TIMING_FAILED | —, —, —, — | — | — |
| [fixed-lstm512-qualification-native-p0-v1](../../data/trajectories/fixed-lstm512-qualification-native-p0-v1.json) | TIMING_FAILED | —, —, —, — | — | — |
| [fixed-lstm512-qualification-native-p1-v1](../../data/trajectories/fixed-lstm512-qualification-native-p1-v1.json) | TIMING_FAILED | —, —, —, — | — | — |
| [h06-control](../../data/trajectories/h06-control.json) | PASS | —, —, yes, yes | — | 0.223 |
| [h06-guided](../../data/trajectories/h06-guided.json) | PASS | —, —, yes, yes | — | 0.076 |
| [inspector-b0001-03-gated-ffn](../../data/trajectories/inspector-b0001-03-gated-ffn.json) | AWAITING_CODEX_REVIEW | yes, yes, —, — | -0.520 | — |
| [inspector-b0001-04-stereo](../../data/trajectories/inspector-b0001-04-stereo.json) | AWAITING_CODEX_REVIEW | yes, yes, yes, yes | -1.563 | 0.022 |
| [inspector-b0001-05-tracking](../../data/trajectories/inspector-b0001-05-tracking.json) | HALTED_BY_CODEX_REVIEW | yes, —, —, — | — | — |
| [inspector-b0001-06-gru](../../data/trajectories/inspector-b0001-06-gru.json) | AWAITING_CODEX_REVIEW | yes, yes, yes, yes | -1.292 | -1.292 |
| [inspector-b0002-04-stereo](../../data/trajectories/inspector-b0002-04-stereo.json) | AWAITING_CODEX_REVIEW | yes, yes, yes, yes | -1.813 | -1.225 |
| [inspector-b0002-05-tracking](../../data/trajectories/inspector-b0002-05-tracking.json) | AWAITING_CODEX_REVIEW | yes, —, —, — | — | — |
| [inspector-b0002-10-hybrid](../../data/trajectories/inspector-b0002-10-hybrid.json) | HALTED_BY_CODEX_REVIEW | —, —, —, — | — | — |
| [temporary-b0001-03-gated-ffn-control](../../data/trajectories/temporary-b0001-03-gated-ffn-control.json) | PPA_TARGET_UNMET_UNVERIFIED | yes, yes, —, — | -0.853 | — |
| [temporary-b0001-03-gated-ffn-temporary-agent](../../data/trajectories/temporary-b0001-03-gated-ffn-temporary-agent.json) | VIVADO_IMPLEMENTATION_FAILED | yes, —, —, — | — | — |
| [temporary-b0001-04-stereo-generation](../../data/trajectories/temporary-b0001-04-stereo-generation.json) | GENERATION_FAILED | —, —, —, — | — | — |
| [temporary-b0001-05-tracking-generation](../../data/trajectories/temporary-b0001-05-tracking-generation.json) | GENERATION_FAILED | —, —, —, — | — | — |
| [temporary-b0002-04-stereo-control](../../data/trajectories/temporary-b0002-04-stereo-control.json) | PPA_TARGET_UNMET_UNVERIFIED | yes, yes, —, — | -1.787 | — |
| [temporary-b0002-04-stereo-temporary-agent](../../data/trajectories/temporary-b0002-04-stereo-temporary-agent.json) | PPA_TARGET_UNMET_UNVERIFIED | yes, yes, —, — | -1.187 | — |
| [toy1-d01-dot64](../../data/trajectories/toy1-d01-dot64.json) | PPA_TARGET_REACHED_UNVERIFIED | yes, yes, yes, yes | 0.362 | 0.467 |
| [toy1-d02-groups8x16](../../data/trajectories/toy1-d02-groups8x16.json) | PPA_TARGET_REACHED_UNVERIFIED | yes, yes, yes, yes | -8.877 | 0.627 |
| [toy1-d03-gemv32x128](../../data/trajectories/toy1-d03-gemv32x128.json) | FAILED | yes, yes, —, — | -5.073 | — |
| [toy1-d04-argmax64](../../data/trajectories/toy1-d04-argmax64.json) | PPA_TARGET_REACHED_UNVERIFIED | yes, yes, yes, yes | 1.181 | 0.924 |
| [toy1-d05-dot64-500mhz](../../data/trajectories/toy1-d05-dot64-500mhz.json) | PPA_TARGET_REACHED_UNVERIFIED | yes, yes, yes, yes | -43.624 | 0.130 |
| [toy1-h01-dot96](../../data/trajectories/toy1-h01-dot96.json) | FAILED | yes, yes, —, — | 0.333 | — |
| [toy1-h02-groups6x24](../../data/trajectories/toy1-h02-groups6x24.json) | FAILED | —, —, —, — | — | — |
| [toy1-h03-groups4x48](../../data/trajectories/toy1-h03-groups4x48.json) | FAILED | —, —, —, — | — | — |
| [toy1-h04-gemv48x192](../../data/trajectories/toy1-h04-gemv48x192.json) | FAILED | yes, yes, —, — | -3.362 | — |
| [toy1-h05-argmax96](../../data/trajectories/toy1-h05-argmax96.json) | PPA_TARGET_REACHED_UNVERIFIED | yes, yes, yes, yes | 1.086 | 1.395 |
| [u55c-native-tracking](../../data/trajectories/u55c-native-tracking.json) | ROUTING_FAILED | yes, —, —, — | — | — |
