# Accumulator readout: architectural reassessment and sharpened GPT-5.3 repairs

Updated December 9, 2026. **All four new physical trials have finished. Both tracking designs recovered legal routing; FFN and hybrid failed routing at global congestion level 7. None met its target clock.** The trials preserve the original compute arrays and use GPT-5.3 to implement more specific readout networks. The architectural assessment below was made before these new measurements; FFN also has a separate earlier legal route at −0.520 ns.

## Completed physical outcomes

| Design | Earlier inspector attempt | Latest reviewed candidate | Did it get further? |
|---|---|---|---|
| b0001-03-gated-ffn | First patch: illegal route, 158,487 conflicts. A later separate repair routed at −0.520 ns. | r1: initial routing aborted, global congestion level 7; no accepted WNS. | **No routing recovery.** This candidate regresses relative to the previously recorded legal version. |
| b0001-05-tracking | First patch: illegal route, 98,656 conflicting nets; original unpatched baseline had four. | r2: **legal route, zero routing errors**, WNS **−0.572 ns** at 225 MHz. | **Yes: recovered routing.** Setup timing still misses. |
| b0002-05-tracking | First and subsequent repair both aborted routing at congestion level 7; original scored baseline had 19,865 conflicts. | r1: **legal route, zero routing errors**, WNS **−0.195 ns** at 225 MHz. | **Yes: recovered routing.** Setup timing still misses. |
| b0002-10-hybrid | First proposed patch halted at manual review before synthesis; original baseline had 75,030 conflicting nets. | r4: synthesis and placement completed, then initial routing aborted at congestion level 7; no accepted WNS. | **Further in the workflow**, but no legal routing recovery or measured timing result. |

The two tracking results have `routed_fully=1`, `routing_errors=0`, zero critical DRC violations and all 4,608 DSPs retained. This is **2/4 routing recoveries and 0/4 timing closures** in this new set. There are no live jobs left in these four trials. All results were collected by 00:43 on December 9, America/Chicago. Full arithmetic regression remains unrun, so these are physical implementation outcomes rather than fully verified IP acceptances.

The remaining routed bottlenecks now differ. Batch 1 tracking's worst path starts at `issue_t_d_reg[2]_replica_4` and ends in a first-row PE MAC: 5.010 ns data delay, including 3.182 ns of wiring. Batch 2 tracking's worst path starts at `rd_row_q_reg[0]` and ends at a local readout leaf register: 4.622 ns delay, including **4.012 ns of wiring, 86.8%**. Thus batch 2 has recovered routability while retaining a request-index distribution timing problem. FFN and hybrid's `IMPLEMENTATION_FAILED` wrappers both reflect actual router congestion errors (`Route 35-3`), not synthesis failure or an API stop. Their failed routes provide no accepted WNS or comparable final conflict count.

## Scope and feasibility

The [December 9 FFN/hybrid diagnosis](../ffn-hybrid-failure-20261209/README.md) adds native synthesis and placed-checkpoint evidence: FFN retains huge request-index broadcasts and increases hard-mux/control-set demand; hybrid's logical tiles are physically scattered, its worst reported congestion windows lie inside GEMM0, and a preserved RAM-bank module recovers BRAM mapping in a one-row GEMV synthesis probe. These diagnostics do not change the completed implementation outcomes above or demonstrate a new legal route.

These are the four unsuccessful cases in the seven archived inspector replays: batch 1 FFN, both tracking designs, and batch 2 hybrid. Hybrid's first candidate stopped at manual review, so it did **not** have a first patched physical failure. The [ruleset table](../../RULESETS.md) retains those distinctions.

All four frozen configurations target **U280 `xcu280-fsvh2892-2L-e`**, using Vivado 2023.2 out-of-context implementation. They are not U55C/HBM-shell builds. Physical I/O pads, shell capacity, HBM connections, and board throughput are outside these measurements. The device resource totals below come from the saved utilization reports: 9,024 DSPs, 2,016 BRAM tiles, 1,303,680 LUTs, and 2,607,360 registers. Capacity is a necessary test; placement, wiring locality, and die crossings determine whether that capacity is usable.

WNS is the worst setup slack: −0.520 ns means the slowest checked path arrives 0.520 ns late for the requested clock. A routing conflict instead means multiple nets still compete for the same wire resources. An illegally routed design has no accepted final WNS here. An SLR is a large region of the multi-die FPGA; the finite connections between regions can fill up even when DSP and memory counts fit the whole device.

| Design and frozen compute | Target | DSP demand / device | Architectural assessment |
|---|---:|---:|---|
| b0001-03-gated-ffn: two concurrent 32×64 GEMMs, K=64 | 275 MHz | 4,096 / 9,024, 45.4% | **Routability demonstrated.** A later repair routed with WNS −0.520 ns. Its remaining worst path is still accumulator readout, making a finer local pipeline a credible timing intervention. |
| b0001-05-tracking: two concurrent 48×48 GEMMs, K=64 | 225 MHz | 4,608 / 9,024, 51.1% | **Routability highly plausible.** The original implementation had only four conflicting nets. Each 2,304-DSP engine is smaller than one third of device DSP capacity. This does not prove Vivado will keep the operand/readout network local. |
| b0002-05-tracking: two concurrent 48×48 GEMMs, K=96 | 225 MHz | 4,608 / 9,024, 51.1% | **Plausible, with a stronger placement risk.** K increases operand depth and run duration, not PE count. An earlier placement exceeded a die-boundary crossing budget. A fully local readout should reduce collection pressure; an explicit engine placement/distribution experiment may still be needed. |
| b0002-10-hybrid: two 32×48 GEMMs, K=96, plus 128-row GEMV, K=1024, eight products/row/cycle | 250 MHz | 3,072 + 1,024 = 4,096 / 9,024, 45.4% | **Plausible, with two independent wiring problems.** Each GEMM needs 1,536 DSPs and the GEMV 1,024. Readout is a measured critical-path family. Shared GEMV operand/address distribution is an additional congestion suspect and can remain after readout is fixed. |

The first three patched implementations used 96 BRAM tiles each, 4.8% of the device. Their synthesized LUT use was 4.6–9.9% and register use 2.4–3.3%. These are not obvious whole-device capacity failures. DSP placement and communication remain restrictive despite low LUT/FF percentages. Fitting arithmetic does not prove the inherited arithmetic implementation is correct: FFN has a separately documented operand-wavefront defect. The present experiment preserves that compute logic and assesses routing plus focused readout behavior. It cannot establish a fully verified accelerator.

The old first-patch placed reports show the regional pressure more clearly. FFN occupied 2,048 DSPs in each of SLR1/SLR2, **66.67% per region**. Batch 1 tracking occupied 2,304 in each of SLR1/SLR2, **75% per region**. Batch 2 tracking's SLR0/SLR1 assignments occupied **80% and 75%**, respectively. Thus the two tracking designs have the same total DSP count but different regional density. For batch 2, testing SLR2 in place of SLR0 is a concrete separate placement candidate if the retained assignment remains congested. It is not included in the current source-controlled readout replay.

## Why the first repairs failed

### Batch 1 FFN

The original `result_selector` flattened the 32×64 grid and dynamically selected one 48-bit accumulator into `data1`: 2,048 possible sources per engine. The first rewrite selected among **512 raw accumulators per row-stripe register** and subsequently selected one of four stripe words. Original route conflicts were 134,054; the first patched route had **158,487**. Adding registers left the first collection regions large.

A later repair selected one of 32 rows independently in each of 64 columns, registering a complete selected row before column selection. That implementation routed legally at **−0.520 ns**, retaining all 4,096 DSPs. Its worst routed path is `GEN_ENG[1]...PE[30][47].acc_q` to `read_row_reg[47][39]`. Data delay is 4.106 ns, including **3.594 ns of wiring, 87.5%**, at a 3.636 ns clock. This is direct evidence that the residual full-height collection is too long for that placement. It supports replacing it with smaller contiguous tiles and intermediate selection registers.

### Batch 1 tracking

The original response pipe captured `c_accum[result_req_row][result_req_col]` from 2,304 possibilities. Its route missed legality by **four conflicts**. The first repair made 36 contiguous 8×8 tiles, each producing one registered 48-bit candidate. It then gathered all **36 words, 1,728 candidate bits**, at a central unregistered selector before the response pipe. The implementation grew to **98,656 conflicting nets**. Local leaf registers alone did not constrain the later collection network. The router's sampled overlap nodes also name PE accumulator outputs feeding `local_tile_acc_q`, implicating the first 64-word tile selections themselves. This motivates both smaller leaves and staged later merging; it does not establish that the final 36-way mux alone caused the regression.

The next proposed repair also changed the compute startup and removed forwarding reset/clear behavior. Manual review rejected it: residual operands can corrupt a subsequent job. That change is not an acceptable congestion repair. The new trial starts from the original frozen RTL and explicitly preserves `clear_phase`, PE forwarding, operand memories, enables, and start/done sequencing.

### Batch 2 tracking

The original source had named row and column groups, but they were all combinational before `rd1_data`. A previous placement demanded **44,590 boundary-crossing signals against 23,040 available**. A retry got through placement and ended with 19,865 conflicting nets.

That retry already preserved engine hierarchy and annotated engine 0 for SLR0 and engine 1 for SLR1 in `tracking_covariance_top.sv`. The new trial retains those exact annotations. Adding the same engine-assignment hints again would not be a new repair. Any further floorplan intervention must check actual placed cells and boundary traffic rather than infer placement from the attribute alone.

The first inspector rewrite introduced 16 registered 12×12 tiles. Each initial register still selected among 144 raw accumulators, followed by central collection. Vivado aborted at **global congestion level 7**, so there is no routed WNS. The second rewrite used 12 row-offset lanes: each lane selected among four nonadjacent rows and all 48 columns, **192 raw sources scattered across the array**. It also aborted at congestion level 7. This explains why counting pipeline stages or reducing LUTs was inadequate: the first register's producer region remained spatially broad. Die-boundary pressure is a separate residual risk that the next physical reports must test.

### Batch 2 hybrid

The original GEMM route had broad accumulator selection into top-level `read_first_val`, and the worst ten placed paths all traversed GEMM readout. The first repair introduced four GEMM stripe registers, each still selecting among 384 raw values. It left **GEMV `assign read_data_s48 = accum[read_row_idx]` unchanged**, selecting among 128 row accumulators. Both the first-value capture and the second-value sum/difference path could still consume that selector. Manual review halted before synthesis. The frozen detector had reported `NO_TRIGGER`, a false negative for this sibling branch.

Separately, most nodes in a sampled router-overlap list named the GEMV step address driving distributed weight memories. That sample is evidence of another suspect, not proof of its relative contribution. The new readout-only trial fixes both GEMM and GEMV and connects their existing valid outputs. Its physical result will determine whether operand/address distribution needs its own explicitly labeled follow-up.

There is concrete [synthesis evidence behind that memory concern](hybrid-original-memory-evidence.zip): the original hybrid log repeatedly reports **`Synth 8-6849: Infeasible attribute ram_style = "block" ... trying to implement using LUTRAM`** for GEMV weight banks. Its synthesized utilization has 38,184 LUTs implementing distributed RAM, 42,409 LUTs as memory in total, and only 80 BRAM tiles. Thus the requested block-memory declaration did not become the intended block-memory implementation. That places substantial memory and address wiring in the configurable logic beside the arithmetic. A separate follow-up should investigate the inference failure and reproduce it on one bank before changing all banks. A verified BRAM mapping and/or preserved local address registers could address a different routing barrier from result selection. The warning alone does not establish the precise inference cause, and the current readout trial deliberately preserves that memory/compute source for comparison.

The original placed utilization also exposes concentration hidden by whole-device percentages: **SLR0 held 1,536 DSPs, SLR1 held 2,560 DSPs, and SLR2 held zero**. SLR1 used 83.33% of its DSP sites. Boundary use was only 1,267 of 23,040 connections between SLR0 and SLR1, so this hybrid report does not support blaming boundary capacity exhaustion. There was available space on another region. A separate engine-placement experiment could test one GEMM in each of two regions and the GEMV in the third, preserving the scalar result ports. That is a concrete feasibility argument and a candidate remedy for local congestion, not a demonstrated route or a change included in the current trial.

### What the first patched timing reports actually show

The [30 extracted first-patch placed paths](first-patch-placed-paths.json) and [original first-patch reports, RTL and overlap excerpts](first-patch-evidence.zip) add an important distinction between route congestion and the longest estimated timing path. These are **pre-route diagnostics**, not accepted routed WNS values.

| First patched implementation | Worst placed slack | Measured path and implication |
|---|---:|---|
| FFN | −0.295 ns | B operand BRAM → first-row PE DSP multiply/accumulate, 3.878 ns data delay: 2.422 ns logic and 1.456 ns estimated wiring. All ten sampled paths are bits of this family. Even a successful readout repair can leave operand-to-MAC timing to solve. The later legal route instead led with readout, demonstrating placement-dependent competition between these families. |
| Batch 1 tracking | −1.672 ns | `busy_r` → PE DSP reset/clear (`RSTP`), 5.883 ns delay, **96.7% estimated wiring**. All ten sampled paths end at DSP clear/reset pins. A readout repair alone cannot be assumed to close this control family. |
| Batch 2 tracking | −0.185 ns | PE accumulator → `rd1_group_pick`, 4.579 ns delay, **88.5% estimated wiring**. Other sampled paths start at `rd0_col` and end at tile payload registers, exposing index distribution as well as data collection. This is direct timing support for finer local readout. |

For tracking batch 1, the expensive clear is generated by `start_pulse && !busy_r && sum_clear && bank_sel_legal_start` and reaches every PE's accumulator and forwarding clear. Removing it caused the rejected stale-operand bug. A separate follow-up can test registering the accepted clear event locally while preserving the existing startup clear phase and ensuring the clear arrives before the first enabled MAC. That requires a schedule proof and directed repeated-job checks; it is not equivalent to deleting reset. For batch 2, if request-index distribution remains dominant, per-tile request metadata replication with preserved registers is a plausible follow-up to the data tree. Neither additional change is silently included in the current readout-only trials.

## The sharpened transformation

The producer is a PE's held accumulator. The consumer is the scalar read-response interface. A request identifies one producer. The architecture needs to transport that producer's value to the consumer while holding a valid response under downstream backpressure. It does not need thousands of producers to reach a single consumer register in one clock.

```mermaid
flowchart LR
  A[Many distributed PE accumulators] --> B[Huge combinational selection]
  B --> C[One response register]
  C --> D[Response interface]
```

```mermaid
flowchart LR
  A[Contiguous 4 by 4 PE tile] --> B[Select one of at most 16 values]
  B --> C[Local 48-bit register]
  C --> D[Select between two neighboring tile registers]
  D --> E[Register]
  E --> F[Repeat pairwise registered merges across columns, then rows]
  F --> G[One held response]
```

Every leaf touches one small producer region. Every subsequent data register sees at most two preceding registered candidates. An odd unpaired node receives an equal-latency forwarding register. Request metadata and validity travel with the selected payload. A flat module wire port can remain, provided its leaves use constant local slices. A full-row snapshot or central 36-way merge fails this structural requirement.

For FFN, the leaf grid is 8×16: one leaf stage, four column-merge stages, and three row-merge stages. Both tracking designs have a 12×12 tile grid: one leaf plus four column and four row stages. Hybrid GEMMs use 8×12 tiles. Its GEMV uses contiguous groups of four row accumulators, followed by five pairwise merge stages. These are requested structures; actual emitted stages and added response cycles must be reviewed and recorded for each candidate.

Temporary payload may advance each cycle while valid bits identify useful data. Reset flushes the readout tokens and pending response. Downstream stalls hold the final response rather than freezing every leaf register. Tracking batch 1 must capture the accumulator snapshot at the request-accept edge, preserving the old behavior when a new compute job starts concurrently. Tracking batch 2's fixed response timer must wait for the selected engine's actual `result_valid`. Hybrid must issue its sum/difference reads on consecutive engine clocks, then collect both delayed responses in order, preserve signed 49-bit arithmetic, and keep the 64-bit response layout. It must retain the first-read done/error qualification through the longer return path.

This direction follows the user's requested accumulator-output pipeline. Register placement is still chosen by Vivado. RTL locality and bounded fan-in are stronger guidance, not a placement guarantee. The physical checks must confirm that registers survive optimization, arithmetic remains observable, and die-boundary/operand networks do not become the next limiting family.

| Readout | Original maximum raw accumulator words before first data register | First proposed patch | New reviewed RTL |
|---|---:|---:|---:|
| FFN GEMM | 2,048 | 512 per stripe | 16 per 4×4 leaf |
| Batch 1 tracking GEMM | 2,304 | 64 per 8×8 leaf, followed by central 36-word selection | 16 per leaf; at most two registered candidates per subsequent stage |
| Batch 2 tracking GEMM | 2,304 | 144 per 12×12 leaf; later proposal used 192 scattered sources | 16 per leaf; at most two registered candidates per subsequent stage |
| Hybrid GEMM | 1,536 | 384 per stripe | 16 per leaf |
| Hybrid GEMV | 128 | 128, unchanged | Four per leaf |

All later stages in the new trees select between at most two registered words. These counts describe the reviewed elaborated source structure, not measured wire lengths or congestion. The focused checks confirm data/valid selection behavior at the tested dimensions; they do not establish complete arithmetic correctness or timing closure.

## New trials and evidence

The new isolated experiment is `/mnt/storage/alex/ppa-guidance-study-20261201/accum-readout-refinement-20261208`. Each case retains original RTL and architecture hashes, the exact sharpened hint, GPT-5.3 structured responses and token usage, emitted source hashes, an independent source review, and any physical bundle. The previous December 3 campaigns and their scoped $15 ledger are untouched. The [driver](../../scripts/readout_refinement.py) uses the native RTL generator with the authorized response-latency exception and the previously tested port parser fix.

These trials include investigator analysis and case-specific hints. They test whether GPT-5.3 can implement the proposed repair; they are not an autonomous, held-out demonstration or a matched-cost comparison against ordinary optimization. Source review precedes every implementation. Static checks and focused readout checks do not constitute full arithmetic verification. Physical results require completed legal routing; placed slack remains diagnostic only.

| Case | New generation | Independent review | New physical result |
|---|---|---|---|
| b0001-03-gated-ffn | r1 emitted `result_selector` only | Approved. Actual full-size selector simulation passed 4,423 accepted requests, including reset cancellation and bubbles. | Finished: routing aborted at congestion level 7. No accepted WNS. |
| b0001-05-tracking | r1 emitted a correct tree with a broad payload CE; r2 removed that CE | r2 approved. Exact readout projection passed all 2,304 coordinates, changing snapshots, stalls and reset cancellation. | Finished: legal route, WNS −0.572 ns. |
| b0002-05-tracking | r1 emitted tree plus selected-engine valid wait | Approved. Exact readout projection returned 2,961 checked results; actual response mux passed 100 modeled requests with variable latency and backpressure. | Finished: legal route, WNS −0.195 ns. |
| b0002-10-hybrid | r1 output truncated; r2 covered both trees; r3 removed payload CEs and corrected pair issue timing; r4 corrected the done-snapshot edge | r4 approved. Engine readout projections checked 4,251 GEMM and 4,255 GEMV returns; actual top with engine response models passed 100 mixed requests, including restart/stall/reset cases. | Finished: routing aborted at congestion level 7. No accepted WNS. |

These completed outcomes have been checked against the exact reviewed sources and report hashes.

[Final collected physical status](LIVE_PHYSICAL_STATUS.md) and [local status](/mnt/storage/alex/ppa-guidance-study-20261201/accum-readout-refinement-20261208/LIVE_STATUS.md). The bounded background collector finished after validating and collecting all four results. It made no model calls and changed no RTL. Each physical job had a six-hour execution limit after queue admission; none of these outcomes was a timeout. The completed records and evidence exports were reviewed on December 9.

The focused projections retain the exact generated readout logic and replace compute with arbitrary accumulator values in the verification harness. This tests selection, validity, snapshots and stalls cheaply. The physical bundles use the complete generated engine RTL, including the unchanged compute. FFN's test instantiates its actual complete selector module. Full GEMM/GEMV arithmetic regression remains unrun. Model-reported latency is checked manually: FFN's old selector has four registered stages, despite the generation summary calling it two; the new selector has eight. Tracking batch 1 has ten data registers including final response hold, nine edge intervals from acceptance to valid. Tracking batch 2 has ten edge intervals inside the engine, plus a registered request issue and response capture in the response mux.

The first new placed report is FFN's: its ten worst sampled paths all run from operand BRAM through a PE MAC. Worst estimated slack is −0.109 ns, with 3.692 ns data delay split into 2.377 ns logic and 1.315 ns estimated wiring. This is consistent with the independent operand-to-MAC concern above. It is not a final timing result or a demonstrated congestion improvement. Synthesis retained 4,096 DSPs, 65,976 LUTs, 91,304 registers and 96 BRAM tiles. New batch 2 tracking synthesis retained 4,608 DSPs, 135,955 LUTs, 126,747 registers and 96 BRAM tiles. The additional tree registers cost area; only completed routing can establish the physical benefit.

Hybrid's initial refined guidance suggested waiting for the first result before issuing the second. Independent review corrected that advice: the longer gap could let a restarted engine overwrite the second value. The accepted candidate issues the two reads on the original consecutive sampling clocks, then waits for the pipelined returns. A final small rewrite moved done/error sampling from external request acceptance to the first engine sampling edge, matching the original implementation. These are investigator-guided development rounds, and all calls belong in the attempt count. The final candidate keeps both engine compute regions, its PE, and its eight-lane reduction byte-identical to the original source. The hybrid physical bundle also saves read-only pre-route diagnostics and a placed checkpoint so a routing abort will retain placement evidence; its implementation commands and target clock are unchanged.

The old failure explanations identify expensive structures that remained after patching. They do not isolate those structures as each router failure's sole cause. The new source-controlled trials test whether removing them improves the physical outcome.

## Inspector limits exposed by the new RTL

An [offline replay of both detector versions](detector-replay.json) used zero model calls. Both report `NO_TRIGGER` for the reviewed FFN and batch 1 tracking trees. Both still trigger on batch 2 tracking; the frozen detector triggers on hybrid's GEMM and the follow-up triggers on its GEMM and GEMV. These remaining source flags are **overestimates of each leaf's readout fan-in**: the regex graph charges a leaf for its entire named accumulator array, without resolving the constant tile base and bounded local loops in that generated instance. Batch 2 tracking's flagged `leaf_data[tr][tc]` reads at most 16 raw values, not 2,304. Hybrid's flagged leaves read at most 16 GEMM values or four GEMV values, not 1,536 or 128.

Manual source review and focused checks support the bounded structure despite those flags. Conversely, the old hybrid false negative showed that `NO_TRIGGER` cannot certify success. A production hook needs generated-instance and index-range analysis, plus inspection of later merge stages, before it can decide whether to retry a rewrite. No general-purpose detector fix is claimed in this experiment, and the frozen rule is unchanged. Physical results remain the test of congestion relief.

## Portable records and accounting

[Machine-readable status and hashes](status.json) · [FFN evidence](b0001-03-gated-ffn.zip) · [Batch 1 tracking](b0001-05-tracking.zip) · [Batch 2 tracking](b0002-05-tracking.zip) · [Hybrid evidence](b0002-10-hybrid.zip) · [Frozen runtime and replay support](replay-support.zip)

The development phase used **eight GPT-5.3 responses**: one FFN, two batch 1 tracking, one batch 2 tracking, and four hybrid. This includes the truncated hybrid response and all rejected source candidates. Recorded usage totals 214,416 input and 164,959 output tokens, including reasoning tokens in the provider's output count. Monetary cost is not inferred from these counts. All four selected physical candidates have independent approval and focused readout evidence. The four-tuples and seven historical inspector outcomes are unchanged by these development attempts.

To refresh source-bound status without any model calls, run `python3 multigent/experiments/arch_subagent/scripts/collect_readout_refinement.py --export` from the repository. Export validates reviewed source hashes, physical bundle inputs, completed result manifests and report hashes. ZIPs contain frozen contracts, original and candidate RTL, exact generation feedback/results, checks and available physical reports. Large design checkpoints stay in the lab workspace. The replay-support ZIP preserves the historical native runtime and technical instructions used here, plus the experiment driver and focused-test runner. Paths in the driver name this lab's workspaces and must be configured on another machine. Physical replay can also run the retained `run.tcl` directly with the same Vivado/device installation.
