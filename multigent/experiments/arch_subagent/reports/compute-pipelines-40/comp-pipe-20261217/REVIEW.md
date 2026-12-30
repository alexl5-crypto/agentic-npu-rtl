# Iteration-zero comparisons

Checked 2026-12-18 00:31:37 CST. All slack values are in ns. Higher is better. A setup gain can coexist with a hold failure. A failed route has no score. The QKV same-RTL trial is a placement control. Only r02 counts toward the initial 12-design agent cohort. Later revisions are separate trials.

[Batch description](README.md) · [Corrective trials](FOLLOWUPS.md)

| Design | Trial | Status | First setup | New setup | Change | New hold | Finding |
|---|---|---|---:|---:|---:|---:|---|
| b0001-01-qkv | [consumer-local-codex-r02](runs/b0001-01-qkv/consumer-local-codex-r02/physical) | PASS | -0.523 | +0.024 | +0.547 | +0.019 | Improved |
| b0001-01-qkv | [same-rtl-auto-place](runs/b0001-01-qkv/same-rtl-auto-place/physical) | TIMEOUT | -0.523 | — | — | — | Review failure |
| b0001-02-attention | [consumer-local-codex-r02](runs/b0001-02-attention/consumer-local-codex-r02/physical) | PASS | -0.986 | +0.057 | +1.043 | +0.028 | Improved |
| b0001-07-lstm | [consumer-local-codex-r02](runs/b0001-07-lstm/consumer-local-codex-r02/physical) | PASS | -2.374 | +0.170 | +2.544 | +0.028 | Improved |
| b0002-06-gru | [consumer-local-codex-r02](runs/b0002-06-gru/consumer-local-codex-r02/physical) | TIMING_FAILED | -6.652 | -1.422 | +5.230 | +0.045 | Improved |
| b0002-09-two-tower | [consumer-local-codex-r02](runs/b0002-09-two-tower/consumer-local-codex-r02/physical) | PASS | -11.098 | +0.236 | +11.334 | +0.037 | Improved |
| n12-06-ternary-classifier128 | [consumer-local-codex-r02](runs/n12-06-ternary-classifier128/consumer-local-codex-r02/physical) | PASS | -1.914 | +0.373 | +2.287 | +0.005 | Improved |
| n12-12-affine-gemm8x8 | [consumer-local-codex-r02](runs/n12-12-affine-gemm8x8/consumer-local-codex-r02/physical) | TIMING_FAILED | -3.577 | +0.130 | +3.707 | -0.033 | Review hold |
| n12-12-affine-gemm8x8 | [consumer-local-codex-r03](runs/n12-12-affine-gemm8x8/consumer-local-codex-r03/physical) | PASS | -3.577 | +0.167 | +3.744 | +0.016 | Improved |
| toy1-d02-groups8x16 | [consumer-local-codex-r02](runs/toy1-d02-groups8x16/consumer-local-codex-r02/physical) | PASS | -8.877 | +1.555 | +10.432 | +0.000 | Improved |
| toy1-d03-gemv32x128 | [consumer-local-codex-r02](runs/toy1-d03-gemv32x128/consumer-local-codex-r02/physical) | PASS | -5.073 | +0.577 | +5.650 | +0.000 | Improved |
| toy1-d05-dot64-500mhz | [consumer-local-codex-r02](runs/toy1-d05-dot64-500mhz/consumer-local-codex-r02/physical) | PASS | -43.624 | +0.440 | +44.064 | +0.000 | Improved |
| toy1-h04-gemv48x192 | [consumer-local-codex-r02](runs/toy1-h04-gemv48x192/consumer-local-codex-r02/physical) | PASS | -3.362 | +0.575 | +3.937 | +0.000 | Improved |
| toy1-h05-argmax96 | [consumer-local-codex-r02](runs/toy1-h05-argmax96/consumer-local-codex-r02/physical) | PASS | +1.086 | +1.639 | +0.553 | +0.010 | Improved |
