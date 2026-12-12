# novel-metadata-recovery-20261210: 9-run status

Updated 2026-12-12T19:24:57.005492+00:00 (UTC).

| Design | Worker/status | Stage | RTL0 | PPA0 | RTL1 | PPA1 |
|---|---|---|---|---|---|---|
| meta-r1-n12-01-adaptive-fir8x32 | PPA_TARGET_REACHED_UNVERIFIED | final_report | ready | ready: 0.179 ns | ready | ready: 0.236 ns |
| meta-r1-n12-02-image-window3x3 | PPA_TARGET_UNMET_UNVERIFIED | final_report | ready | ready: -0.183 ns | ready | ready: -0.279 ns |
| meta-r1-n12-03-stable-sort32 | PPA_TARGET_REACHED_UNVERIFIED | final_report | ready | ready: 0.149 ns | ready | ready: 0.174 ns |
| meta-r1-n12-04-compact32 | PPA_TARGET_UNMET_UNVERIFIED | final_report | ready | ready: -0.839 ns | ready | ready: -2.423 ns |
| meta-r1-n12-05-packet-crc512 | PPA_TARGET_REACHED_UNVERIFIED | final_report | ready | ready: 0.795 ns | ready | ready: 1.046 ns |
| meta-r1-n12-06-ternary-classifier128 | PPA_TARGET_UNMET_UNVERIFIED | final_report | ready | ready: -1.914 ns | ready | ready: -1.105 ns |
| meta-r1-n12-07-histogram16x512 | PPA_TARGET_REACHED_UNVERIFIED | final_report | ready | ready: 1.32 ns | ready | ready: 1.612 ns |
| meta-r1-n12-10-byte-rle8 | PPA_TARGET_UNMET_UNVERIFIED | final_report | ready | ready: -3.324 ns | ready | ready: -3.51 ns |
| meta-r1-n12-12-affine-gemm8x8 | PPA_TARGET_UNMET_UNVERIFIED | final_report | ready | ready: -3.577 ns | ready | ready: -2.509 ns |

Complete four-tuples: **9/9**. Two finished implementation attempts: **9/9**.
Workers live (including slot waits): 0. Cohort API calls: 45, estimate $4.555. Shared cap $30; total ledger estimate $11.771.

All functional verification is NOT_RUN. Failed routes retain diagnostics and null PPA; pending slots are not complete results.
The local monitor makes no API calls. Arithmetic correctness and public latency/throughput remain unverified.
