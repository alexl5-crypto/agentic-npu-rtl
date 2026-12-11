# novel-metadata-recovery-20261210: 9-run status

Updated 2026-12-11T05:47:25.035718+00:00 (UTC).

| Design | Worker/status | Stage | RTL0 | PPA0 | RTL1 | PPA1 |
|---|---|---|---|---|---|---|
| meta-r1-n12-01-adaptive-fir8x32 | PREPARED | waiting | — | NOT_STARTED | — | NOT_STARTED |
| meta-r1-n12-02-image-window3x3 | PREPARED | waiting | — | NOT_STARTED | — | NOT_STARTED |
| meta-r1-n12-03-stable-sort32 | PREPARED | waiting | — | NOT_STARTED | — | NOT_STARTED |
| meta-r1-n12-04-compact32 | PREPARED | waiting | — | NOT_STARTED | — | NOT_STARTED |
| meta-r1-n12-05-packet-crc512 | PREPARED | waiting | — | NOT_STARTED | — | NOT_STARTED |
| meta-r1-n12-06-ternary-classifier128 | PREPARED | waiting | — | NOT_STARTED | — | NOT_STARTED |
| meta-r1-n12-07-histogram16x512 | PREPARED | waiting | — | NOT_STARTED | — | NOT_STARTED |
| meta-r1-n12-10-byte-rle8 | PREPARED | waiting | — | NOT_STARTED | — | NOT_STARTED |
| meta-r1-n12-12-affine-gemm8x8 | PREPARED | waiting | — | NOT_STARTED | — | NOT_STARTED |

Complete four-tuples: **0/9**. Two finished implementation attempts: **0/9**.
Workers live (including slot waits): 0. Cohort API calls: 0, estimate $0.000. Shared cap $30; total ledger estimate $7.215.

All functional verification is NOT_RUN. Failed routes retain diagnostics and null PPA; pending slots are not complete results.
The local monitor makes no API calls. Arithmetic correctness and public latency/throughput remain unverified.
