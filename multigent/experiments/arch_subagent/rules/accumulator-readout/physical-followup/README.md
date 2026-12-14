# Experimental physical follow-up to the accumulator-readout inspector

December 9, 2026. [Why this is needed](../../../reports/ffn-hybrid-failure-20261209/README.md) · [Workflow history](../../../reports/accumulator-inspector-process-20261209.md) · [New hybrid trial](../../../reports/hybrid-physical-followup-20261209/README.md)

The historical source inspector stops at register boundaries. A structurally staged tree can therefore pass its check while synthesis merges control stages, placement scatters producers, or an independent memory network congests routing. This revision adds zero-model checks of **saved physical evidence**, rather than pretending a source graph establishes physical locality.

| Trigger | Required evidence | Advice returned |
|---|---|---|
| Requested BRAM fell back to LUTRAM | `Synth 8-6849` names block-to-LUTRAM fallback, and a hierarchy report records LUTRAM use | Inspect the named banks' synchronous read/write semantics. Where supported, extract preserved canonical RAM modules; check actual mapped primitives. |
| Broad command distribution | High-fanout report has non-clock/non-reset nets with at least 10,000 sink pins | Trace the command to source/consumers; fix inappropriate memory mapping and preserve local control delivery while keeping snapshot edges. |
| Logical readout tiles are physically broad | From a placed-cell export, at least 25% of an engine's logical 4×4 tiles span half its DSP Y extent | Reconsider the gather organization around the systolic layout; verify actual producer-to-register locality. |

These are retrospective thresholds and diagnostic candidates, not causal proof or held-out performance claims. The memory hint is an associated physical follow-up, **not the same transformation as accumulator selection**. Window ownership does not identify which specific nets create congestion. Coordinate spans use DSP site indices, not physical wire length or mixed DSP/SLICE coordinates. Missing reports return UNKNOWN when no other trigger fires.

The current hybrid replay takes the latest reviewed r4 source and supplies [specific guidance](hint.md) through [the experimental driver](../../../scripts/hybrid_physical_followup.py). GPT-5.3 may modify GEMM readout, GEMV memory decomposition and necessary top-level read-response integration; PE and GEMV reduction modules remain protected. The new `gemv_operand_bank` manifest entry explicitly authorizes a memory-leaf extraction. A driver-local subclass allows only that new module/file to bypass the production generator's “must already exist” restriction, while retaining complete-module, port, affected-module and protected-file checks. No production generator validation is weakened.

The shared default LangGraph and both historical inspector versions remain unchanged. The combined repair has now completed independent review, focused checks and physical implementation: it legally routed at WNS −2.044 ns with 338 BRAM tiles and all 4,096 DSPs retained. It still misses timing; full arithmetic verification remains NOT_RUN. See the [final physical result](../../../reports/hybrid-physical-followup-20261209/README.md). Model self-review is not independent approval. No FFN candidate was launched here.

Example command, using saved reports:

```bash
python3 inspector.py --log vivado.log --hierarchy pre_route_hierarchy.rpt \
  --fanout pre_route_high_fanout.rpt --geometry tile-locality.json --output inspection.json
```

The [placed-cell extractor](../../../scripts/extract_readout_locality.py) produces `tile-locality.json`; opening a Vivado checkpoint is a separately queued diagnostic step, not part of the cheap inspector.

Match the geometry grouping to the actual first gather: the r4 parent uses `--tile-rows 4 --tile-cols 4`; the new candidate uses `--tile-rows 4 --tile-cols 1`. The extractor supports both leaf naming patterns. Do not apply the old 4×4 spread statistic to a new four-row/single-column network and call it the new leaf locality.
