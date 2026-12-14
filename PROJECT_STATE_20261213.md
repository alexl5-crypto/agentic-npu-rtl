# RTL architecture-subagent project: state as of December 13, 2026

Snapshot taken at approximately **20:26 CST on December 13, 2026**. This document covers the shared experiment branch, the original 30-trajectory archive, guidance and inspector experiments, subsequent recovery work, and the newer twelve-prompt batch. It distinguishes historical measurements from current execution and from proposals that have not been tested.

**The project has a useful discovery dataset and several concrete physical improvements, but it has not yet demonstrated the proposed library of automatically applied rules across approximately 30 matched improvement cases.** The strongest results are upfront-guidance examples, recovery of previously illegal routes through several iterations of readout/locality work, and repairs that let architecture contracts advance. The newest batch expands workload variety, but has no matched guided-versus-unguided replay yet and includes two known incorrect designs.

## 1. Current state at a glance

| Question | Current answer |
|---|---|
| Where is the project? | `/home/alex/arch_subagent_experiments`, branch `arch_subagent_experiments` |
| What is the shared remote? | [Experiment branch](https://github.com/alexl5-crypto/agentic-npu-rtl/tree/arch_subagent_experiments) |
| What is Manvi's upstream? | [Severus-Matthew/agentic-npu-rtl](https://github.com/Severus-Matthew/agentic-npu-rtl), base branch `blackhole` |
| Primary design inventory | 30 original trajectory rows plus 12 newer prompt IDs: **42 primary inventory rows**, with related workloads and size variants explicitly retained |
| Complete primary four-tuples | **25**: 14 original plus 11 newer; this does not count replay tuples again |
| Historical optimization recipes | **18** preserved R67 rule cards; these are not eighteen implemented compiler passes |
| Main RTL-pattern inspector | Unregistered global accumulator readout; seven historical physical replay cases, followed by refinements |
| Other executable analysis | A report-assisted memory/fanout/locality screen and a serial-DSP-reduction report screen; coverage and integration limits below |
| Newest batch | 11 complete tuples from 12 prompts; five timing passes, six timing misses, one pre-RTL hold |
| Known correctness failures in newest batch | Histogram and RLE, both measured versions |
| Current physical work | No Vivado process observed in the process check; latest discovery, refinement and hybrid runs have finished |
| Older processes still present | Five replay workers plus one monitor remain alive; all workers are parked at old manual post-implementation review gates |
| Proven general automatic efficiency gain? | Not yet across a held-out, matched multi-design evaluation |

“42” counts registered primary trajectory/prompt rows, **not 42 unrelated operator families**. The two original matrix batches intentionally contain related applications. Recovery children, repeated candidates, guided/control arms and native probes have separate identities and must not inflate that denominator.

## 2. Objective and the standard of evidence

The intended workflow is to discover recurring RTL/physical failures, express each as a cheap deterministic trigger plus a constrained repair hint, and ask the existing GPT-5.3 generator to implement the repair. A collaborator should be able to identify the affected logic, understand the permitted transformation, reproduce the evidence, and check that nonmatching designs are left alone.

The target trajectory is:

```text
(RTL0, PPA0, RTL1, PPA1)
```

The sources must be the exact versions handed to the corresponding implementations. A legal route with negative setup slack supplies a PPA point; an illegal route supplies diagnostics and null PPA. A source/contract failure can leave any later slots absent. A complete tuple does not imply timing closure or correct computation.

The agreed improvement tiers remain:

1. **Better result within a matched budget:** guidance reaches a route, timing/resource target or numerical improvement that its control does not reach within that budget. “Never” cannot be established beyond the tested budget.
2. **Faster convergence:** both reach the declared goal, but guidance uses fewer implementation rounds or less elapsed time.
3. **Earlier routing:** an upfront repair avoids a failed first physical run; include inspection/rewrite overhead in the time comparison.
4. **Lower model cost:** equivalent result quality with fewer calls/tokens or lower accounted cost, including retries.

An improved negative WNS can count as useful progress without full closure. WNS is worst setup slack; larger is better. However, a timing gain on incorrect hardware is not evidence of a faster correct implementation. OOC FPGA results also do not establish shell-integrated or board-level performance.

The current discovery evidence is mostly single trials with evolving investigator advice. It should not be presented as a repeated-seed, held-out evaluation of an immutable compiler-like rule library.

## 3. Repository, code and integration status

The repository was clean at the start of this snapshot. Its preceding HEAD was `6a94148`, which records the detailed latest-batch review and histogram diagnosis. The preceding optimizer audit is `ab9927a`. Those commits were pushed to the experiment branch. This report is a subsequent documentation snapshot.

Manvi's `blackhole` branch was fetched during this check; its observed HEAD is `7334646c4542a9e1f27aace72d31377f36282ee4`. The original routing-recovery submission is [PR #1](https://github.com/Severus-Matthew/agentic-npu-rtl/pull/1), from `fix/recover-illegal-vivado-routing`, commit `e49fb37`. Its saved publication receipt records it as published/open on December 3. That commit is not an ancestor of the fetched upstream HEAD. This check does not establish the current PR UI state or whether an equivalent change was applied differently; do not assume the full experiment branch has been merged upstream.

| Component | Implemented state | Remaining limitation |
|---|---|---|
| Explicit illegal-route recovery | The experiment branch classifies explicit illegal routing, preserves source-bound diagnostics, and routes to bounded Debugger/RTL repair | Recovery does not guarantee a routable repair; malformed/missing evidence remains incomplete |
| Default functional gates | Native graph requires fresh functional verification before implementation | This is different from the experimental STATIC_ONLY collections |
| Source accumulator inspector | Frozen inspector and later parser revision are preserved; experimental drivers invoke the hook | The default shared graph does not yet contain the automatic inspector integration |
| One-round static-only collection | Frozen opt-in drivers ran inspector/static checks and capped physical submissions at two | This is not the planned minimal functional smoke-check profile; full behavior was untested |
| Earlier contract/parser repairs | Port-header parsing, bounded draft deletions, index-domain interpretation, missing parameter/append handling and guidance were repaired | Five architecture-only recoveries stop at the RTL handoff; no resulting PPA was established there |
| New metadata patch admission | Narrow draft-only serialization-order and lifecycle-locator additions are admitted and revalidated | Broader semantic rewrites remain outside the exception; decoder remains held |
| Physical evidence and dataset | Source hashes, report manifests, archives, family records and result tables are checked in | Full checkpoints live in external artifact storage; machine-specific paths require explicit mapping |

The routing fix addresses a real flow defect: Vivado can exit zero while reports say routing is illegal. Previously the parser returned a generic incomplete result and the flow exited. The repair distinguishes `ROUTING_FAILED` with null PPA, binds diagnostics to source, sends the case to the Debugger, counts implementation repairs separately, and requires a fresh configured verification/implementation attempt. The published backport has a recorded **118-test** regression result. It is independent of skipping functional verification.

The collaborator entry point is [howto.md](howto.md). The [study directory](multigent/experiments/arch_subagent/README.md), [workflow and scoring](multigent/experiments/arch_subagent/STUDY_WORKFLOW.md), [dataset guide](multigent/experiments/arch_subagent/DATASET.md) and [ruleset index](multigent/experiments/arch_subagent/RULESETS.md) provide the working structure. The distinction between default graph and opt-in study drivers remains important when following launch instructions.

## 4. Data inventory and counting

The December 7 archive contains **64 indexed experimental records**, including the 30 primary trajectories and multiple arms, probes and replays. It is a broader archive, not 64 independent designs.

| Archived record population | Records | Complete native tuples in that population |
|---|---:|---:|
| Original matrix trajectories | 20 | 9 |
| Original toy trajectories | 10 | 5 |
| Historical guidance arms | 10 | 0; paired-arm comparisons have their own definition |
| Inspector replays | 7 | 3 |
| Supplemental measurements | 9 | 0 |
| Temporary selector arms | 4 | 0 |
| Temporary generation records | 2 | 0 |
| Routing-recovery debugging | 1 | 0 |
| Native U55C shell build | 1 | 0 |

The newer pool adds twelve primary prompt IDs. Its twelve original invocations and nine metadata-recovery children are **21 invocations for twelve prompts**. Eleven selected lineages now contain full tuples. Later readout refinements and the hybrid physical follow-up are additional candidates on existing matrix designs; they are not new workload samples.

Therefore, the primary tuple total is **14 + 11 = 25 across 42 inventory rows**. The three archived inspector tuples are separate replay measurements and are not added to the primary total. One-off repaired candidates with one physical measurement also do not become four-tuples by borrowing another lineage's baseline.

Among those 25 complete primary tuples, round one passes setup in **10** and misses in **15**. Histogram is included in the ten passes despite being incorrect. Three additional original primary rows have only a legal baseline measurement; the remaining fourteen primary rows have no legal baseline in their preserved original/selected lineage. Later routed descendants are reported separately below, so this inventory classification does not erase their recoveries.

The [machine snapshot](multigent/experiments/arch_subagent/reports/project-state-20261213/snapshot.json) includes original tuple records, ledger summaries, parked-process identities and source-document hashes. Detailed archived rows are in the [original scorecard](multigent/experiments/arch_subagent/reports/archive-20261207/README.md); all newer architectures and rounds are described in the [twelve-design review](multigent/experiments/arch_subagent/reports/novel-batch-review-20261212/README.md).

## 5. Original 30 trajectories: what failed and what improved

The original baseline classification is preserved rather than overwritten by later descendants:

| Original scored baseline | Count | Ordinary-flow outcome |
|---|---:|---|
| Illegal route | 7 | Historical flow stopped before round one; later recovery experiments are separate |
| Legally routed but missed setup | 13 | Eleven measured round one and all eleven improved slack; two reached timing closure; two stopped on API budget |
| Stopped before implementation | 6 | Contract/architecture or source-validation failures |
| Legally routed and met timing | 4 | Three measured round one and remained passing; one stopped on API budget |

This yields fourteen original full tuples. The two new physical closures in that original ordinary-optimization population are toy D02 and D05; they are not evidence of an added inspector's benefit.

The six pre-implementation exits were batch-1 hybrid, batch-2 QKV/attention/gated-FFN, and toy H02/H03. Subsequent architecture-only work got **five to READY_FOR_RTL**: QKV, attention, gated FFN, H02 and H03. It did not generate/measure their new RTL. Batch-1 hybrid remains deferred. The [architecture recovery report](multigent/experiments/arch_subagent/reports/front-end-recovery-20261207/README.md) retains all development phases: 36 Architect and 12 Reviewer calls, including unsuccessful retries. These are not five new physical successes.

The [all-30 failure analysis](multigent/experiments/arch_subagent/reports/archive-20261207/failure-analysis.md) identifies serial arithmetic reductions, distributed controls, indexed result collection and operand-memory paths. It samples report paths and follows them into RTL; a family's presence in source is not proof it alone caused congestion.

## 6. Accumulator-readout experiments: current result across all descendants

The central producer/consumer mistake is that thousands of distributed PE accumulators must reach one first response register through a global combinational selector. Registering the scalar output after the entire selector does not split that collection path. A useful repair selects within small local groups, registers those values, and combines them through bounded registered stages, while keeping request index, valid and payload aligned.

The **first inspector-driven implementation recovered legal routing in 3/7 cases**. FFN and both tracking cases still failed; hybrid was rejected before implementation because a sibling GEMV selector remained. The frozen inspector missed that sibling branch. A later source revision tightened detection, but the historical physical results still belong to the frozen version.

Sharpened GPT-5.3 guidance then tested four difficult cases. Both tracking designs recovered routing; FFN and hybrid still aborted at congestion level 7. A subsequent combined memory/locality repair recovered hybrid routing.

| Original routing-failure design | Representative legal descendant now recorded | Attribution and unresolved issue |
|---|---|---|
| Batch-1 gated FFN | Later baseline repair: WNS −0.520 ns | First patch worsened conflicts; newest fine-tree candidate also failed. A legal older version exists. Separate operand-wavefront correctness defect remains. |
| Batch-1 stereo | Inspector baseline −1.563 ns; ordinary round one **+0.022 ns** | First patch recovered routing; later ordinary optimization closed timing. Full arithmetic verification unrun. |
| Batch-1 tracking | Sharpened r2: −0.572 ns | Registered small leaves and bounded merges recovered routing after a severe first-patch regression. Operand/control timing still misses. |
| Batch-1 GRU | Inspector baseline/round one −1.292 ns | Legal routing recovered; operand delivery was another measured suspect, so selector-only attribution is unresolved. |
| Batch-2 stereo | Inspector baseline −1.813 ns; round one −1.225 ns | Legal routing recovered and slack improved; still misses. |
| Batch-2 tracking | Sharpened r1: −0.195 ns | Recovered legal routing; request-index distribution remains timing-critical. |
| Batch-2 hybrid | Combined follow-up r1: −2.044 ns | Memory-bank extraction plus different result locality recovered routing; contribution of either change is not isolated. |

Thus **all seven original illegal-route cases now have at least one legally routed descendant somewhere in the recorded investigations**. This is not a 7/7 success rate for the initial inspector, one fixed rewrite, or a single optimization round. Advice evolved, extra attempts were used, added readout latency was allowed, and correctness remains qualified. Only batch-1 stereo has a recorded timing-passing descendant in this table.

The [refinement report](multigent/experiments/arch_subagent/reports/accum-readout-refinement-20261208/README.md) and [FFN/hybrid diagnosis](multigent/experiments/arch_subagent/reports/ffn-hybrid-failure-20261209/README.md) explain why source grouping was insufficient: command fanout remained huge, hard-mux/control-set demand rose, logical tiles were physically scattered, and memory inference failed independently of readout.

The newest [hybrid follow-up](multigent/experiments/arch_subagent/reports/hybrid-physical-followup-20261209/README.md) is finished: legal route, setup −2.044 ns, hold +0.019 ns at unchanged 250 MHz, 4,096 DSPs retained, and BRAM increased from 80 to 338 tiles. Focused readout/memory checks passed; full arithmetic verification did not run. This is a combined repair, not an isolated memory-only ablation.

The separate native U55C/HBM dual-GEMM shell experiment failed routing. It is indexed independently; the U280 OOC recoveries do not close that shell design. The two `twoGEMM48x48Test*` copies do not supply two independent physical successes.

## 7. Guidance, timing rules and what is actually implemented

| Item | Current implementation/evidence | What is not established |
|---|---|---|
| 18 historical R67 cards | Preserved successful-stage explanations, triggers, proposed transformations and original evidence boundaries | Eighteen executable or independently transferred passes |
| Accumulator source inspector | Executable Python detector, hints, fixtures, seven replay cases, later parser refinement | Reliable closure from one hint; complete detection; default-graph integration |
| Physical follow-up screen | Executable checks for BRAM→LUTRAM fallback, very high command fanout and broad placed tile geometry | Independent contribution of each trigger; held-out thresholds |
| Serial DSP reduction screen | Executable report screen, with six report/source-confirmed positives among original 30 | A new guided-versus-control generator experiment or automatic production hook |
| Front-end metadata rules | Implemented draft/schema/parser repairs with regressions and recovered contract handoffs | Hardware PPA improvement caused by those metadata edits |
| Newer optimizer observations | Per-design plans/diffs for control fanout, priority selection, operand mapping and packing | A validated generalized detector for each observed improvement |

The serial-reduction screen found six matches, eleven report nonmatches and thirteen unknowns lacking a legal routed baseline. Five matched designs have ordinary measured rewrites; all five improve slack, and two close timing. The unmeasured sixth is D03. These observations motivate a future rule but are not new subagent-guided wins. [Coverage and concrete RTL explanations](multigent/experiments/arch_subagent/reports/serial-reduction-family-20261209/README.md).

Historical guidance comparisons remain useful examples:

| Comparison | Control → guided WNS | Recorded interpretation |
|---|---:|---|
| C02 candidate scores | −66.312 → +0.033 ns | Upfront guidance produces a timing-passing design |
| C04 candidate scores | −54.615 → +0.035 ns | Upfront guidance produces a timing-passing design |
| C05 convolution scores | −4.872 → +0.352 ns | Upfront guidance produces a timing-passing design |
| C03 feature-cache lookup | No accepted routed comparison | Both arms fail the synthesis variable-size limit |
| H06 shared-baseline optimization | +0.223 → +0.076 ns | Both pass; guided result has worse setup margin |

C02/C04/C05 combine arithmetic pipelining, valid/payload separation and guarded reset cleanup. Their gains do not isolate one rule. H06 does not support a timing-margin win, and no unmeasured token/time advantage should be inferred. Separate fixed-source interventions also have recorded gains, but their investigator-authored lineage must not be relabeled as GPT-5.3 inspector performance. [Pairs and ruleset index](multigent/experiments/arch_subagent/RULESETS.md).

The R17→R18 and R18→R19 ideas remain architectural precedents: remove unnecessary payload clock-enable dependence while retaining aligned validity; remove payload reset only when reset/control semantics make its value unobservable. They are not permission to delete accumulator initialization, startup clears or valid state. A tracking repair that removed protected startup behavior was correctly rejected.

## 8. New twelve-prompt batch and its one optimization each

Ten prompts target non-GEMM/GEMV applications; the other two are runtime CSR SpMV and affine-quantized GEMM. All use GPT-5.3, static checks and two physical submissions at fixed constraints. The accumulator inspector returned NO_TRIGGER throughout. Round one uses the **ordinary PPA Optimizer and RTL Generator**, not an optimizer-free control or added-rule replay.

The initial batch completed two tuples and stopped ten times in the architecture front end. Narrow patch admission let nine saved metadata corrections pass deterministic replay and fresh review. All nine child runs completed both legal routes. Decoder remains held for an inconsistent single-inflight/pipelined lifecycle and scope drift around excluded −128 inputs.

| New prompt | Baseline → round-one WNS, ns | Optimization and current interpretation |
|---|---:|---|
| Adaptive FIR, 8 channels/32 taps | +0.179 → +0.236 | Local enable coding; both pass, behavior unverified |
| Image 3×3 window | −0.183 → −0.279 | Balanced row sums lower logic delay, but extra wire delay wins; both miss |
| Stable 32-record sort | +0.149 → +0.174 | Stage-local CE coding; slight margin gain, global stall remains |
| Stable 32-lane compaction | −0.839 → −2.423 | Unregistered 4×8 hierarchy adds another global variable placement network; LUTs double |
| Packet CRC512 | +0.795 → +1.046 | Result write/control refactor; both pass, behavior unverified |
| 128-rule ternary classifier | −1.914 → −1.105 | Grouped priority selection reduces depth; still misses |
| Histogram16×512 | +1.320 → +1.612 | **Incorrect in both versions; read output tied to zero and counters removed** |
| Trellis ACS64 | +0.067 → +0.234 | Lane-local ACS/control refactor; both pass, behavior unverified |
| Decoder16×12 | No RTL/PPA | Architecture/review hold; no measured optimization |
| Byte RLE8 | −3.324 → −3.510 | Deep count/ready dependence remains; **both versions also fail legal-input behavior** |
| CSR SpMV32×256 | −2.785 → −2.721 | Register accumulator before final row write; small gain, gather/accumulation still critical |
| Affine GEMM8×8×128 | −3.577 → −2.509 | Shared operand differences and DSP-intended MACs; DSP count 0→64, still misses |

Raw WNS improves in eight of eleven attempts and worsens in three. No initially timing-failing design closes in this batch. These counts include incorrect candidates; they are not success rates for optimizing correct IP.

The five timing passes comprise **four designs without a specific functional failure established here**—FIR, sort, CRC, trellis—and the known-incorrect histogram. The six timing misses comprise image, compaction, classifier, RLE, CSR and affine GEMM. None has full functional verification. The [detailed December 12 report](multigent/experiments/arch_subagent/reports/novel-batch-review-20261212/README.md) explains each interface, architecture, baseline, emitted rewrite, resources and remaining failure.

### Correctness and optimizer findings that must accompany those numbers

**Histogram:** the RTL compares a nine-bit read address with `NUM_BINS[BIN_WIDTH-1:0]`. With 512 bins and width nine, the bound truncates to zero. All reads return zero; both Vivado logs explicitly report every `out_count` bit tied to zero. Its 31/34-LUT physical footprint is a symptom of removed computation, not an efficient histogram. Neither version has been repaired or remeasured.

**RLE:** a directed native diagnostic shows that a final packet encoding to one pair gets malformed count-8/count-9 output in baseline, and is never accepted in round one. The rewrite adds a nonnegative guard after subtracting eight slots from a short final beat, suppressing ready. Eight distinct bytes pass that limited test; it is not a full functional suite. Neither version has been repaired or remeasured.

**Bad advice versus bad implementation:** compaction is the clearest poor direction: hierarchy without a timing boundary added mux work. Image arithmetic improved, but physical routing worsened. RLE's claimed summary-based ready still depends on the entire byte-processing loop; the generator did not achieve the intended separation. The optimizer referenced correct baseline evidence, so the audit does not support a blanket claim of fabricated timing facts.

**Overconstrained architecture:** exact one-cycle compaction, same-cycle final image retirement, three-cycle RLE completion and an exact GEMM phase schedule were stricter than the public bounds. The optimizer was required to preserve them. A useful future flow must distinguish user requirements from revisable internal choices and explicitly amend a blocking internal schedule. [Optimizer audit](multigent/experiments/arch_subagent/reports/optimizer-regression-audit-20261212/README.md).

## 9. Current execution: active work versus parked processes

The latest batches and physical follow-ups have terminal results. No active Vivado process was observed. However, the old December 3 inspector campaign still has these live workers:

| Worker | Parked location | Existing physical data |
|---|---|---|
| Batch-1 FFN, PID 1103420 | Post-implementation review, iteration 0 | Legal repaired baseline −0.520 ns; no round-one pair |
| Batch-1 stereo, PID 1103421 | Post-implementation review, iteration 1 | Complete physical pair, ending +0.022 ns |
| Batch-1 GRU, PID 1103423 | Post-implementation review, iteration 1 | Complete physical pair, ending −1.292 ns |
| Batch-2 stereo, PID 1103424 | Post-implementation review, iteration 1 | Complete physical pair, ending −1.225 ns |
| Batch-2 tracking, PID 1103425 | Post-implementation review, iteration 0 | Failed implementation; later successful refinement is a separate run |

Monitor PID 1103427 is also alive. These processes are sleeping; their review requests date from December 4. The campaign's `review_wait()` polls for a source-bound independent review receipt. It does not call GPT or Vivado while waiting. Their shared API ledger has no pending calls. A refreshed monitor timestamp is therefore not evidence that new physical optimization is happening.

Batch-1 tracking and batch-2 hybrid were halted by rejected source reviews in that old campaign. Later tracking/hybrid experiments are different lineages. No review was rubber-stamped, no process was killed and no run was resumed for this documentation request. The presence of a complete pair for stereo/GRU does not mean the old worker has finalized its graph status.

## 10. API accounting and budget boundaries

Three relevant SQLite campaign ledgers were read directly in read-only mode. Their settled response IDs do not overlap. The original shared ledger also carries earlier spending not itemized as calls in that database.

| Ledger scope | Cap | Itemized calls | Estimated spend, including recorded carryover | Conservative charged amount including carryover | Available against cap |
|---|---:|---:|---:|---:|---:|
| Original shared matrix/toy/guidance study | $50 | 410, plus unitemized carryover calls | $48.992 | $49.412 | $0.588 |
| Additional routing-debug/old-inspector campaign | $15 | 76 | $10.251 | $10.431 | $4.569 |
| New novel batch plus metadata recovery | $30 | 110 | $11.771 | $11.904 | $18.096 |

These ledgers contain **596 itemized settled calls**, plus carried-over earlier usage, and no pending/uncertain call states. The three covered scopes sum to **approximately $71.013 estimated / $71.747 conservatively charged**, including carryover. This is **not a reconciled all-project invoice total**.

Additional separately logged development work includes 48 architecture/reviewer calls in the five-case front-end recovery, eight generator calls across readout refinement attempts, and one generator call for the final hybrid physical follow-up. Their usage records are preserved, but they are not in the three ledger totals above. Other local probes and historical records also have their own accounting boundaries. Do not add old `status.json` summaries to a ledger that already includes them; for example, a December 2 study summary is stale and overlaps the original shared ledger.

No new model calls were made to prepare this report. Available amounts remain attached to their original authorized scopes; this snapshot neither reallocates budgets nor starts a new experiment. Physical machine/license time is also not included in the API-dollar estimates.

## 11. Remaining work, in priority order

1. **Protect result interpretation and inexpensive correctness checks.** Keep histogram/RLE flagged as incorrect. Define a minimal smoke-check profile for legal boundary cases, reset/restart and stalls before expensive implementation; STATIC_ONLY is not that profile. A capacity/index-width check and constant-output/resource sanity screen are promising general guards, but their fix/replay evidence is still needed.
2. **Resolve parked-worker administration explicitly.** Review or retire old workers against their exact source/result signatures, preserving measurements. Three already have full physical pairs. Their existence must not be reported as active experimental progress.
3. **Complete shared-flow integration.** Bring the inspector hook, no-trigger path, bounded hint/rewrite behavior, source-bound review and two-submission study accounting into one reviewed opt-in flow. Preserve the default full-verification behavior and routing recovery.
4. **Freeze rule versions before comparisons.** Keep the source readout rule separate from memory-mapping and placed-locality follow-ups. Record exact triggers, supported semantics, positive/negative fixtures and UNKNOWN behavior. Do not tune the evaluated rule silently after inspecting its test result.
5. **Run matched control/guided experiments.** Use identical prompts or baseline RTL, model, evaluator, constraints and budgets, with the rule as the controlled difference. Include inspector overhead, failed submissions, all model retries, queue wait and time to target. Record the best legal candidate rather than replacing it with a worse latest rewrite.
6. **Use the newly classified workloads for the next hypotheses.** Serial reductions have six confirmed old matches; classifier priority depth and operand selection/DSP inference supply newer examples. Repair correctness and revise overstrict internal latency where needed before treating another physical result as useful optimization evidence.
7. **Keep deferred problems separate.** Decoder needs coherent overlap/legal-input contracts; batch-1 hybrid needs architecture convergence; FFN needs operand-wavefront correctness and careful routing work from its known legal source. U55C/HBM shell placement remains a separate integration experiment.
8. **Broaden only after the pilot is reviewable.** The 3–6 week plan and roughly thirty improved failure cases remain a target. Freeze disjoint family ownership/holdouts, retain passing controls and failures, and collect false triggers and overhead. Existing prompts used to derive rules are development evidence, not held-out transfer tests.

The intended final deliverable remains a library of cheap detectors and constrained generator hints, backed by a table showing numeric benefit at one of the four tiers on realistic designs. The current evidence is a substantial starting point for that pilot; it does not yet satisfy the approximately-thirty-improved-design endpoint.

## 12. Where to begin reading or resume work

| Need | Starting point |
|---|---|
| Collaborator setup and launching | [howto.md](howto.md) |
| Workflow, milestones and four improvement tiers | [STUDY_WORKFLOW.md](multigent/experiments/arch_subagent/STUDY_WORKFLOW.md) |
| Dataset records, sources and portable extraction | [DATASET.md](multigent/experiments/arch_subagent/DATASET.md) |
| Current rule outcomes, failures and limits | [RULESETS.md](multigent/experiments/arch_subagent/RULESETS.md) |
| Original 30 designs and failure families | [Failure analysis](multigent/experiments/arch_subagent/reports/archive-20261207/failure-analysis.md) |
| How the readout guidance evolved | [Inspector process](multigent/experiments/arch_subagent/reports/accumulator-inspector-process-20261209.md) |
| Four hard readout cases | [Refinement report](multigent/experiments/arch_subagent/reports/accum-readout-refinement-20261208/README.md) |
| Final hybrid routing recovery | [Hybrid physical follow-up](multigent/experiments/arch_subagent/reports/hybrid-physical-followup-20261209/README.md) |
| Latest twelve designs in detail | [December 12 full batch review](multigent/experiments/arch_subagent/reports/novel-batch-review-20261212/README.md) |
| Why three optimizer attempts regressed | [Optimizer audit](multigent/experiments/arch_subagent/reports/optimizer-regression-audit-20261212/README.md) |
| Exact counts, parked processes and ledger snapshot for this date | [December 13 machine snapshot](multigent/experiments/arch_subagent/reports/project-state-20261213/snapshot.json) |

Git contains reviewable prompts, code, manifests and compact evidence. Large native bundles/checkpoints remain principally under `/mnt/storage/alex/ppa-guidance-study-20261201` and the original matrix archive `/mnt/storage/alex/gemm-trajectories-20261201`. The producing notes/tools are under `/home/alex/Documents/ppa-guidance-study-20261201`. Resolve those storage collections explicitly on another machine. Read exact archived RTL/report identities when resuming; a mutable current `rtl/` directory is not sufficient provenance.
