# Automatic placement follow-up · December 17, 2026

[Live queue and results](STATUS.md) · [Source and clock audit](verified-inputs.json) · [Local agent instructions](drivers/consumer-local-rule.md) · [QKV Tcl diff](runs/b0001-01-qkv/same-rtl-auto-place/removed-placement.diff) · [Iteration-zero review](REVIEW.md) · [Corrective trials](FOLLOWUPS.md)

This batch contains **13 physical runs for 12 distinct designs**. Ten are additions to the December 15 pilot. QKV has two runs and Attention has one. The new RTL uses the local Codex workflow that produced the December 16 `consumer-local-codex-r01` results. The local agents examined the requests, RTL and timing paths, adapted existing compute pipelines and wrote additional components where needed. There were no external GPT-5.3 calls. This experiment measures what those designs achieve under automatic placement. It cannot measure a change in GPT-5.3 success rate.

**Final results, December 18** · All 12 revised designs improved setup WNS over iteration zero. Ten passed both setup and hold on the first revision in this batch, and 11 passed after one isolated affine hold repair. GRU still missed setup. The additional QKV placement-only control timed out. See the [design table and analysis](FOLLOWUPS.md), [14 physical trials](REVIEW.md) and [checked metrics](validated-review.json). The queue table preserves the original 13 trials.

## When placement changed

The December 15 QKV component implementation had no engine regions. It ended with [151,325 nets in conflict](../comp-pipe-20261215/runs/b0001-01-qkv/fixed-source/physical/route_status.rpt#L11) and no legal timing score. The separate engine placement experiment was prepared while that implementation was still under way. All times below are Central Standard Time on December 16.

| Time | Action |
|---|---|
| [03:06:35](../comp-pipe-20261215/runs/b0001-01-qkv/engine-slrs/preflight.vivado.log#L6) | The preflight checked three hard placement regions. Each region constrained the cells of one engine to the corresponding super logic region (SLR). Routing was free to cross boundaries. |
| [04:21:13](../comp-pipe-20261215/runs/b0001-01-qkv/engine-slrs/physical/vivado.log#L6) | The first constrained run used the same RTL. It routed legally at −1.677 ns. |
| [13:02:32](../comp-pipe-20261215/runs/b0001-01-qkv/consumer-local-codex-r01/physical/vivado.log#L6) | The next QKV run copied the parent's physical scripts, including all three region assignments. It failed initial routing. |

The [original one-off preparation](../comp-pipe-20261215/runs/b0001-01-qkv/engine-slrs/prepare.py#L44) inserted a [placement script](../comp-pipe-20261215/runs/b0001-01-qkv/engine-slrs/physical/engine-slrs.tcl#L16) and two commands. The [updated relaunch driver](../comp-pipe-20261215/drivers/consumer_local_relaunch.py#L172) now builds the tool script from the original workload archive. It also removes the old requirement for a specific number of DSPs and RAMs in each region from the generator instructions. Original run directories and logs are unchanged. A [dry-run check](drivers/audit.py) reproduced the automatic-placement Tcl from the original local QKV RTL.

The earlier Attention and GRU builds had no such placements. Their RTL grouped consumers. Attributes such as `DONT_TOUCH` protected separate registers from optimization without assigning locations. The region splits in the [timing report](../../../../../comp_pipe/attention-qkv-architecture-and-timing-20261217.md#L235) were measured after placement.

## Three follow-ups

| Build | What changed | Comparison |
|---|---|---|
| [QKV identical RTL](runs/b0001-01-qkv/same-rtl-auto-place) | Removed the floorplan source, assignment and check. The seven RTL files, clock, physical directives and pre-route diagnostics are identical. Reused the matching full-tile and focused verification receipts. | Compare to the December 16 local QKV that failed initial routing. This is the direct test of placement. |
| [QKV fresh RTL](runs/b0001-01-qkv/consumer-local-codex-r02/guide.txt) | Restored one advance signal per engine while retaining grouped clears and local error checks. The low address bits now select scores independently of response occupancy. Admission still gates the high address registers and valid token. | Compare to the same-RTL automatic replay. The two RTL edits are combined. The 9,217-result test and ten targeted admission, restart and stall checks passed. |
| [Attention fresh RTL](runs/b0001-02-attention/consumer-local-codex-r02/guide.txt) | Restored one advance signal per head and shifted a clear pulse down the 63 diagonals. Preserved 129 compute clocks and the score snapshot pipeline. | Compare to −1.754 ns and the earlier −1.269 ns build. All three use automatic placement. The new RTL passed four arithmetic and protocol checks. |

## Ten additional workloads

Nine designs missed their original setup target. Argmax96 is a positive control. Some ordinary round-one designs already met timing. The [live table](STATUS.md) retains both historical measurements where available. Each link below opens the local design guide.

| Workload | MHz | First WNS (ns) | Main change | Simulation evidence |
|---|---:|---:|---|---|
| [Eight 16-lane dots](runs/toy1-d02-groups8x16/consumer-local-codex-r02/guide.txt) | 300 | −8.877 | Per-group pipelined sums and independently reserved replies | 8,729 results with one group stalled |
| [64-lane dot](runs/toy1-d05-dot64-500mhz/consumer-local-codex-r02/guide.txt) | 500 | −43.624 | Registered products, pairwise sums and extra registers between levels | 941 results and reset with 16 in flight |
| [Argmax96](runs/toy1-h05-argmax96/consumer-local-codex-r02/guide.txt) | 300 | +1.086 | Reserve a reply slot so downstream stalls stay out of the compare tree | 727 results |
| [32×128 GEMV](runs/toy1-d03-gemv32x128/consumer-local-codex-r02/guide.txt) | 300 | −5.073 | Group-local operand delivery, registered reductions and ordered row reads | 640 results, 61 clocks against an 80-clock limit |
| [48×192 GEMV](runs/toy1-h04-gemv48x192/consumer-local-codex-r02/guide.txt) | 300 | −3.362 | Same reusable GEMV engine at a second shape | 960 results, 86 clocks against a 104-clock limit |
| [Ternary classifier](runs/n12-06-ternary-classifier128/consumer-local-codex-r02/guide.txt) | 350 | −1.914 | Grouped comparisons and a registered first-match tree | 1,622 replies and 260 rule writes |
| [Affine 8×8 GEMM](runs/n12-12-affine-gemm8x8/consumer-local-codex-r02/guide.txt) | 350 | −3.577 | Banked reads, registered zero-point subtraction and 64 parallel multiply-accumulates | 576 results and two aborts |
| [Batch 1 LSTM](runs/b0001-07-lstm/consumer-local-codex-r02/guide.txt) | 275 | −2.374 | Route accepted weight loads to local eight-row groups before RAM commit | 769 results, four early-read responses and reset recovery |
| [Batch 2 GRU](runs/b0002-06-gru/consumer-local-codex-r02/guide.txt) | 250 | −6.652 | Replace the serial DSP cascade with registered reductions and local vector copies | 18,624 loads and 578 replies |
| [Batch 2 two-tower](runs/b0002-09-two-tower/consumer-local-codex-r02/guide.txt) | 225 | −11.098 | Align vector and weight registers, pipeline four adder levels and sample local read groups | 16,640 loads and 768 results including accumulation without clear |

Each new RTL set passed an independent top-level simulation before submission. The original archives had static checks only. The tests sample the public behavior and do not prove complete equivalence. The simulations allowed nonfatal lint warnings, including existing Attention loop-variable and temporary-index warnings. The two-tower engine drains one extra edge for its new register. Its monitored compute time is 71 clocks.

## Reading the queue

The two user services `cp2-qkv-replay-1217` and `cp2-automatic-1217` share three Vivado slots. The [queue](drivers/campaign.py) admits only released candidates with matching verification and source hashes. It updates the status file locally and logs an hourly summary with no model calls. A queued design has its physical bundle prepared and waits for a free slot. The [queue log](queue.log) records starts and returns. Each build retains `physical/run.tcl`, `physical/manifest.json`, the Vivado log and the returned results when available.

All builds target the same archived U280 part and clock per workload. The [input audit](verified-inputs.json) checks the original I/O constraints where present, the top name, the full physical configuration and the exact source hashes. A successful route with negative setup or hold slack counts as a timing failure. A routing failure gets no WNS. The out-of-context results do not establish full-board timing or measured throughput.

