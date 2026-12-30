# Automatic placement runs on the U280

Updated 2026-12-18 00:24:19 CST.

The first row isolates the QKV placement change. Ten additional workloads and fresh QKV and Attention revisions use the local Codex agent. Three Vivado slots serve verified candidates. Timing values are in ns. Earlier baselines had static checks only. Only legal routes receive timing scores.

| Workload | Arm | Status | First WNS | Ordinary round one | New WNS | New hold slack | Δ WNS vs first |
|---|---|---|---:|---:|---:|---:|---:|
| [b0001-01-qkv](runs/b0001-01-qkv/same-rtl-auto-place) | Same RTL | TIMEOUT | -0.523 | -0.490 | — | — | — |
| [toy1-d02-groups8x16](runs/toy1-d02-groups8x16/consumer-local-codex-r02) | Local agent | PASS | -8.877 | +0.627 | +1.555 | +0.000 | +10.432 |
| [toy1-d05-dot64-500mhz](runs/toy1-d05-dot64-500mhz/consumer-local-codex-r02) | Local agent | PASS | -43.624 | +0.130 | +0.440 | +0.000 | +44.064 |
| [toy1-h05-argmax96](runs/toy1-h05-argmax96/consumer-local-codex-r02) | Local agent | PASS | +1.086 | +1.395 | +1.639 | +0.010 | +0.553 |
| [toy1-d03-gemv32x128](runs/toy1-d03-gemv32x128/consumer-local-codex-r02) | Local agent | PASS | -5.073 | — | +0.577 | +0.000 | +5.650 |
| [toy1-h04-gemv48x192](runs/toy1-h04-gemv48x192/consumer-local-codex-r02) | Local agent | PASS | -3.362 | — | +0.575 | +0.000 | +3.937 |
| [n12-06-ternary-classifier128](runs/n12-06-ternary-classifier128/consumer-local-codex-r02) | Local agent | PASS | -1.914 | -1.105 | +0.373 | +0.005 | +2.287 |
| [n12-12-affine-gemm8x8](runs/n12-12-affine-gemm8x8/consumer-local-codex-r02) | Local agent | TIMING_FAILED | -3.577 | -2.509 | +0.130 | -0.033 | +3.707 |
| [b0001-07-lstm](runs/b0001-07-lstm/consumer-local-codex-r02) | Local agent | PASS | -2.374 | -1.638 | +0.170 | +0.028 | +2.544 |
| [b0002-06-gru](runs/b0002-06-gru/consumer-local-codex-r02) | Local agent | TIMING_FAILED | -6.652 | -1.611 | -1.422 | +0.045 | +5.230 |
| [b0002-09-two-tower](runs/b0002-09-two-tower/consumer-local-codex-r02) | Local agent | PASS | -11.098 | -2.731 | +0.236 | +0.037 | +11.334 |
| [b0001-01-qkv](runs/b0001-01-qkv/consumer-local-codex-r02) | Local agent | PASS | -0.523 | -0.490 | +0.024 | +0.019 | +0.547 |
| [b0001-02-attention](runs/b0001-02-attention/consumer-local-codex-r02) | Local agent | PASS | -0.986 | -0.505 | +0.057 | +0.028 | +1.043 |
