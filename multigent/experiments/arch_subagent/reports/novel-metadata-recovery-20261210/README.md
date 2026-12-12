# Classification and bounded recovery of the ten stopped novel designs

Updated December 12, 2026, America/Chicago. **All nine recovery runs completed both legally routed measurements and now have complete four-tuples.** Four designs meet timing in both versions; five still miss setup. There are no live recovery workers. The decoder lifecycle proposal remains held for manual analysis. Full functional verification remains NOT_RUN.

These reruns started from the saved GPT-5.3 metadata corrections admitted by the patched engine, then obtained fresh independent review before RTL and implementation. The original failures remain intact. [Final collected status](STATUS.md) · [Machine-readable status](status.json).

## Completed physical outcomes

| Design | Baseline WNS | Round-one WNS | Change | Timing outcome |
|---|---:|---:|---:|---|
| Adaptive FIR | +0.179 ns | +0.236 ns | +0.057 ns | Both pass |
| Image window | −0.183 ns | −0.279 ns | −0.096 ns | Both miss; regression |
| Stable sort | +0.149 ns | +0.174 ns | +0.025 ns | Both pass |
| Compaction | −0.839 ns | −2.423 ns | −1.584 ns | Both miss; regression |
| Packet CRC | +0.795 ns | +1.046 ns | +0.251 ns | Both pass |
| Ternary classifier | −1.914 ns | −1.105 ns | +0.809 ns | Improved; still misses |
| Histogram | +1.320 ns | +1.612 ns | +0.292 ns | Both pass |
| Byte RLE | −3.324 ns | −3.510 ns | −0.186 ns | Both miss; regression |
| Affine GEMM | −3.577 ns | −2.509 ns | +1.068 ns | Improved; still misses |

All 18 implementations routed legally and reported nonnegative hold slack. Six ordinary round-one optimizations improve setup WNS; three regress. The four passing designs already passed at baseline, so no initially failing timing case closed in this round. These are OOC physical outcomes; unrun functional/latency/throughput checks prevent verified IP acceptance.

The [December 12 optimizer audit](../optimizer-regression-audit-20261212/README.md) confirms that round one used the PPA Optimizer followed by RTL Generator, and explains the three regressions. A separate directed native RLE diagnostic now finds **both RLE versions incorrect on legal input**: baseline emits malformed partial-final packets; round one refuses those inputs. Those tuples remain physical measurements, with a known functional failure. The original full-regression status remains NOT_RUN; the new focused diagnostic is recorded separately.

The [detailed twelve-design review](../novel-batch-review-20261212/README.md) also finds **both histogram versions incorrect**: a nine-bit truncation turns the capacity 512 into zero in the read guard, so all count outputs are constant zero and the counters disappear in synthesis. Histogram's positive slack is not timing closure of a correct histogram. Of the five timing-passing distinct prompts across original and recovery runs, four have no specific functional failure established here and histogram has this known error; none has full functional verification.

Together with the original trellis and CSR trajectories, **11 of the 12 prompt designs now have complete four-tuples**: five designs meet timing in their measured versions, six miss timing, and the decoder has no physical result because it remains on manual hold. Recovery reruns are descendants of existing prompts, not additional distinct designs.

The recovery used **45 API calls**, estimated **$4.555** at the configured accounting rates. The original cohort plus recovery used **110 calls**, estimated **$11.771**, within the unchanged shared $30 cap. No calls are pending. This is accounting estimation, not an invoice reconciliation.

The [original twelve-run cohort](../novel-discovery-20261210/README.md) remains unchanged: two complete four-tuples and ten pre-RTL stops. Its trellis and CSR results are not rerun here. This recovery reuses nine existing prompts; it does not create nine new design samples. [Classification records](classification.json) · [Exact offline replays](offline-replay.json) · [Rerun status](STATUS.md).

[Campaign/lineage manifest](campaign-manifest.json) · [Nine zero-API preflights](preflight.json) · [Saved replay inputs and validated contracts](replay-inputs.zip) · [Frozen runtime and driver support](runtime-support.zip) · [Runtime-support integrity](runtime-support.json).

## Where the ten stopped

These failures occurred before RTL generation and Vivado. The semantic validator rejected architecture metadata or an independent reviewer requested a real correction. Then the Architect returned a local JSON patch, and Python rejected that patch's permitted-edit scope. After four revision attempts the graph stopped. This was neither an API-budget stop nor evidence that the hardware could not fit or route.

| Original design | Initial failure class | Why the correction stopped | Decision |
|---|---|---|---|
| Adaptive FIR | Missing scalar serialization order; signal role/class mismatch; lifecycle locator in wrong namespace | Whole serialization replacement was rejected, preventing later scalar corrections in the same atomic patch | Generalizable; rerun |
| Image window | Missing scalar serialization order; frame-tag role/class mismatch | Whole serialization replacement was rejected | Generalizable; rerun |
| Stable sort | Missing scalar tag order; payload role/class mismatches; lifecycle locator namespace | Same composite-edit rejection | Generalizable; rerun |
| Compaction | Six missing scalar serialization orders | Every attempted list/object initialization hit the composite-edit restriction | Generalizable; rerun |
| Packet CRC | Two missing scalar serialization orders | Whole serialization replacement was rejected | Generalizable; rerun |
| Ternary classifier | Eleven missing scalar orders; two role/class mismatches; missing lifecycle locator list | Order lists and then the missing locator list were blocked | Generalizable; rerun |
| Histogram | Missing scalar job-tag serialization order | Whole serialization replacement was rejected | Generalizable; rerun |
| Decoder check nodes | Reviewer found single-job lifecycle inconsistent with a pipelined stream; proposed repair also added excluded-input error behavior | Scalar-to-object lifecycle edit and repeated remove/add of one path violated local policy | **Manual hold; no automatic rerun** |
| Byte RLE | Two missing scalar tag orders | Whole serialization replacement was rejected | Generalizable; rerun |
| Affine GEMM | Missing order on five custom addressed layouts and one scalar tag | Whole serialization replacements were rejected | Generalizable; rerun |

The first nine eligible cases contain **28 missing scalar order declarations and five missing custom-layout order declarations**. Four designs also have role/class mismatches; three need lifecycle-locator corrections or initialization. Families overlap within a design. The decoder is a different stage history: its first architecture passed semantic validation, then contract review requested changes, and the revision phase failed.

## Generalizable family 1: a missing list-valued metadata field is not a redesign

The architecture describes each data object, including its logical dimensions and serialization. `serialization` says how the object appears on the interface. `index_order` names the logical axes in transfer order. A scalar object has no axes, so its explicit order is `[]`. A scalar here can be a complete 1024-bit packed transaction; it does not mean a single bit. No data bits or extra cycles are introduced by writing `index_order: []`.

The JSON schema allowed these contracts to omit `index_order`, while the later semantic checker required it. That exposed an internal front-end mismatch. GPT-5.3 repeatedly proposed the obvious correction, such as adding an empty list to a scalar tag. The patcher had a broad rule rejecting new list/object values and replacing existing composite fields. That rule treated metadata initialization as a possible architectural redesign, so the correct model response could not take effect.

For affine GEMM, the missing fields describe actual layouts: A uses row then K, B uses K then column, and zero-point/bias vectors use their declared axis. These orders must be model-authored and reviewed against the prompt's address formulas. The patcher does not guess axes from prose or silently normalize every object.

The new [bounded helper](../../../../orchestration/draft_serialization_patch.py) permits only an **unapproved draft** repair on an existing named data object when validation evidence names missing serialization order. It accepts:

```json
{
  "op": "add",
  "path": "/architecture_contract/data_objects/name=tag/serialization/index_order",
  "value_json": "[]"
}
```

It can also accept the original model's replacement of the whole `serialization` object, but only when the sole difference is adding `index_order`; kind, description and every other field must remain identical. Scalars must have no dimensions and an empty order. Tensor/custom layouts must explicitly name each declared dimension exactly once. Frozen contracts, new data objects, layout-kind changes, changed packing descriptions, duplicate/unknown axes and unrelated repairs do not receive this exception. The full resulting schema/reference/semantic validation and independent review remain mandatory.

## Generalizable family 2: semantic labels must match existing wire roles

A signal's role identifies its place in a transfer—payload or associated metadata—while `semantic_class` classifies the value. The taxonomy rejects contradictory combinations, such as an identifier class with a payload role or ordinary data class with metadata role. This says nothing by itself about changing a wire's bits.

The saved model corrections change only the affected signals' semantic-class labels: for example, tag-as-payload becomes a compatible data class, and existing metadata fields become compatible configuration/user-metadata classes. The old draft patcher already admitted those scalar edits. They were stranded behind the serialization failure in the same atomic patch. No port, width, direction, transaction handshake, arithmetic type or user-visible value is changed by the new exception. Independent review still checks that the resulting descriptions match the requested operation.

## Generalizable family 3: an edit path and a stored semantic locator are different

The Architect's patch uses a JSON pointer to select the contract field being edited, such as `/architecture_contract/verification_extensions/0/replaces_contract_paths/0`. The **string stored in that field** is a semantic locator, such as `/operations/packet_lookup/lifecycle_policy/job_overlap`. It uses an operation name, not an array index or artifact-root JSON pointer. FIR and sorting supplied the wrong namespace. Their saved scalar corrections already fix it and are permitted by the existing patcher.

Classifier omitted the list itself. The second new exception allows adding exactly the validator-requested `job_overlap` locator to an **already existing** lifecycle extension, owned by the named existing operation. The exact extension ID and locator must appear in validation feedback. Its behavior, target, observations and all other extension fields remain unchanged. This does not admit a new extension body, arbitrary waiver list, foreign operation, reset-policy override or frozen-contract mutation.

These extensions matter because a pipelined stream can have several accepted transactions in flight before earlier outputs retire. Marking it `single_inflight` contradicts that behavior. The existing extension already declared bounded overlap; the new locator field identifies the policy it overrides, rather than inventing a new overlap policy in Python.

## Why the decoder case is deliberately held

[Original decoder state and review evidence](../novel-discovery-20261210/n12-09-check-node16x12.zip).

The degree-12 min-sum decoder has sixteen independent check nodes. Each input transfer contains all 192 signed messages, and each accepted transaction must eventually emit its 192 edge results and tag. The application requires one input per clock with a ready sink, bounded pipeline latency and ordered retirement. Multiple transactions can therefore occupy different stages concurrently.

The first architecture was internally well-formed enough to pass validation, but it declared `job_overlap: single_inflight` while also promising an elastic pipeline and continuous acceptance. The independent reviewer correctly identified two incompatible implementations allowed by those statements: serializing all work behind one outstanding transaction versus using bounded concurrent pipeline slots.

The proposed response was more than missing bookkeeping. It attempted to replace the scalar lifecycle enum with an object containing an extension request, append a new lifecycle-extension declaration and add architectural invariants. It also specified that messages containing −128 must assert an error, allocate no output slot and produce no output. **The user prompt excludes −128 from the legal input domain.** No such illegal-input response is required by that prompt; making it a verification obligation expands the contract. Some of that drift was already present in the draft and then reinforced by reviewer feedback.

Python rejected the scalar-to-object type change. A later attempt removed and re-added the same path, which is legal in general JSON Patch but intentionally rejected by this local patcher's single-edit-per-path policy. Those guards should not be weakened merely to accept this candidate. An automatic generic composite exception would also admit new lifecycle/verification behavior, unlike adding a missing order to an otherwise unchanged scalar description.

Before rerunning this case, manual architecture analysis should separate the legal-input domain from optional error behavior, choose a consistent bounded-overlap policy supported by the lifecycle schema, express it through the proper existing extension mechanism, and check that the public ports and legal behavior remain exactly as requested. Then obtain a fresh independent review. The hardware workload is ordinary; the unusual part is the scope and semantic drift of this particular proposed repair. The common pipeline-overlap concept itself is not being dismissed as design-specific.

## Evidence and rerun protocol

The [offline replay](offline-replay.json) applies the **same saved GPT-5.3 patches** to the same saved candidates and feedback. Original patcher: **9/9 rejected**. Patched path: **9/9 accepted and fully schema/reference validated**. This replay made **zero new model calls**. It demonstrates a causal repair of contract admission, not fresh model generation or functional/PPA acceptance. **Fifty-nine patcher/regression tests pass**, including frozen-contract, unrelated-field, layout-change, foreign-locator and atomic-failure rejection tests.

The nine separately labeled child runs use the same original prompts, clocks, I/O constraints and public semantics. They begin at the repaired contracts and **fresh GPT-5.3 ContractReviewer approval**, then proceed through RTL generation, source inspection, static/lint and baseline plus one optimization. A review can still find other problems; the usual bounded revision loop remains active. The unusual decoder is excluded. Original failures and the two original completed trajectories remain intact.

The recovery shares the **original $30 ledger and remaining balance**. It does not reset spending or create a new allowance. Each new recovery invocation retains a 14-call ceiling; the parent calls remain charged and visible in the shared ledger. Model pinning, six active worker slots, two Vivado slots, source hashes, two-submission accounting and functional verification NOT_RUN remain. No synthetic tuple is created from an offline contract.

[Recovery driver](../../scripts/novel_metadata_recovery.py) · [Read-only collector](../../scripts/collect_novel_metadata_recovery.py) · [Tests](../../../../tests/test_draft_serialization_patch.py). Lab root: `/mnt/storage/alex/ppa-guidance-study-20261201/novel-metadata-recovery-20261210`. The frozen runtime changes only the patcher integration, draft-repair guidance and bounded helper; metadata replay does not change operation semantics or approved contracts.
