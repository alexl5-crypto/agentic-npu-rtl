# Optimizer audit: three regressions in the novel recovery cohort

December 12, 2026, America/Chicago.

**“After optimization” means after the GPT-5.3 PPA Optimizer produced a plan and the GPT-5.3 RTL Generator implemented that plan.** It is an ordinary optimizer iteration, not an optimizer-free control. The accumulator-readout inspector also ran before both implementations, but returned `NO_TRIGGER` for these three designs and made no rewrite calls. These results therefore do not measure the benefit of the accumulator-readout subagent.

The optimizer identified real failing path families and referenced the correct baseline report manifests in all three cases. The evidence does **not** support a blanket claim that fabricated timing information caused the regressions. It does show a poor compaction implementation direction, incomplete realization of the RLE plan, and a smaller image-window regression in which arithmetic improved but routing worsened. The architecture contracts also froze tighter internal latencies than the public prompts required.

[Machine-readable audit](evidence.json) · [Portable source/report/plan and simulation evidence](evidence.zip) · [Collection and directed-check script](../../scripts/audit_optimizer_regressions.py) · [Original nine-run outcomes](../novel-metadata-recovery-20261210/README.md).

## Numerical comparison

Larger WNS is better. Each pair uses identical device, clock and byte-identical XDC. Image window and compaction target 400 MHz; RLE targets 350 MHz. All six implementations routed legally. These are source-bound physical comparisons, not functionally verified IP results.

| Design | Baseline → round-one WNS | Worst reported path: logic + route, ns | Worst-path levels | LUTs | Assessment |
|---|---:|---|---:|---:|---|
| Image window | −0.183 → −0.279 ns | 0.941 + 1.327 → 0.796 + 1.569 | 7 → 8 | 228 → 214 | Plausible arithmetic advice, incomplete physical remedy; wire delay outweighs logic improvement. |
| Compaction | −0.839 → −2.423 ns | 0.912 + 2.088 → 1.082 + 3.501 | 9 → 13 | 12,043 → 24,979 | Strong evidence against this concrete combinational hierarchy; extra variable placement remained global. |
| Byte RLE | −3.324 → −3.510 ns | 2.191 + 3.771 → 2.378 + 3.566 | 24 → 26 | 2,102 → 2,361 | Long count/ready dependence survives; critical path class changes. New diagnostic also finds incorrect behavior in both versions. |

These are the paths with worst setup slack, not necessarily identical endpoint pairs. Image window retains the same worst endpoint pair. Compaction retains the same input-mask-to-output-register family. RLE switches from an internal register launch to a port launch; its two raw path-delay values must not be treated as a matched-path timing decomposition.

## What the agents actually did

The frozen runtime's `multigent/orchestration/ppa_node.py` constructs optimizer input from the frozen architecture, deterministic report excerpts, metrics, constraints, history and iteration budget. It does **not** supply RTL source. It saves `optimization/plan-p0.json`, sets `rtl_task_type: PPA_OPTIMIZATION`, increments `ppa_iteration` to one, and sends the plan to the existing RTL Generator. Static checks and a new Vivado implementation follow. The one-iteration study budget then ends the run.

Both requested and returned models in all six relevant optimizer/generator traces are `gpt-5.3-codex`. The audit records their trace hashes, exact plans and generator self-reports. Each plan's `evidence_manifest_sha256` matches its baseline result manifest. No debugger repair intervened in these round-one rewrites. Source inspection confirms the changed files: `compute_top.sv` for image and compaction; only `rle8_core.sv` for RLE, with its top-level wrapper unchanged.

The optimizer skill permits implementation changes only within frozen latency, throughput, storage and hierarchy. It says to stop and name an architectural conflict if a redesign is required. This constraint matters: the optimizer cannot silently add pipeline stages just because the original prompt allowed them. The architecture phase had already narrowed the allowed implementations.

## Image window: better arithmetic, longer wires

**Players.** A 32×32 unsigned-pixel stream enters line buffers. The current column selects stored pixels; horizontal history forms a 3×3 neighborhood. Nine pixels are added to a 12-bit sum. A hold register stores a pending result under backpressure, but the ready-sink fast path can expose the current candidate directly at `out_sum`.

**Advice.** The optimizer named the correct column/line-buffer-to-sum family and requested three explicit three-pixel row sums followed by a balanced final addition, with validity control separated from payload muxing. The generator implemented those row partial sums and separated output-valid gating. It added no pipeline boundary across line-buffer selection, arithmetic and the output fast path.

**Measurement.** The worst path remains `in_col_reg[1]/C → out_sum[11]`. Logic delay falls by 0.145 ns and LUT count falls by 14, but route delay rises by 0.242 ns. The combined path grows by approximately 0.097 ns and WNS falls by 0.096 ns. The ten reported paths remain in the column/line-buffer/output-sum family.

**Judgment.** The arithmetic recommendation was reasonable and partly worked. The claim about each output bit “recomputing control terms” was a source-level inference, not something proved by the supplied RTL, because the planner had no source. It overlooked the larger issue of an unregistered address/read/add/output path. A single implementation does not establish how much of the wire-delay increase is placement variability versus a repeatable consequence of the rewrite. This is not strong evidence of false bottleneck information.

**Next candidate, untested.** Register the read/window-sum/output path with aligned valid, coordinates and frame tag, and preserve backpressure. First amend the internal architecture contract: the public prompt allows final retirement within 1,100 clocks, but the frozen architecture requires retirement alongside the 1,024th accepted pixel. The prompt leaves room for stages that the frozen contract disallows. No new implementation or timing improvement from that candidate is claimed here.

## Compaction: hierarchy added logic without breaking the long path

**Players.** Each input contains 32 lanes of 32 bits and a 32-bit keep mask. Kept lanes must appear in their original order at the beginning of a 1,024-bit output packet; unused lanes are zero. The output register also stores count, tag and valid.

**Before.** A combinational loop walks the lanes, maintains a running destination index, and writes each kept lane into a dynamically selected output slice. One output register bank captures the result.

**Advice.** The optimizer requested “4×8 local compactors + prefix counts + final placement,” explicitly kept the entire operation combinational, and prohibited a new stage. That accurately reflects the frozen architecture's exact one-cycle retirement contract. It is not a hard one-cycle requirement from the user: the public prompt allows up to 24 clocks and says internal stages are implementation decisions.

**After.** The generator builds four eight-lane local compactors, computes group destination offsets from group counts, and scatters their results into a shared output vector:

```systemverilog
dst_lane = int'(grp_offset[g]) + j;
compact_data_comb[dst_lane*LANE_WIDTH_BITS +: LANE_WIDTH_BITS]
    = grp_lane_data[g][j];
```

The local compaction and final variable-position placement remain in the same cycle. This is a hierarchy of combinational selectors, not a pipeline. Describing the RTL as “balanced” does not establish bounded mux depth or local physical wiring. The generator's concrete implementation still has local running-index loops and a global dynamically addressed destination.

**Measurement.** LUTs increase 107%, from 12,043 to 24,979; FFs remain exactly 1,047. Worst-path levels increase from 9 to 13. Both logic and route delay worsen, with route delay accounting for about 1.413 ns of the 1.583 ns data-path increase. The path still runs from `in_keep` to the output data register. This is much stronger evidence of a harmful mapping change than the image-window result.

**Judgment.** This was the weakest concrete optimizer direction. It treated combinational hierarchy as if it would necessarily reduce physical mux depth and global control. The RTL Generator followed the suggested grouping but realized its final merge through another broad variable placement network. Responsibility is shared between the plan's insufficient structural constraints and that implementation; the measurements alone cannot isolate each contribution. The exact one-cycle restriction originated in the architecture, not an invented optimizer fact.

**Next candidate, untested.** Reopen the overconstrained internal latency contract, then use registered local compaction and registered bounded merges, carrying counts, tags and validity with data. Alternatively, define and check a genuinely bounded combinational selection network before spending another implementation. Added latency, initiation interval, buffering and stall semantics require explicit contract review; the public 24-clock bound is not permission to ignore the frozen contract.

## RLE: renamed summaries did not remove data dependence

**Players.** Each beat supplies one to eight bytes. The encoder compares bytes against a carried run value and length, emits completed `(length,value)` pairs, packs them into groups of up to eight, and places them in an output FIFO. Input readiness must account for available storage while sustaining one full input beat per clock with a ready sink.

**Advice.** The optimizer identified the real 22–24-level packer/control family. It requested bounded emitted-count/write-mask computation, slot-level packer writes, and ready logic based on FIFO space and count summaries rather than the full pair datapath. Its out-of-range-index concern was real: baseline Vivado reports `Synth 8-324` warnings at line 208 for indexes beyond the nine-element emitted-pair array.

**After.** The generator adds guards and per-slot combinational selection, but still processes up to eight bytes through serial `sim_run_*` updates. Its count summary is computed from that same byte-dependent loop. `in_ready` still depends on `input_feasible`, which depends on emitted count and this loop. Merely naming the intermediate a summary does not create an independent, short ready path. The rewrite also changes narrow counts into integer intermediates and adds feasibility/index comparisons. The generator reports that it simplified ready and preserved semantics; source and simulation do not support those claims in full. The presence of a whole-vector sequential assignment alone is not proof that synthesis cannot infer slot enables.

**Measurement.** The baseline's worst path runs from `run_value_q_reg[6]/C` to the synchronous-reset pin of `packer_pairs_q_reg[67]`, through 24 levels. This pin can implement a synthesized data-dependent clear; it does not establish a problem with the external reset net. The new worst path runs from input `in_count[1]` to FIFO distributed-RAM data input, through 26 levels with four carry elements rather than two. FFs only change from 226 to 228; no meaningful pipeline boundary was introduced.

WNS worsens by 0.186 ns, although the reported worst-slack path's data delay changes from 5.962 to 5.944 ns. The new input-launched path has an input delay and a different clock/skew budget. Therefore, the small raw-delay reduction is **not** a setup-slack improvement. The campaign's nominal objective is `critical_path_delay_ns`; timing acceptance still requires passing setup. This illustrates why WNS and isolated data delay should both be retained.

**Judgment.** The proposed bottleneck was real. The implementation did not fully achieve the proposed separation, and the plan never specified how to obtain a cheap count summary from an eight-byte data-dependent run computation. A robust remedy may need independently computed capacity bounds or a reviewed staged run/packer architecture, with throughput preserved. The frozen architecture further promises completion within three cycles of last input, although the public bound is 64. No staged redesign has been tested here.

### Additional native diagnostic: both versions have a legal-input bug

This audit compiled the actual baseline and candidate cores side by side, renaming only their module identifiers. It drove three legal single-beat packets, kept the sink ready, and observed 72 cycles. This is a separate investigator diagnostic after the study, not a new agent iteration or a replacement for full verification.

| Legal packet | Baseline observation | Optimized observation |
|---|---|---|
| One byte `0x41`, last asserted | Accepts; emits count 8/non-final, then illegal count 9/final | Never accepts; no output |
| Eight copies of `0x41`, last asserted | Same malformed counts; first beat contains the correct single run amid unused zeros | Never accepts; no output |
| Eight distinct bytes `0x41..0x48`, last asserted | Accepts and emits the expected eight pairs and final/tag | Same expected result |

The optimized RTL computes:

```systemverilog
need_push = (total_pairs >= 8) || (in_last && total_pairs != 0);
remainder = need_push ? total_pairs - 8 : total_pairs;
input_feasible = /* other conditions */ && remainder >= 0 && remainder <= 8;
```

For a final packet producing one pair, `need_push` is true but the remainder is −7. The newly added nonnegative guard therefore suppresses `in_ready` indefinitely. The baseline lacked that guard but already mishandled partial final output: it advertised eight pairs and then used an invalid remainder. The optimizer asked to preserve behavior and fix index warnings; it did **not** request this new readiness rejection. This is a concrete generator error layered on an existing correctness bug, not proof of a false optimizer timing fact.

[Diagnostic result](rle-directed-result.json) · [Full transcript](rle-directed-simulation.log). Sources, testbench and compilation log are inside the evidence archive. The process returned zero because the diagnostic completed; **that is not a functional PASS**. Both RLE versions must be flagged as known incorrect on legal input. Their four-tuple remains useful physical data, but cannot support a claim about timing or efficiency of a correct encoder.

## Implications for the next experiment

1. Give the optimizer a source-bound critical-cone view or a source-aware analysis result. Netlist names alone do not prove a particular RTL decomposition.
2. Preserve the distinction between public latency bounds and architect-selected internal latency. If the latter blocks a plausible fix, request an explicit reviewed amendment rather than silently changing it or presenting it as a user requirement.
3. Check the structural result of a plan: local grouping without registers can retain a global mux, and a data-derived count can retain the entire ready dependency.
4. Keep raw path delay, WNS, path launch/capture classes and resource counts together. Do not label a raw-delay decrease as closure when WNS worsens.
5. Keep correctness status separate from tuple completeness. The original STATIC_ONLY collection did not test these legal packet cases. This audit identifies an actual RLE failure; it does not verify the other designs by implication.

No optimizer behavior, production RTL, clock constraint or experiment budget was changed by this audit. It made no API calls and launched no new physical implementations. Suggested repairs remain unmeasured.
