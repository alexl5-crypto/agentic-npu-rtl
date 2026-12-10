# Readout refinement: live physical status

Updated 2026-12-09T06:43:37.696492+00:00. GPT-5.3 generation completed; this collector makes no API calls.

| Case | Candidate | Physical status | Legal routed WNS (ns) |
|---|---|---|---:|
| b0001-03-gated-ffn | r1 | IMPLEMENTATION_FAILED | — |
| b0001-05-tracking | r2 | TIMING_FAILED | -0.572 |
| b0002-05-tracking | r1 | TIMING_FAILED | -0.195 |
| b0002-10-hybrid | r4 | IMPLEMENTATION_FAILED | — |

Full arithmetic regression was not run. No WNS is accepted for an illegal route.

Final result records: 4/4. Physical jobs use the shared two-slot EDA queue.
