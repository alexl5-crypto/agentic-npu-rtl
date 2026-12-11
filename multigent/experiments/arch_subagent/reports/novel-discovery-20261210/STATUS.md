# Novel discovery: twelve-run status

Updated 2026-12-11T05:31:18.358336+00:00 (UTC).

| Design | Worker/status | Stage | RTL0 | PPA0 | RTL1 | PPA1 |
|---|---|---|---|---|---|---|
| n12-01-adaptive-fir8x32 | FAILED | final_report | — | NOT_STARTED | — | NOT_STARTED |
| n12-02-image-window3x3 | FAILED | final_report | — | NOT_STARTED | — | NOT_STARTED |
| n12-03-stable-sort32 | FAILED | final_report | — | NOT_STARTED | — | NOT_STARTED |
| n12-04-compact32 | FAILED | final_report | — | NOT_STARTED | — | NOT_STARTED |
| n12-05-packet-crc512 | FAILED | final_report | — | NOT_STARTED | — | NOT_STARTED |
| n12-06-ternary-classifier128 | FAILED | final_report | — | NOT_STARTED | — | NOT_STARTED |
| n12-07-histogram16x512 | FAILED | final_report | — | NOT_STARTED | — | NOT_STARTED |
| n12-08-trellis-acs64 | PPA_TARGET_REACHED_UNVERIFIED | final_report | ready | ready: 0.067 ns | ready | ready: 0.234 ns |
| n12-09-check-node16x12 | FAILED | final_report | — | NOT_STARTED | — | NOT_STARTED |
| n12-10-byte-rle8 | FAILED | final_report | — | NOT_STARTED | — | NOT_STARTED |
| n12-11-csr-spmv32x256 | PPA_TARGET_UNMET_UNVERIFIED | final_report | ready | ready: -2.785 ns | ready | ready: -2.721 ns |
| n12-12-affine-gemm8x8 | FAILED | final_report | — | NOT_STARTED | — | NOT_STARTED |

Complete four-tuples: **2/12**. Two finished implementation attempts: **2/12**.
Workers live (including slot waits): 0. API calls: 65; configured cap $30, accounting estimate $7.215.

All functional verification is NOT_RUN. Failed routes retain diagnostics and null PPA; pending slots are not complete results.
The local monitor makes no API calls. Arithmetic correctness and public latency/throughput remain unverified.
