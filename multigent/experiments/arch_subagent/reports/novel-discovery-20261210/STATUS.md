# Novel discovery: twelve-run status

Updated 2026-12-10T06:43:49.561235+00:00 (UTC).

| Design | Worker/status | Stage | RTL0 | PPA0 | RTL1 | PPA1 |
|---|---|---|---|---|---|---|
| n12-01-adaptive-fir8x32 | FAILED | final_report | — | NOT_STARTED | — | NOT_STARTED |
| n12-02-image-window3x3 | FAILED | final_report | — | NOT_STARTED | — | NOT_STARTED |
| n12-03-stable-sort32 | FAILED | final_report | — | NOT_STARTED | — | NOT_STARTED |
| n12-04-compact32 | WAITING_FOR_WORKER_SLOT | waiting | — | NOT_STARTED | — | NOT_STARTED |
| n12-05-packet-crc512 | FAILED | final_report | — | NOT_STARTED | — | NOT_STARTED |
| n12-06-ternary-classifier128 | ACTIVE | architect | — | NOT_STARTED | — | NOT_STARTED |
| n12-07-histogram16x512 | ACTIVE | architect | — | NOT_STARTED | — | NOT_STARTED |
| n12-08-trellis-acs64 | ACTIVE | synthesis | ready | RUNNING | — | NOT_STARTED |
| n12-09-check-node16x12 | ACTIVE | contract_reviewer | — | NOT_STARTED | — | NOT_STARTED |
| n12-10-byte-rle8 | ACTIVE | architect | — | NOT_STARTED | — | NOT_STARTED |
| n12-11-csr-spmv32x256 | ACTIVE | contract_reviewer | — | NOT_STARTED | — | NOT_STARTED |
| n12-12-affine-gemm8x8 | WAITING_FOR_WORKER_SLOT | waiting | — | NOT_STARTED | — | NOT_STARTED |

Complete four-tuples: **0/12**. Two finished implementation attempts: **0/12**.
Workers live (including slot waits): 8. API calls: 31; configured cap $30, accounting estimate $3.054.

All functional verification is NOT_RUN. Failed routes retain diagnostics and null PPA; pending slots are not complete results.
The local monitor makes no API calls. Arithmetic correctness and public latency/throughput remain unverified.
