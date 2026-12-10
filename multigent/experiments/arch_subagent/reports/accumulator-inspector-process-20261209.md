# How the accumulator-readout inspector experiment has evolved

December 9, 2026. The goal is to turn repeated physical failures into cheap, specific advice that the existing GPT-5.3 RTL generator can implement. The detector does not rewrite arithmetic itself. It identifies a risky connection, provides source/evidence locations and a constrained transformation, then lets the generator produce RTL that is independently checked and physically measured.

## The abstraction and concrete RTL

The producers are separately stored accumulated results: one per systolic processing element (PE), or one per GEMV row. The consumer is a scalar read-response register/interface. A row/column request chooses which result to return. A dynamic expression such as `accum[row][col]` can require a very large mux and broad selection wires to connect thousands of distributed producers to one register in one clock.

The intended transformation inserts intermediate registers while progressively reducing the set of possible producers. For example, select locally from a small group into one 48-bit word; select between two registered words at the next stage; repeat until one word remains. Request metadata and validity must follow the selected word. Downstream backpressure holds the final response. Reset discards pending valid tokens. Temporary payload can run freely where invalid contents are unobservable. Snapshot timing, concurrent compute starts and first-read done/error qualification still need explicit protection.

```mermaid
flowchart TD
  A[Generate or recover a baseline RTL and physical result] --> B[Codex traces report paths and RTL]
  B --> C[Cheap deterministic inspector identifies the known pattern]
  C --> D[GPT-5.3 receives locations, evidence and bounded repair guidance]
  D --> E[Independent source review and focused checks]
  E -->|Pattern remains or semantics broken| F[Reject candidate and sharpen the guidance]
  F --> D
  E -->|Candidate meets the structural and semantic checks| G[Synthesize, place and route exact reviewed sources]
  G --> H[Compare legality, timing, resources and cost with its parent]
  H -->|New evidence reveals another barrier| B
  H -->|Repeatable useful behavior| I[Version the rule and evaluate specificity and transfer]
```

## What we actually did

1. **Diagnosed the failures from both directions.** Vivado reports showed accumulator/result-selection paths and routing conflicts; source inspection identified selection across large parallel accumulator banks. Not every failing design had the same dominant physical problem. GRU also implicated operand delivery; hybrid implicated GEMV address distribution.
2. **Built a zero-model source inspector.** It traces combinational dependencies from accumulator banks to response/data registers, stopping at real registers. It returns locations and advice to the existing generator. The [frozen version](../rules/accumulator-readout/inspector.py) is the version behind the seven archived replays. A [later source revision](../rules/accumulator-readout/followup/inspector.py) catches the GEMV sibling branch missed during hybrid review. These are conservative source analyses, not full SystemVerilog elaborators.
3. **Ran seven first repairs and kept the negative outcomes.** Three first candidates legally routed: both stereo designs and batch-1 GRU. FFN and both tracking candidates still failed routing. Hybrid stopped at manual review because a second large GEMV selector remained. The candidates were not interchangeable successes: one tracking rewrite worsened four conflicts to 98,656.
4. **Sharpened the generator advice after reviewing the actual failures.** Large stripes, a full-row snapshot or a central mux after many tile registers can retain an expensive gather. We requested contiguous small leaves and registered pairwise merges at every subsequent level, preserving computation and explicitly allowing added response cycles. We also fixed response-valid waiting and checked snapshot/status alignment.
5. **Measured four refined trials.** Both tracking designs recovered legal routes, at WNS −0.572 ns and −0.195 ns; neither met setup timing. The new FFN and hybrid candidates aborted routing at congestion level 7. A separate earlier FFN repair already had a legal −0.520 ns result, so the new FFN tree was a regression relative to that practical anchor. These four trials are follow-ups, not four new independent prompt designs.
6. **Inspected what synthesis and placement actually produced.** The [FFN/hybrid analysis](ffn-hybrid-failure-20261209/README.md) found huge FFN command broadcasts and changed mux/control packing. Hybrid retained its data stages but logical tile sources were physically scattered. Its GEMV memories became LUTRAM despite BRAM attributes; a native one-row probe recovered BRAM with preserved RAM-bank modules. That demonstrated a mapping intervention, not a legal full route.
7. **Added an experimental physical follow-up and launched hybrid again.** The [new report-assisted inspector](../rules/accumulator-readout/physical-followup/README.md) checks actual RAM fallback, broad non-clock command fanout and placed tile spread. Its guidance asks GPT-5.3 to repair the remaining GEMM collection locality and extract preserved GEMV RAM banks. The [labeled run](hybrid-physical-followup-20261209/README.md) starts from the latest reviewed hybrid. It combines two repairs and therefore cannot isolate a selector-only benefit. FFN is tagged **deferred/design-specific** for a later investigation.

## What is automated and what remains investigator work

Detection and generation invocation are scripted. The new physical follow-up consumes saved reports and geometry; it does not autonomously open a checkpoint or infer a floorplan. Codex supplied the original physical diagnosis, refined hints, independent review and focused checks. The shared production LangGraph has not automatically adopted all these experimental hooks. Accordingly, these results show the utility and limitations of the **inspector-to-generator workflow with investigator refinement**; they do not yet demonstrate a fully automatic rule library or a measured speedup against an equally budgeted unguided control.

Model self-review is not an independent test. A candidate is not accepted because it says that it pipelined a mux or inferred BRAM. We inspect the emitted RTL, run the agreed lightweight checks, then inspect actual mapped primitives, route legality and timing. Full arithmetic verification was not run for these physical experiments, so report a physical improvement with that limitation rather than declaring verified IP acceptance.

The numerical study should retain the same parent RTL, part, clock, constraints, workload and allowed changes for each comparison. Record physical iterations, wall-clock/queue time, model calls/tokens and source hashes. Compare both with the immediate parent and any earlier legal version. A source fix, a synthesis mapping improvement, legal routing and timing closure are distinct milestones. The [ruleset index](../RULESETS.md) preserves those distinctions.

## The next family

The remaining original outright route failures have already been covered by the accumulator replays; the six pre-implementation stops belong to front-end contracts/parsing rather than a new physical family. The strongest next measured timing family is **serial DSP dot-product reduction**: six of the 13 legally routed timing-miss baselines show it, and five already have an ordinary round-one comparison. The [new family report](serial-reduction-family-20261209/README.md) explains the transformation, independently reviews all six positive RTL cases, and screens all 30 designs, including negative and unavailable cases.
