# Comp pipe experiment status

Checked 2026-12-16 21:03 CST.

| Case | Arm | Status | WNS (ns) | Δ vs archived baseline | Δ vs archived round one |
|---|---|---|---:|---:|---:|
| b0001-01-qkv | consumer-local-codex-r01 | IMPLEMENTATION_FAILED | — | — | — |
| b0001-01-qkv | consumer-local-r01 | Selecting or awaiting a retry | — | — | — |
| b0001-01-qkv | engine-slrs | TIMING_FAILED | -1.677 | -1.154 | -1.187 |
| b0001-01-qkv | fixed-source | ROUTING_FAILED | — | — | — |
| b0001-01-qkv | profile-r01 | MATCH | — | — | — |
| b0001-01-qkv | profile-r02 | MATCH | — | — | — |
| b0001-01-qkv | r01 | Selecting or awaiting a retry | — | — | — |
| b0001-01-qkv | r02 | REVISION_REQUIRED | — | — | — |
| b0001-02-attention | consumer-local-codex-r01 | TIMING_FAILED | -1.754 | -0.768 | -1.249 |
| b0001-02-attention | consumer-local-r01 | Selecting or awaiting a retry | — | — | — |
| b0001-02-attention | fixed-source | TIMING_FAILED | -1.657 | -0.671 | -1.152 |
| b0001-02-attention | profile-r01 | MATCH | — | — | — |
| b0001-02-attention | profile-r02 | MISMATCH | — | — | — |
| b0001-02-attention | profile-r03 | MATCH | — | — | — |
| b0001-02-attention | r01 | Selecting or awaiting a retry | — | — | — |
| b0001-02-attention | r02 | REVISION_REQUIRED | — | — | — |
| b0001-02-attention | staged-readout | TIMING_FAILED | -1.269 | -0.283 | -0.764 |
| b0001-06-gru | consumer-local-codex-r01 | TIMING_FAILED | -0.650 | No unaided route | +0.642 |
| b0001-06-gru | consumer-local-r01 | Selecting or awaiting a retry | — | — | — |
| b0001-06-gru | fixed-source | TIMING_FAILED | -1.178 | No unaided route | +0.114 |
| b0001-06-gru | profile-r01 | MATCH | — | — | — |
| b0001-06-gru | profile-r02 | MATCH | — | — | — |
| b0001-06-gru | r01 | Selecting or awaiting a retry | — | — | — |
| b0001-06-gru | r02 | REVISION_REQUIRED | — | — | — |
| b0001-06-gru | registered-load | ROUTING_FAILED | — | — | — |
| b0001-09-two-tower | fixed-source | PASS | +0.013 | +0.566 | +0.201 |
| b0001-09-two-tower | lut-reduction | PASS | +0.250 | +0.803 | +0.438 |
| b0001-09-two-tower | profile-r01 | MATCH | — | — | — |
| b0001-09-two-tower | profile-r02 | MATCH | — | — | — |
| b0001-09-two-tower | r01 | Selecting or awaiting a retry | — | — | — |
| b0001-09-two-tower | r02 | REVISION_REQUIRED | — | — | — |
| b0002-07-lstm | fixed-source | TIMING_FAILED | -0.559 | +0.537 | +0.276 |
| b0002-07-lstm | profile-r01 | MATCH | — | — | — |
| b0002-07-lstm | profile-r02 | MATCH | — | — | — |
| b0002-07-lstm | r01 | Selecting or awaiting a retry | — | — | — |
| b0002-07-lstm | r02 | REVISION_REQUIRED | — | — | — |
| n12-02-image-window3x3 | fixed-source | PASS | +0.894 | +1.077 | +1.173 |
| n12-02-image-window3x3 | profile-r01 | MATCH | — | — | — |
| n12-02-image-window3x3 | r01 | REVISION_REQUIRED | — | — | — |
| n12-02-image-window3x3 | r02 | Selecting or awaiting a retry | — | — | — |
| n12-02-image-window3x3 | r03 | PASS | +0.894 | +1.077 | +1.173 |
| n12-04-compact32 | fixed-source | PASS | +0.441 | +1.280 | +2.864 |
| n12-04-compact32 | profile-r01 | MATCH | — | — | — |
| n12-04-compact32 | r01 | REVISION_REQUIRED | — | — | — |
| n12-04-compact32 | r02 | PASS | +0.441 | +1.280 | +2.864 |
| n12-10-byte-rle8 | fixed-source | PASS | +0.758 | +4.082 | +4.268 |
| n12-10-byte-rle8 | profile-r01 | MATCH | — | — | — |
| n12-10-byte-rle8 | r01 | PASS | +0.925 | +4.249 | +4.435 |
| n12-11-csr-spmv32x256 | banked-storage | PASS | +0.299 | +3.084 | +3.020 |
| n12-11-csr-spmv32x256 | fixed-source | PASS | +0.913 | +3.698 | +3.634 |
| n12-11-csr-spmv32x256 | profile-r01 | MATCH | — | — | — |
| n12-11-csr-spmv32x256 | profile-r02 | MATCH | — | — | — |
| n12-11-csr-spmv32x256 | r01 | Selecting or awaiting a retry | — | — | — |
| n12-11-csr-spmv32x256 | r02 | PASS | +0.146 | +2.931 | +2.867 |
| toy1-d04-argmax64 | fixed-source | PASS | +1.577 | +0.396 | +0.653 |
| toy1-d04-argmax64 | profile-r01 | MATCH | — | — | — |
| toy1-d04-argmax64 | r01 | REVISION_REQUIRED | — | — | — |
| toy1-d04-argmax64 | r02 | REVISION_REQUIRED | — | — | — |
| toy1-d04-argmax64 | r03 | PASS | +1.577 | +0.396 | +0.653 |
