# Latest design batch: architectures, optimization rounds and failures

December 12, 2026, America/Chicago. Scope: the **twelve novel prompts introduced in the December 10 batch**, their original attempts, the nine metadata-recovery child runs, and the subsequent optimizer audit. This report does not count the older 30 trajectories or their inspector replays again.

**Current result: 11 complete four-tuples from 12 distinct prompts, with no live design workers.** There are 22 legally routed implementations and 11 measured ordinary PPA-optimizer attempts. Five designs pass routed timing in both measured versions; six miss timing in both versions. One design, decoder check nodes, has no RTL or PPA because its architecture remains on hold.

**Two designs are now known to be functionally wrong: histogram and RLE.** Histogram is one of the five timing passes. Its read logic always returns zero, allowing synthesis to remove the counters. RLE misses timing and mishandles legal final packets in both versions. Consequently, the five timing passes must not be described as five working IPs. Full functional verification remains NOT_RUN for every trajectory.

[Machine-readable snapshot](snapshot.json) · [Exact optimization plans, RTL diffs and histogram evidence](plans-and-diffs.zip) · [Original cohort](../novel-discovery-20261210/README.md) · [Metadata recovery](../novel-metadata-recovery-20261210/README.md) · [Three-regression audit and RLE diagnostic](../optimizer-regression-audit-20261212/README.md).

## 1. What counts as a round

The intended data item is:

```text
(RTL0, PPA0, RTL1, PPA1)
```

`RTL0` is the exact source submitted for the first physical implementation. `PPA0` is its routed timing/resource result. `RTL1` is the source after one optimization opportunity. `PPA1` is its independently rerun physical result. A legal route with negative setup slack still provides a PPA point; it is a timing failure, not a missing result.

Architecture corrections, contract-review revisions and syntax repairs before the first physical submission are **not additional PPA optimization rounds**. For example, CSR SpMV needed a syntax repair before its baseline; it still has only baseline and round-one physical results. The nine recovery runs are descendants of nine original prompts, not nine new design samples.

The flow used for these results was:

```mermaid
flowchart TD
    P[Fixed design prompt and physical constraints] --> A[Architect writes architecture and interface contracts]
    A --> C[Python validation and independent contract review]
    C -->|Correction required| A
    C -->|Approved| R0[GPT-5.3 RTL Generator: baseline]
    R0 --> I0[Cheap accumulator-readout inspector]
    I0 --> S0[Static checks and elaboration]
    S0 -->|Syntax failure| D[Debugger plan and RTL repair]
    D --> I0
    S0 -->|Pass| V0[Vivado baseline: RTL0 and PPA0]
    V0 --> O[GPT-5.3 PPA Optimizer: one report-based plan]
    O --> R1[GPT-5.3 RTL Generator: implement plan]
    R1 --> I1[Inspector and static checks]
    I1 --> V1[Vivado round one: RTL1 and PPA1]
    V1 --> E[Stop at the study round limit; retain both outcomes]
```

All eleven measured pairs used the **ordinary PPA Optimizer followed by the RTL Generator**. The accumulator-readout inspector returned `NO_TRIGGER` on every recorded inspection in this cohort, including repeated inspection after the CSR syntax repair. It made no accumulator-readout rewrite calls. These pairs therefore do not demonstrate that the readout subagent helped or harmed these workloads.

The optimizer received frozen contracts, report excerpts, metrics and constraints; it did not receive RTL source. The RTL Generator received its plan and the current implementation. “The optimizer proposed X,” “the generator emitted X,” and “Vivado demonstrated improvement” are separate evidence claims.

## 2. Execution conditions and activity

| Item | Recorded scope |
|---|---|
| Distinct prompts | 12: ten non-matrix workloads, one CSR sparse matrix-vector engine, one affine GEMM |
| Flow invocations | 12 original attempts plus 9 separately labeled recovery children |
| Model | GPT-5.3-Codex only for agent generation/review/optimization |
| Device and implementation | Standalone out-of-context U280, `xcu280-fsvh2892-2L-e`, Vivado 2023.2 |
| Clock targets | 300, 350 or 400 MHz, fixed per prompt and unchanged within each pair |
| Other timing constraints | 0.10 ns clock uncertainty; 0.25 ns input/output delays |
| Verification profile | Static/lint/elaboration; no full arithmetic/protocol simulation campaign |
| Physical budget | Baseline plus at most one optimization/repair submission per trajectory |
| Physical results collected | 22 legal routes, forming 11 complete four-tuples |
| Optimization attempts measured | 11; eight improve WNS numerically, three worsen it |
| Newly closed initially failing timing cases | 0 |
| Original plus recovery API use | 110 calls; approximately $11.771 at configured accounting rates, within the shared $30 cap |
| Work performed for this report | Read-only source/report review and documentation; no new API calls or physical runs |

The API figure is a configured-rate estimate, not an invoice reconciliation. The previous RLE audit added a small investigator-authored native simulation outside the agent trajectory. This report adds a source-and-synthesis diagnosis of the histogram bug. Neither is a new optimization round.

No shell integration, HBM performance, board deployment or sustained application throughput was measured. Reported power values are Vivado estimates under its supplied/default activity, not measured board power. The resource table below focuses on LUTs, flip-flops and DSPs; all 22 recorded implementations report zero BRAM tiles.

## 3. Complete outcome table

WNS is **worst setup slack**: the remaining timing budget on the worst reported setup path. Positive is passing; negative means the path misses its requirement. Larger is better. A gain of +0.100 ns means slack improved by 0.100 ns, even if it remains negative.

An input is accepted only when both valid and ready are asserted at a clock edge outside reset. Valid means the source is presenting a real item; ready means the receiver can retain it. Backpressure means the receiver lowers ready and the source must hold the pending item stable. Logic delay is time through arithmetic/selection cells; route delay is time on the wires between them. A register boundary divides work between clock cycles. Changing combinational grouping alone does not add that boundary. LUTs implement general logic and sometimes small memories; DSPs implement dedicated arithmetic; FFs retain individual bits between clocks.

| ID / design | MHz | Baseline WNS | Round-one WNS | Change | Tuple | Current interpretation |
|---|---:|---:|---:|---:|---|---|
| 01 Adaptive FIR, 8×32 | 350 | +0.179 | +0.236 | +0.057 | Complete | Timing passes; full function unverified |
| 02 Image 3×3 window | 400 | −0.183 | −0.279 | −0.096 | Complete | Timing fails; round one regresses |
| 03 Stable sort, 32 records | 350 | +0.149 | +0.174 | +0.025 | Complete | Timing passes; full function unverified |
| 04 Stable compaction, 32 lanes | 400 | −0.839 | −2.423 | −1.584 | Complete | Timing fails; substantial regression |
| 05 Packet CRC, 512 bits/beat | 300 | +0.795 | +1.046 | +0.251 | Complete | Timing passes; full function unverified |
| 06 Ternary classifier, 128 rules | 350 | −1.914 | −1.105 | +0.809 | Complete | Meaningful timing improvement; still fails |
| 07 Histogram, 16 lanes/512 bins | 300 | +1.320 | +1.612 | +0.292 | Complete | **Timing passes on an incorrect design; counters synthesized away** |
| 08 Trellis ACS, 64 states | 350 | +0.067 | +0.234 | +0.167 | Complete | Timing passes; full function unverified |
| 09 Decoder, 16 degree-12 checks | 400 | — | — | — | Absent | Architecture/review hold before RTL |
| 10 Byte RLE, 8 bytes/beat | 350 | −3.324 | −3.510 | −0.186 | Complete | **Timing fails; both versions also fail legal-input behavior** |
| 11 CSR SpMV, 32×256 | 300 | −2.785 | −2.721 | +0.064 | Complete | Small timing improvement; still fails |
| 12 Affine GEMM, 8×8×128 | 350 | −3.577 | −2.509 | +1.068 | Complete | Meaningful mapping/timing improvement; still fails |

All WNS values and changes are in nanoseconds. All 22 routed measurements have nonnegative reported worst hold slack. That does not establish arithmetic correctness or protocol compliance.

The raw eight-improvement count includes the incorrect histogram and the three-regression count includes the incorrect RLE. These remain observations about those exact physical implementations, not an eight-of-eleven success rate for correct IP optimization.

## 4. How the original ten stops were handled

The original run completed only trellis and CSR SpMV. The other ten stopped in the architecture front end, before RTL and Vivado. Nine had generalizable metadata-admission problems; decoder had a broader lifecycle/behavior conflict.

For the nine eligible cases, the model had already proposed corrections to existing drafts. Python rejected their patch representation: adding missing lists or replacing an otherwise unchanged composite metadata object was outside its local-edit allowance. The fix admitted narrowly constrained metadata additions, while keeping schema/reference validation and fresh independent review. It did not repair RTL or change a measured hardware implementation.

| Design | Original front-end problem | Recovery path |
|---|---|---|
| FIR | Missing scalar serialization orders, coefficient role/class mismatch, lifecycle locator in the wrong namespace | Saved correction admitted; fresh review additionally scoped verification obligations to STATIC_ONLY; approved |
| Image window | Missing scalar order; frame-tag role/class mismatch | Saved correction admitted; fresh review approved |
| Stable sort | Missing scalar order, role/class mismatches, lifecycle locator namespace | Saved correction admitted; fresh review approved |
| Compaction | Six missing scalar serialization-order declarations | Saved correction admitted; fresh review approved |
| CRC | Two missing scalar orders | Saved correction admitted; fresh review made back-to-back packet acceptance normative and resolved control wording; approved |
| Classifier | Eleven missing scalar orders, role/class mismatches, missing lifecycle replacement-locator list | Saved correction admitted; fresh review approved |
| Histogram | Missing scalar job-tag order | Saved correction admitted; fresh review approved; later RTL bug described below was not caught |
| Decoder | Single-inflight lifecycle contradicted a pipelined stream; repair also dealt with excluded-input behavior | Not automatically admitted; held for architecture analysis |
| RLE | Two missing scalar tag orders | Saved correction admitted; fresh review resolved error-drain/buffer-disposition ambiguity; approved |
| Affine GEMM | Missing serialization orders on five addressed layouts and a scalar tag | Saved correction admitted; fresh review removed an unreachable illegal-tag coverage requirement; approved |

The offline replay changed **9/9 rejected saved patches into 9/9 accepted, validated draft corrections**, with zero new model calls for the replay. Fifty-nine patcher/regression tests passed. The nine subsequent physical trajectories used fresh review and ordinary generation; they were not synthesized directly from an unreviewed patch.

The initial nine draft repairs included 28 missing scalar orders and five missing custom-layout orders. A scalar `index_order: []` means the object has no tensor axes; it can still be a wide packed transaction. A lifecycle locator identifies which named operation policy an existing extension replaces. Neither field is an RTL port or an extra hardware stage.

This is evidence that the front-end patch-policy repair restored progress. It is not evidence that the accumulator-readout rule closed routing, because that rule never triggered here. None of these 22 physical submissions failed routing, so this batch also does not exercise the native routing-failure recovery branch.

## 5. Design-by-design account

### 01. Eight-channel adaptive FIR with 32 taps

**Purpose and interface.** [Prompt](../../prompts/novel-discovery-20261210/n12-01-adaptive-fir8x32/request.md). Each accepted input provides eight signed 16-bit samples, 32 signed 16-bit coefficients and a tag. For each channel, the output is the exact signed 48-bit sum of the current and previous 31 accepted samples multiplied by the coefficients supplied for that beat. History advances on accepted inputs only. The output carries all eight results. Required throughput is one whole beat per clock, with output latency at most 32 clocks.

**Baseline architecture.** `compute_top` retains per-channel sample history, captures the tap window and coefficients, computes 256 products, and reduces each channel's 32 products through registered pairwise-addition levels. The declared eight-stage path ends with output packing and aligned tag/valid state. A pipeline register holds intermediate results between clocks; its clock enable controls whether it advances. A clock enable shared by many DSP registers can become a long physical control path even when the arithmetic itself is pipelined.

**Baseline result and round one.** Baseline passes at +0.179 ns. Its worst path runs from `s6_valid_reg` through ready/control logic to a DSP clock-enable pin, with 1.999 ns of route delay versus 0.339 ns of logic delay. The optimizer asks for per-lane/per-cluster enables while retaining the arithmetic, stages and protocol. The generator adds per-stage load conditions and lane-indexed enable signals around data-register updates. Round one reaches +0.236 ns, with 376 DSPs and 4,264 FFs unchanged.

**Interpretation.** Small measured margin improvement on a passing baseline. The RTL introduces local enable names, but equivalent expressions can be merged by synthesis; this result does not prove physically independent enable trees or a transferable deterministic repair. Coefficient/history alignment and stall behavior remain functionally unverified. The original front-end stop was recovered; neither measured implementation fails timing.

### 02. Streaming 3×3 image-window sum

**Purpose and interface.** [Prompt](../../prompts/novel-discovery-20261210/n12-02-image-window3x3/request.md). Accept a 32×32 frame of unsigned pixels in row-major order and return the exact sum of each valid 3×3 window, with its coordinates and frame tag. Borders without a complete neighborhood do not produce a result: 1,024 input pixels produce 900 outputs. The engine must sustain one pixel per clock and retire the last result within 1,100 clocks with no stalls.

**Baseline architecture.** Line buffers retain preceding image rows; horizontal history supplies preceding columns. Current column/row state selects the nine pixels. A combinational sum produces the candidate result. A holding register preserves a result during backpressure, but the ready-sink path can expose the current candidate directly at the output. Thus the hold register does not break every line-buffer-read-to-output path.

**Round one.** Baseline misses by −0.183 ns. The optimizer asks for three explicit three-pixel row sums and a final balanced addition, with validity separated from payload selection. The generator implements that arithmetic structure without a new register boundary. Logic delay falls from 0.941 to 0.796 ns, but route delay rises from 1.327 to 1.569 ns. The same worst endpoint pair remains, `in_col_reg[1]/C → out_sum[11]`. WNS worsens to −0.279 ns.

**Failure and limit.** Both versions miss setup timing; the rewrite does not remove the unregistered address/read/add/output path. This is a mixed result, not proof that balanced addition is intrinsically bad. A registered read/sum/output boundary is a plausible next candidate, but has not been tested. The architecture froze final retirement alongside the 1,024th accepted pixel, stricter than the prompt's 1,100-clock bound; that internal requirement would need an explicit amendment before changing latency.

### 03. Stable sorter for 32 key/payload records

**Purpose and interface.** [Prompt](../../prompts/novel-discovery-20261210/n12-03-stable-sort32/request.md). Each input transaction contains 32 unsigned 16-bit keys, 32 opaque 16-bit payloads and a tag. Return all records in ascending key order. Equal keys retain original lane order, and payloads move with their keys. Required throughput is a complete transaction each clock; the latency bound is 32 clocks.

**Baseline architecture.** `compute_top` attaches each record's original lane index and compares key/index pairs, making equal-key stability explicit. Fifteen registered compare-swap layers implement the sorting network, within a declared 16-cycle input-to-output pipeline. Under output backpressure the pipeline holds. Its wide register banks share an advance condition.

**Round one.** Baseline passes at +0.149 ns, but the reported shared ready/control net has approximately 16,992 sinks. The worst path reaches a payload register clock-enable pin and is over 90% routing. The optimizer asks to localize advance enables. The generator separates stage register blocks and adds `stage_ce[s]`, each assigned from the same `can_advance` condition. LUTs and FFs remain 15,483 and 18,032. WNS improves slightly to +0.174 ns; a cross-stage valid-to-CE path remains critical.

**Interpretation.** Both pass physically. Naming one enable per stage does not guarantee that synthesis retains separate control logic, and the 0.025 ns gain is too small to establish a general robust fix from one trial. This rewrite keeps global stall semantics; it does not convert the sorter into independently advancing elastic stages. Sorting, ties and backpressure have not undergone full functional regression.

### 04. Stable compaction of 32 lanes

**Purpose and interface.** [Prompt](../../prompts/novel-discovery-20261210/n12-04-compact32/request.md). Each input has 32 32-bit words and a keep bit for each word. Retained words move to the beginning of the output in their original order. The count is the number of retained words, unused output lanes are zero, and an all-zero keep mask still represents a transaction. Throughput is one complete beat per clock; the public latency bound is 24 clocks.

**Baseline architecture.** A combinational loop maintains a running destination index and deposits each retained word into a variable slice of a 1,024-bit result. A single output register bank captures the packed data, count, tag and valid. This creates a large mask-controlled selection network before one register boundary. Baseline WNS is −0.839 ns.

**Round one.** The optimizer proposes four local eight-lane compactors, prefix counts identifying each group's output offset, and final placement. It explicitly forbids another stage to honor the frozen exact one-cycle latency. The generator produces local variable-index compactors and another variable-position scatter into the shared final output vector. All those layers remain combinational.

**Failure.** LUTs increase from 12,043 to 24,979, FFs stay at 1,047, and worst-path levels increase from 9 to 13. Route delay grows from 2.088 to 3.501 ns. WNS falls to −2.423 ns. The concrete hierarchy added selection work without breaking the global path. The plan's vague “balanced” goal and the generator's final broad variable placement both contribute; this was the weakest implementation direction in the batch.

**Plausible next change, not measured.** Review the architect-selected one-cycle restriction against the 24-clock public bound, then stage local compaction and bounded merges with aligned count/tag/valid state. Merely nesting the current combinational loops differently does not establish local wiring or a timing break.

### 05. Packet CRC, 512 input bits per clock

**Purpose and interface.** [Prompt](../../prompts/novel-discovery-20261210/n12-05-packet-crc512/request.md). Accept packets of one to sixteen full 512-bit beats. Apply the specified reflected CRC recurrence with polynomial `0xedb88320`, initialization `0xffffffff`, ascending input-bit order, and final inversion. Produce one 32-bit CRC and tag per packet. Even a stream of single-beat packets must sustain one accepted beat each clock with a ready sink.

**Baseline architecture.** A packet-state machine retains CRC state and tag. The per-beat update is a combinational XOR network implementing the fixed bit recurrence; it is not 512 cycles of sequential processing. A one-entry result holder captures the final CRC and supports same-cycle result retirement and next-packet acceptance. Modules include `packet_crc_core` and its top-level wrapper.

**Round one.** Baseline passes at +0.795 ns. The worst reported path is control from a latched tag bit to a result CRC register's clock enable, with 82% routing delay. The optimizer targets result-write control rather than changing the polynomial or bit recurrence. The generator factors result enqueue/clear/data logic and adds per-byte CRC write-enable names. Only `packet_crc_core.sv` changes. WNS rises to +1.046 ns; LUTs change from 1,142 to 1,140, FFs remain 104. The new worst path is state-to-CRC-state data rather than the former result CE path.

**Interpretation.** A useful measured margin increase on a passing implementation. Equivalent enable aliases may be collapsed; the change also refactors sequential/control coding, so physical enable replication is not independently established. CRC convention, error handling and back-to-back throughput remain contractual rather than fully tested behavior.

### 06. Ternary classifier with 128 runtime rules

**Purpose and interface.** [Prompt](../../prompts/novel-discovery-20261210/n12-06-ternary-classifier128/request.md). Configuration writes a rule's 64-bit key/mask, action and enable. A 64-bit lookup key matches a rule when its masked bits equal the stored masked key. Return the lowest matching rule index and its action; return the specified miss tuple otherwise. Configuration has priority over new lookups and waits for earlier lookups to retire. Sustained lookup throughput is one per clock; latency is at most sixteen clocks.

**Baseline architecture.** Rule tables reside in registers. Parallel comparisons create 128 match decisions; priority logic selects the first match and action into a three-stage lookup-result pipeline. Reset disables rules; unused rule payload need not define a valid match. The baseline selection uses a long priority structure, rather than a systolic array or accumulator readout.

**Round one.** Baseline WNS is −1.914 ns, with a 19-level stored-rule-mask-to-result-action path. The optimizer requests grouped local winners and a final winner within the existing stages. The generator builds sixteen groups of eight rules, chooses each local winner, then chooses the first winning group. Worst-path depth falls to 12 levels. Logic delay falls from 1.821 to 1.513 ns and route delay from 2.830 to 2.331 ns. LUTs fall from 7,909 to 7,259, with FFs unchanged at 18,686.

**Failure and improvement.** WNS improves by +0.809 ns to −1.105 ns but still fails the 350 MHz target. This is a stronger positive physical result than a small control-placement change: both depth and resource count move favorably. It is still an ordinary optimizer example, and rule priority/configuration correctness remains unverified by full regression. Further partitioning across actual stages is a hypothesis, not a recorded result.

### 07. Sixteen-lane, 512-bin histogram — known incorrect

**Purpose and interface.** [Prompt](../../prompts/novel-discovery-20261210/n12-07-histogram16x512/request.md). A start clears the mathematical histogram. Each accepted beat contains sixteen 9-bit bin indexes and keep bits. Every retained lane increments its destination; duplicates in one beat add their full multiplicity. After the last input, emit all 512 32-bit counts in bin order, including zeros. Accept one full input beat each clock for arbitrary collisions; finish readout within 2,048 clocks of the final input.

**Intended generated architecture.** `histogram_core` contains 512 counter words and combinational per-bin multiplicity computation. `output_streamer` traverses bins and exposes the selected counter; `compute_top` controls start/accumulate/output phases. This intended source architecture is very different from a 31-LUT, 42-FF physical block.

**Round one as originally measured.** Baseline reports +1.320 ns. The optimizer sees output-streamer counter CE feedback as the worst path and requests a common `active_q && out_ready` advance condition, with terminal-bin handling moved out of per-bit enables. The generator changes only `output_streamer.sv`. WNS rises to +1.612 ns, and the measured block grows from 31 to 34 LUTs with 42 FFs unchanged.

**New finding while preparing this report.** The unchanged `histogram_core.sv` reads:

```systemverilog
if (rd_addr < NUM_BINS[BIN_WIDTH-1:0])
    rd_count = hist_count[rd_addr];
else
    rd_count = '0;
```

At the fixed build, `NUM_BINS=512` and `BIN_WIDTH=9`. Nine bits represent indexes 0 through 511; they cannot represent the exclusive upper bound 512. Slicing 512 to nine bits yields zero. The unsigned condition becomes `rd_addr < 0`, always false, so every count read returns zero. Because no stored histogram value can reach an output, synthesis can eliminate the actual histogram arithmetic/storage.

Both exact Vivado logs warn that **all 32 bits of `out_count` are driven by constant zero**. Both rounds contain byte-identical faulty core source. This establishes the bug through source semantics and synthesis evidence without a new simulation or implementation. For example, one retained event for bin 7 must eventually produce count 1 there; this design returns zero.

**Failure classification.** Both versions are functionally wrong, despite legal routes and positive slack. The optimizer improved the surviving readout controller of an incorrect design; it did not establish faster computation of a correct histogram. Keep the tuple as archived physical data, but exclude it from correct-IP optimization claims. A capacity comparison must preserve the capacity's numeric value, or use the known legal address domain; that repair and a new correct-design physical measurement have not been performed.

### 08. Sixty-four-state trellis add/compare/select

**Purpose and interface.** [Prompt](../../prompts/novel-discovery-20261210/n12-08-trellis-acs64/request.md). A start loads 64 unsigned 24-bit metrics. Each of 64 accepted steps supplies two unsigned 8-bit branch costs per destination state. For each state, add each predecessor metric and cost, saturate to 24 bits, choose the lower result and record which predecessor won. Ties choose predecessor zero. Return the entire new metric vector and all 64 decisions for every step. The previous accepted step's metrics feed the next recurrence.

**Baseline architecture.** One registered recurrence state and an output holder surround 64 parallel ACS lanes. Input acceptance accounts for output backpressure, so no new recurrence step is committed while its output cannot be preserved. With a ready sink, the declared step-to-output latency is one clock and accepted steps can be consecutive. This is feedback computation, so casually inserting a stage into the recurrence would change scheduling.

**Round one.** This design completed in the original cohort. Baseline passes by +0.067 ns. The optimizer targets route-heavy ACS/select/control and a start-control fanout of roughly 1,554. The generator expresses each state as its own generate-block datapath and groups step enables into four banks of sixteen states, preserving the recurrence and one-cycle behavior. WNS rises to +0.234 ns; LUTs change from 6,480 to 6,489 and FFs from 3,183 to 3,190. The new worst path is job-active control to an output decision, rather than metric arithmetic.

**Interpretation.** Both versions pass routed timing, with a useful margin gain. No front-end recovery child was required. Whole-vector recurrence, saturation, tie choice and stall correctness still lack full functional verification.

### 09. Sixteen degree-12 decoder check nodes — no RTL/PPA

**Purpose and interface.** [Prompt](../../prompts/novel-discovery-20261210/n12-09-check-node16x12/request.md). Each transaction contains 192 signed 8-bit messages: sixteen independent checks, twelve edges each. For each output edge, find the smallest magnitude among the other eleven edges and XOR their sign bits. Equal minima are legal, and excluding one edge must preserve any equal minimum on another edge. Inputs range from −127 to +127; −128 is explicitly not supplied. Return all 192 messages and tag, one transaction per clock, within 24 clocks.

**Proposed architecture.** The saved architecture describes ingress capture, magnitude/sign extraction, per-check reduction, result packing and egress holding. That is a reasonable pipelined computation concept. However, its lifecycle says `single_inflight` while its throughput and pipeline description require several accepted transactions to be resident at once.

**Why the flow stopped.** The independent reviewer correctly requested a consistent overlap rule. Architect revisions tried to replace the scalar overlap policy with a whole object or remove/re-add the same path. The local patcher rejected those type/duplicate-path edits for four revision attempts. The response also specified error/no-output behavior for −128, an input excluded by the prompt; this broadens the contract rather than resolving only an existing metadata omission.

**Failure classification.** Architecture/contract convergence failure, not a Vivado resource or routing failure. There is no RTL0, PPA0, RTL1 or PPA1, and no PPA optimization plan was tested. The case remains on manual hold. The next step is a coherent legal-input/overlap contract followed by fresh review, not a speculative timing fix or a blanket relaxation of composite-patch guards.

### 10. Eight-byte-per-beat run-length encoder — timing and functional failures

**Purpose and interface.** [Prompt](../../prompts/novel-discovery-20261210/n12-10-byte-rle8/request.md). Accept one to eight bytes per input beat and packets of one to 1,024 bytes. Encode maximal equal-byte runs into `(length,value)` pairs; lengths are 1 through 255 and longer runs split canonically. Run state crosses beat boundaries. Each output beat holds one to eight pairs, count, last and tag. Sustained full-beat input throughput must be one per clock with a ready sink, for every byte pattern.

**Baseline architecture.** `rle8_core` carries run value/length, processes up to eight bytes in source order, collects completed pairs, merges them with a partial packer, and enqueues output beats into a sixteen-beat FIFO. Input ready depends on whether the resulting pairs fit. The RTL keeps the run-update/count/packing decision in a long combinational dependency before state/FIFO updates.

**Round one.** Baseline WNS is −3.324 ns. The optimizer requests bounded emitted-count/write-mask logic, slot-level writes, shorter count/space-based ready logic and real out-of-range-index fixes. The generator adds per-slot selection and guards, but its count summary still comes from the serial eight-byte run-update loop. It adds comparisons and wider integer intermediates without a new stage. WNS worsens to −3.510 ns; LUTs grow from 2,102 to 2,361. The worst path changes from internal run-state-to-packer control to input-count-to-FIFO write data, with depth increasing from 24 to 26 levels.

**Confirmed behavior failure.** The separate audit's native diagnostic drives one byte `0x41`, eight repeated `0x41` bytes, and eight distinct bytes. For either packet that encodes to one final pair, baseline accepts but emits malformed counts 8 then 9. Round one accepts neither packet, because it calculates `remainder = total_pairs - 8` when flushing a final partial beat and then rejects negative remainders. With one pair, that remainder is −7, suppressing ready indefinitely. Both versions handle the tested eight-distinct-byte case. These tests establish specific failures, not full coverage.

**Interpretation.** The optimizer named a real timing family, but the implementation did not achieve independent short ready logic and introduced a new stall on top of an existing packing bug. Both versions are incorrect and fail timing. The frozen architecture also tightens the public 64-cycle final-output bound to three cycles, which limits staged redesign. Correct final-partial packing and a reviewed count/space/dataflow design are prerequisites for claiming a useful timing improvement.

### 11. Resident CSR sparse matrix-vector projection

**Purpose and interface.** [Prompt](../../prompts/novel-discovery-20261210/n12-11-csr-spmv32x256/request.md). Runtime loads supply a 256-element signed 16-bit vector, 33 row pointers and up to 512 sparse `(value,column)` records for a 32×256 matrix. For each row, sum `value * x[column]` into an exact signed 48-bit result. Empty rows, arbitrary repeated columns and skewed row lengths are legal. Return all 32 rows in order. At least four physical product lanes and completion within 512 clocks are required.

**Baseline architecture and repairs.** `cfg_store` holds runtime arrays; `spmv_engine` walks row bounds and groups up to four nonzeros per compute batch, gathers vector entries, multiplies and accumulates, then buffers and emits row results. A tag role/class correction occurred in architecture. Generated RTL then hit a syntax compilation failure; the native Debugger produced a constrained `spmv_engine` repair and static checks passed before the first Vivado submission. This was not an extra measured PPA round.

**Round one.** Baseline routes but has WNS −2.785 ns. Its worst path goes from configuration/vector RAM through DSP arithmetic and carry logic directly to row-result RAM write data. The optimizer asks to make row-result writes consume an already registered accumulator. The generator adds `row_finalize_pending_r` and writes the row buffer from `row_accum_r` after that value has been committed. Only `spmv_engine.sv` changes; four DSPs remain.

**Failure and limit.** WNS improves slightly to −2.721 ns. The new worst path reaches the accumulator from row-bound/address/gather-related logic, at 27 reported levels. The old direct final-write path is no longer the sole issue. LUTs rise from 728 to 780 and FFs from 100 to 114. The raw data delay of the worst-slack path grows from 5.890 to 5.934 ns even as WNS improves, because its endpoints and clock budgets differ. This is a small slack improvement, not timing closure or a demonstrated speedup of correct sparse execution. Gather timing, tail/empty-row behavior and the revised schedule remain unverified functionally.

### 12. Affine-quantized 8×8 GEMM with K=128

**Purpose and interface.** [Prompt](../../prompts/novel-discovery-20261210/n12-12-affine-gemm8x8/request.md). Runtime loads provide unsigned 8-bit A and B, row/column zero points and signed 32-bit column bias. Compute all 64 exact signed 48-bit outputs:

```text
C[row,col] = bias[col]
           + sum(k=0..127) (A[row,k] - zA[row]) * (B[k,col] - zB[col])
```

Each unsigned operand is extended before subtraction, so the differences are signed nine-bit values from −255 through +255. There is no requantization, activation or saturation. Sixty-four physical product lanes must advance concurrently; emit all results in row-major order within 512 clocks of start.

**Baseline architecture.** `compute_top` stores A/B/configuration, initializes 64 accumulators from bias, performs 128 parallel k steps, then emits 64 results. This is a 64-lane resident panel MAC design; the evidence does not describe a nearest-neighbor 8×8 systolic dataflow. The frozen schedule is 1 initialization + 128 compute + 64 output cycles. The original implementation maps to LUT/carry arithmetic with **zero DSPs**, despite the intended multiplication workload. Its worst path starts at the shared k-index-driven operand selection and ends at an accumulator, with WNS −3.577 ns.

**Round one.** The optimizer asks to compute row-local A differences and column-local B differences once per k, feed each lane from those vectors, and make signed multiply-add intent explicit for DSP inference. The generator adds shared difference vectors and DSP-intended product signals. Mapping changes to **64 DSPs**. LUTs fall from 22,961 to 16,171; FFs rise from 20,145 to 23,088. WNS improves by +1.068 ns to −2.509 ns.

**Failure and improvement.** The result is evidence of improved arithmetic mapping, not closure. The k-counter/operand-selection path remains long and route-heavy. A registered operand-delivery/product/accumulation design may help but requires explicit schedule review; no further run was launched. Exact unsigned-to-signed conversion, bias and output behavior have not been fully verified. The accumulator-readout inspector did not trigger: the measured bottleneck is the compute operand path, not evidence of the old huge systolic drain-selector failure.

## 6. Resource changes across the eleven pairs

Counts are baseline → round one. FF means a fabric flip-flop; DSP means a mapped hardware arithmetic block. Logical products and DSP counts need not match one-for-one because additions and registers may also map into DSP resources.

| Design | LUTs | FFs | DSPs |
|---|---:|---:|---:|
| FIR | 12 → 17 | 4,264 → 4,264 | 376 → 376 |
| Image window | 228 → 214 | 137 → 139 | 0 → 0 |
| Stable sort | 15,483 → 15,483 | 18,032 → 18,032 | 0 → 0 |
| Compaction | 12,043 → 24,979 | 1,047 → 1,047 | 0 → 0 |
| CRC | 1,142 → 1,140 | 104 → 104 | 0 → 0 |
| Classifier | 7,909 → 7,259 | 18,686 → 18,686 | 0 → 0 |
| Histogram, incorrect | 31 → 34 | 42 → 42 | 0 → 0 |
| Trellis | 6,480 → 6,489 | 3,183 → 3,190 | 0 → 0 |
| RLE, incorrect | 2,102 → 2,361 | 226 → 228 | 0 → 0 |
| CSR SpMV | 728 → 780 | 100 → 114 | 4 → 4 |
| Affine GEMM | 22,961 → 16,171 | 20,145 → 23,088 | 0 → 64 |

Histogram shows why resource sanity checks must accompany timing: an output tied to zero can make a required datapath disappear and produce excellent timing for the wrong computation. Conversely, affine GEMM's move to 64 DSPs is a measured mapping change supporting its proposed arithmetic remedy, although it still misses timing.

## 7. Which designs failed, and in what sense?

| Failure category | Designs | Meaning |
|---|---|---|
| Current pre-RTL failure/hold | Decoder | No generated RTL or PPA; lifecycle/contract convergence unresolved |
| Originally stopped, then recovered into full tuples | FIR, image, sort, compaction, CRC, classifier, histogram, RLE, affine GEMM | Front-end patch-policy repair restored progress; later hardware outcomes differ |
| Failed physical routing in this batch | None | Every actual baseline and round-one physical submission routed legally |
| Failed setup timing in both measured rounds | Image, compaction, classifier, RLE, CSR SpMV, affine GEMM | Complete physical data exist, but the requested clock is not met |
| Round-one setup regression | Image, compaction, RLE | Ordinary optimizer/generator candidates had worse WNS than baseline |
| Improved setup but failed to close | Classifier, CSR SpMV, affine GEMM | Numeric gains are real for these sources; timing still fails |
| Known legal-input functional failure | Histogram and RLE, both versions | Histogram proven by source and constant-output synthesis evidence; RLE demonstrated by native directed simulation |
| Passing timing with no specific functional failure established here | FIR, stable sort, CRC, trellis | Four promising physical results; still not fully functionally verified |

The categories overlap. RLE belongs to timing failure, regression and functional failure. Histogram belongs to timing pass and functional failure. The exact aggregate is therefore **four timing-pass/unverified designs, one timing-pass/known-incorrect design, five timing-fail/unverified designs, one timing-fail/known-incorrect design, and one pre-RTL hold**. These sum to twelve distinct prompts. There are zero designs with full functional verification established by this collection.

## 8. What the optimization rounds actually teach

**Control distribution is a recurring physical pressure.** FIR, sort, CRC, trellis and the surviving histogram controller all attracted enable/control-focused plans. Most measured gains are modest; aliases in source do not prove physical replication. A future deterministic rule should detect actual fanout and path endpoints, then verify the mapped result rather than equating extra RTL names with separate control trees.

**Grouped selection can help or hurt.** Classifier grouping reduced levels from 19 to 12 and improved slack by 0.809 ns. Compaction grouping added another broad dynamically placed data network and worsened slack by 1.584 ns. A useful rule must distinguish fixed local-winner selection from variable destination placement, and identify whether an actual register boundary breaks the path.

**The architecture can unnecessarily restrict the optimizer.** Image final retirement was fixed to the last accepted input pixel; compaction to one cycle; RLE to three cycles after final input; affine GEMM to an exact phase schedule. Public bounds were more permissive. The optimizer was required to preserve frozen decisions. Future experiments should preserve the public bounds while making internal stage placement revisable through an explicit architecture path.

**Arithmetic inference matters independently of memory selection.** Affine GEMM recovered 64 DSP mappings and lowered LUT use substantially, but operand selection remained critical. CSR separated a final write from arithmetic, then exposed another accumulation/gather path. Removing one family can reveal the next; it does not guarantee closure.

**Static-only results require an explicit correctness column.** The new histogram diagnosis and prior RLE diagnostic are concrete counterexamples to treating legal routing or tuple completeness as working hardware. Constant-output warnings and impossible resource reductions are cheap triage signals. They should lead to diagnosis, not automatic acceptance or a silent rewrite of the benchmark.

These are discovery trajectories with one optimization each, not a controlled guided-versus-unguided ablation. There are no matched no-optimizer second attempts, repeated seeds, or demonstrated call/iteration savings for a new timing subagent in this cohort. The strongest supported claims are front-end recovery, the measured per-pair physical changes, and the specific failure diagnoses above.

## 9. Evidence navigation and limits

The [snapshot](snapshot.json) lists every original design, selected descendant run, original failure diagnostics, exact source hashes, report manifests, round states, optimizer plans, changed modules, internal pipeline/latency declarations and representative worst paths. Source/report hashes were checked when this report was assembled. The [archive](plans-and-diffs.zip) contains all eleven optimizer plans/diffs plus both histogram core sources and the constant-output warnings. The earlier per-run archives contain full compact implementation evidence.

Local original artifacts are under `/mnt/storage/alex/ppa-guidance-study-20261201/novel-discovery-20261210`; recovery children are under `/mnt/storage/alex/ppa-guidance-study-20261201/novel-metadata-recovery-20261210`. The snapshot identifies the precise run and synthesis-bundle paths. For each complete design, `optimization/plan-p0.json` is the tested advice, and `synthesis/<attempt>/rtl` is the exact implemented source. Current working RTL alone should not replace those archived source identities.

No optimizer, patcher or production RTL was changed for this report. No failed case was silently rerun, no new closure result is claimed, and the new histogram finding does not alter the preserved native flow statuses. It adds a separate known-correctness-failure classification that must accompany their interpretation.
