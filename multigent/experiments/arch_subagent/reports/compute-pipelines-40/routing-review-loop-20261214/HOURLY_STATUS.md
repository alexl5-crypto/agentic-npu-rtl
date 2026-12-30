# Routing review loop status

Checked 2026-12-14 07:27 CST. The local supervisor polls every 60 minutes.

| Case | Attempt | Physical status | Setup WNS (ns) | Hold slack (ns) |
|---|---|---|---:|---:|
| b0001-03-gated-ffn | r01 | Legal route. Setup misses | -0.446 | +0.028 |
| b0001-05-tracking | r01 | Legal route. Setup misses | -0.572 | +0.019 |
| b0002-05-tracking | r01 | Legal route. Setup misses | -0.195 | +0.027 |
| b0002-10-hybrid | r01 | Legal route. Setup misses | -2.044 | +0.019 |

## Finished legal routes

**b0001-03-gated-ffn / r01.** The candidate retains the previously routed column gather and clocks the temporary row payload without reset or enable. Valid and coordinate registers still qualify it. Compared with the routed parent, control sets fell from 98 to 68 and setup WNS improved from −0.520 to −0.446 ns. The parent already routed and the new build retains 4,096 DSPs. [Route report](runs/b0001-03-gated-ffn/r01/physical/route_status.rpt) · [Timing](runs/b0001-03-gated-ffn/r01/physical/timing.tsv)

**b0001-05-tracking / r01.** The implementation uses the exact previously routed RTL. The repaired readout uses contiguous 4×4 accumulator tiles and registered pairwise merges. This splits the global selector and limits each merge to two inputs. The request still captures the accumulator snapshot on acceptance. [Route report](runs/b0001-05-tracking/r01/physical/route_status.rpt) · [Timing](runs/b0001-05-tracking/r01/physical/timing.tsv)

**b0002-05-tracking / r01.** The implementation uses the exact previously routed RTL. The repaired readout uses contiguous 4×4 tiles and registered pairwise merges in the original engine placement. The response controller waits for valid from the selected engine and holds the result under backpressure. [Route report](runs/b0002-05-tracking/r01/physical/route_status.rpt) · [Timing](runs/b0002-05-tracking/r01/physical/timing.tsv)

**b0002-10-hybrid / r01.** The implementation uses the exact previously routed RTL. The combined repair preserves synchronous GEMV operand memories as BRAM banks and gathers four adjacent rows within one GEMM column before registered pairwise merges. The prior failing version used 80 BRAM tiles. The repaired version uses 338 and retains 4,096 DSPs. The build measures the combined repair. [Route report](runs/b0002-10-hybrid/r01/physical/route_status.rpt) · [Timing](runs/b0002-10-hybrid/r01/physical/timing.tsv)

