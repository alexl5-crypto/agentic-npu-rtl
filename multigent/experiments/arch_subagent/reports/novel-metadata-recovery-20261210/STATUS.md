# novel-metadata-recovery-20261210: 9-run status

Updated 2026-12-11T05:52:33.500420+00:00 (UTC).

| Design | Worker/status | Stage | RTL0 | PPA0 | RTL1 | PPA1 |
|---|---|---|---|---|---|---|
| meta-r1-n12-01-adaptive-fir8x32 | ACTIVE | rtl_generator | — | NOT_STARTED | — | NOT_STARTED |
| meta-r1-n12-02-image-window3x3 | ACTIVE | rtl_generator | — | NOT_STARTED | — | NOT_STARTED |
| meta-r1-n12-03-stable-sort32 | WAITING_FOR_WORKER_SLOT | waiting | — | NOT_STARTED | — | NOT_STARTED |
| meta-r1-n12-04-compact32 | ACTIVE | synthesis | ready | RUNNING | — | NOT_STARTED |
| meta-r1-n12-05-packet-crc512 | ACTIVE | rtl_generator | — | NOT_STARTED | — | NOT_STARTED |
| meta-r1-n12-06-ternary-classifier128 | WAITING_FOR_WORKER_SLOT | waiting | — | NOT_STARTED | — | NOT_STARTED |
| meta-r1-n12-07-histogram16x512 | WAITING_FOR_WORKER_SLOT | waiting | — | NOT_STARTED | — | NOT_STARTED |
| meta-r1-n12-10-byte-rle8 | ACTIVE | contract_reviewer | — | NOT_STARTED | — | NOT_STARTED |
| meta-r1-n12-12-affine-gemm8x8 | ACTIVE | rtl_generator | — | NOT_STARTED | — | NOT_STARTED |

Complete four-tuples: **0/9**. Two finished implementation attempts: **0/9**.
Workers live (including slot waits): 9. Cohort API calls: 19, estimate $1.009. Shared cap $30; total ledger estimate $8.224.

All functional verification is NOT_RUN. Failed routes retain diagnostics and null PPA; pending slots are not complete results.
The local monitor makes no API calls. Arithmetic correctness and public latency/throughput remain unverified.
