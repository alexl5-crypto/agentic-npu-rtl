# Rulesets and observed outcomes

Updated December 14, 2026. This index links the implemented inspector, historical generation guidance, ordinary optimization examples and flow repairs to the designs evaluated. WNS is setup slack in nanoseconds. Larger is better. Routing-conflict counts compare illegal implementations. Read each result together with its measurement scope and verification record. [All numerical pairs](reports/archive-20261207/pairs.csv) · [30-design analysis](reports/archive-20261207/failure-analysis.md) · [Latest twelve-design review](reports/novel-batch-review-20261212/README.md)

## Accumulator-readout inspector

All seven original routing failures now have a legal routed descendant. Three routed after the first inspector-guided rewrite. The other four needed native Debugger feedback or case-specific follow-up. Only batch‑1 stereo met setup timing, after ordinary PPA optimization. [December 14 seven-design results and decision](reports/patchup-evaluation-20261214/README.md)

The frozen Python detector identifies a large accumulator collection feeding a response register through unregistered selection and asks the existing RTL generator to pipeline local selections. It was used in seven archived replays. Added readout latency was permitted and functional simulation was unrun. Its automatic hook in the shared graph remains pending. [Rule and fixtures](rules/accumulator-readout/README.md)

| Design | Original → first patched implementation | Later recorded result | Assessment |
|---|---|---|---|
| [b0001-03-gated-ffn](data/pairs/inspector-b0001-03-gated-ffn.json) | 134,054 conflicts → 158,487 conflicts | Later baseline repair routed at −0.520 ns. | First patch worsened congestion. Later recovery reached a legal route; its contribution is combined with another repair. |
| [b0001-04-stereo](data/pairs/inspector-b0001-04-stereo.json) | 21,470 conflicts → legal route, WNS -1.563 | One ordinary optimization then reached +0.022 ns. | First patch recovered routing. Subsequent optimization closed timing. |
| [b0001-05-tracking](data/pairs/inspector-b0001-05-tracking.json) | 4 conflicts → 98,656 conflicts | Manual review halted the run. | Regressed. Registered tile candidates still converged at a large central selector. |
| [b0001-06-gru](data/pairs/inspector-b0001-06-gru.json) | 26,096 conflicts → legal route, WNS -1.292 | Round one remained −1.292 ns. | First patch recovered routing. The baseline physical evidence also implicated operand delivery, so selector-only attribution is unresolved. |
| [b0002-04-stereo](data/pairs/inspector-b0002-04-stereo.json) | 298,117 conflicts → legal route, WNS -1.813 | Round one improved to −1.225 ns. | First patch recovered routing. Later timing improved and still missed. |
| [b0002-05-tracking](data/pairs/inspector-b0002-05-tracking.json) | 19,865 conflicts → IMPLEMENTATION_FAILED | A second implementation also aborted routing. | Failed to recover. Vivado reported global congestion level 7. |
| [b0002-10-hybrid](data/pairs/inspector-b0002-10-hybrid.json) | 75,030 conflicts → NO_IMPLEMENTATION | Manual review halted before a new implementation. | No physical comparison. The proposed rewrite left an additional GEMV selector. |

The first patched implementation recovered routing in **3/7** replays, two had terminal illegal routes with conflict counts, one aborted routing and one stopped before implementation. Several archived workflow statuses remain `AWAITING_CODEX_REVIEW`. These physical outcomes remain subject to their recorded review and functional limits. The [follow-up detector](rules/accumulator-readout/followup/replay.json) was replayed offline on source. It has no separate physical results.

A [December 8 refinement experiment, completed December 9](reports/accum-readout-refinement-20261208/README.md) reassesses the four unsuccessful cases and asks GPT-5.3 for contiguous 4×4 leaves followed by registered two-input merges at every level, including both GEMM and GEMV paths. **Both tracking designs recovered legal routing**, at WNS −0.572 ns (batch 1) and −0.195 ns (batch 2), with all 4,608 DSPs retained in each. FFN and hybrid aborted routing at global congestion level 7. This is two routing recoveries and zero timing closures in the four new trials. That report records independent source review, focused readout checks, and new physical results separately from the seven historical first attempts. Investigator-supplied guidance is not an automatic improvement in the frozen inspector.

An earlier temporary selector workflow also has two pairs. [Batch 2 stereo](data/pairs/temporary-b0002-04-stereo.json) improved WNS from −1.787 to −1.187 ns. [Batch 1 FFN](data/pairs/temporary-b0001-03-gated-ffn.json) had a legal control at −0.853 ns and a patched implementation failure. Those records have different lineage qualifications from the seven inspector replays.

The [December 9 FFN/hybrid analysis](reports/ffn-hybrid-failure-20261209/README.md) identifies remaining request broadcasts, hard-mux mapping and misplaced logical tile groups. Native one-row GEMV synthesis also demonstrates BRAM recovery through preserved RAM-bank modules (592 → 0 distributed-RAM LUTs; 0 → 4 BRAM tiles). This is diagnostic evidence, with no new legal route or automatic inspector rule claimed.

## Generation guidance and fixed-source experiments

These results evaluate prompt guidance or investigator-authored RTL changes. The C02/C04/C05 guidance bundles combine registered reductions, payload/valid separation and guarded reset cleanup. Their outcome does not isolate the benefit of any individual component. [Guidance text](rules/historical-guidance)

| Ruleset / intervention | Design or pair | Control / parent → guided / edited WNS | Observed outcome |
|---|---|---:|---|
| Pipeline, valid and reset guidance | [Four 96-term candidate scores](data/pairs/c02.json) | -66.312 → +0.033 | Guided first implementation closed timing. |
| Hierarchical memory selection guidance | [Feature-cache lookup](data/pairs/c03.json) | Unavailable | Both arms exceeded the synthesis variable-size limit. No routed WNS comparison. |
| Registered arithmetic and payload/reset guidance | [Two 80-term candidate scores](data/pairs/c04.json) | -54.615 → +0.035 | Guided first implementation closed timing. |
| Registered arithmetic and payload/reset guidance | [Four 112-term convolution scores](data/pairs/c05.json) | -4.872 → +0.352 | Guided first implementation closed timing. |
| Historical R67 catalogue guidance | [Dot128 paired optimization](data/pairs/h06.json) | +0.223 → +0.076 | Both pass. Guided lost 0.147 ns of setup margin. |
| Reduction mapping change | [D01 dot product](data/pairs/fixed-d01-mapping.json) | +0.412 → +1.315 | Both pass. Setup margin gained 0.903 ns. |
| Balanced reduction | [D03 GEMV](data/pairs/fixed-d03-reduction.json) | -5.025 → -0.055 | Gained 4.970 ns and still missed timing. |
| Arithmetic retiming | [D05 dot product](data/pairs/fixed-d05-retiming.json) | -3.951 → +0.073 | Closed timing. |
| Write-control cofactoring | [LSTM512](data/pairs/fixed-lstm512-cofactor.json) | -2.628 → -2.019 | Gained 0.609 ns and still missed timing. |
| Local write-command stage | [Same LSTM512 parent](data/pairs/fixed-lstm512-command.json) | -2.628 → -2.130 | Gained 0.498 ns and still missed timing. |

C02, C04 and C05 are upfront generation comparisons. H06 forks a shared baseline. The fixed-source rows have their own investigator/native-remeasurement provenance, recorded in the linked pair. The two LSTM512 edits share one parent. They count as two interventions on one design. C03 supplies a synthesis failure rather than a measured timing loss. [Comparison records](data/pairs)

## Further timing-rule candidates from the original 30

The [serial-reduction family report](reports/serial-reduction-family-20261209/README.md) now screens every original trajectory: six confirmed report/source matches, eleven report negatives and thirteen without a legal routed baseline. It maps the six old/new implementations, timing gains, resource costs and missing evidence. The [new cheap report screen](rules/serial-dsp-reduction/inspector.py) is retrospective and has no guided physical replay yet. The [accumulator inspector process](reports/accumulator-inspector-process-20261209.md) describes how source diagnosis, generation, independent review and physical evidence have been iterated.

The following families are supported by the ordinary flow's first optimization round. Dedicated inspector-versus-control replays remain open. The frequency and thresholds were identified retrospectively. [Per-design explanation and measured paths](reports/archive-20261207/failure-analysis.md)

| Candidate trigger → transformation | Designs with an observed gain | Failure, residual issue or missing comparison |
|---|---|---|
| 8–64 DSP arithmetic stages on a failing path → staged balanced reduction | Batch 2 GRU −6.652 → −1.611; beamforming −11.311 → −2.390; two-tower −11.098 → −2.731; toy D02 −8.877 → +0.627; D05 −43.624 → +0.130 | Three measured matrix cases still miss. D03 has baseline −5.073 and no round-one implementation. All gains came through ordinary optimization. |
| Route-dominated controller-to-enable paths → local accepted-command/control staging | Batch 1 attention −0.986 → −0.505; LSTM −2.374 → −1.638; beamforming −1.425 → −0.814 | All three still miss. Four passing toy baselines also had enable endpoints, so endpoint type alone is too broad a trigger. |
| Indexed result readout → local or staged selection | Batch 1 QKV −0.523 → −0.490; batch 2 LSTM −1.096 → −0.835 | QKV retained the accumulator-to-result bottleneck and gained only 0.033 ns. LSTM moved to a memory-to-DSP bottleneck. |
| Operand memory plus multiplication in one path → operand staging | Batch 1 two-tower −0.553 → −0.188 | Still misses; its remaining path is largely memory-to-DSP wiring. |
| Truncated count makes a legal load/read unreachable → full-width count comparison | Earlier batch 1 QKV, stereo and beamforming attempts had zero DSPs, then retained their intended compute after native repair | No dedicated pre-synthesis detector replay or measured efficiency comparison. Stereo also had an earlier multiple-driver warning. |

## Flow repairs and contract rules

The [novel-cohort stop classification and metadata recovery](reports/novel-metadata-recovery-20261210/README.md) adds two narrow draft-only exceptions: a missing serialization `index_order`, and the exact validator-requested locator on an existing lifecycle extension. The same saved GPT-5.3 corrections change from 9/9 patch rejections to 9/9 fully validated contracts in a zero-model replay; 59 regression tests pass. **All nine child reruns now have complete four-tuples**, with 18 legal routes. Four designs pass timing at both rounds; five miss. Ordinary round-one optimization improves WNS in six cases and regresses in three. Full functional verification was not run. The decoder's broader lifecycle/illegal-input proposal remains held for manual analysis. These results establish recovery past the prior front-end stops, not timing closure caused by a datapath optimization.

The [December 12 optimizer-regression audit](reports/optimizer-regression-audit-20261212/README.md) traces the three regressions to their actual plans, RTL and routed paths. The accumulator inspector returned NO_TRIGGER in all three; these are ordinary PPA-optimizer attempts. Compaction's unregistered hierarchy doubled LUT use, image-window arithmetic improved but routing worsened, and RLE retained the deep ready dependence. A separate native diagnostic finds legal-input errors in both RLE versions, so its physical tuple cannot establish improvement of a correct encoder.

The [full latest-batch review](reports/novel-batch-review-20261212/README.md) covers all twelve designs and eleven ordinary optimization rounds, including trellis and CSR. It additionally proves a histogram read-bound truncation bug from source and constant-output Vivado warnings: both histogram versions pass timing after their counter datapath is eliminated. Histogram and RLE must be excluded from claims about optimizing correct IP. Four other distinct prompts pass timing with full functional verification still NOT_RUN; six miss timing and the decoder remains held before RTL.

These outcomes concern successful admission to later flow stages. The latest experiment ran architecture and review only. [Development phases and call totals](reports/front-end-recovery-20261207/README.md)

| Implemented change | Designs it addresses | Direct evidence | Remaining scope |
|---|---|---|---|
| Parse port declarations at the correct delimiter depth | Batch 2 QKV and attention | All seven modules in the two saved final RTL responses match their original port-name sets. Both fresh prompts subsequently obtained approved contracts. | Fresh RTL and physical results remain unmeasured in the front-end replay. |
| Permit reviewer-identified extra signal/top-port deletion before approval | H02, H03 | Exact archived patches restore 17 names to the intended 11. Both fresh prompts reached approval and the native RTL handoff. | The fresh runs also needed tag-channel or reset-wording corrections. |
| Derive explicit index domains from count parameters | Batch 2 gated FFN; also exercised by fresh attention | Regression covers counts 2/32/64/96 and singleton/reconfigured domains. Both final contracts reached the RTL handoff. | FFN needed a second development phase; attention needed three. The last default-build wording clarification followed the live approvals. |
| Admit missing referenced draft parameters; allow multiple ordered scalar appends; ignore unused deletion values | Missing memory parameters in FFN; status-object dependencies in attention; archived deletion patches | Regressions and retained development traces identify each blockage. Final handoff approval was obtained. | Gains were assessed for the combined evolving flow, without isolated per-change cost attribution. |
| Classify explicit illegal routes and send them through bounded repair | Seven archived baseline route failures; labeled FFN debugging run | Six saved states dispatch to debugger; stereo had already exhausted its cap. Actual FFN debugging performed three new attempts. | Debug-only FFN failed all three routes: 45,074 → 26,031 → 185,728 conflicts after the original 134,054. A later separate inspector replay recovered. |
| Hybrid contract-review convergence | Batch 1 hybrid | Six historical reviews found distinct interface and mapping gaps. | Deferred for further analysis. No architecture-only recovery trial was performed for this case. |

## Historical R67 recipes

The [18 historical rule cards](rules/historical-catalogue) describe one R67 evolution lineage. Each card records its original success metric and limitations. Cross-design transfer coverage is given by the comparison tables above.

| Stage and recipe | Original evidence / limitation |
|---|---|
| [R2 to R4: separate wide payload loading from global control and stage statistics](rules/historical-catalogue/01_r2_to_r4.md) | measured placed-timing improvement under the same R2 floorplan. This is a three-part change, not an isolated measurement of one rewrite. |
| [R16 to R17: reduce P×V width and replay feature passes](rules/historical-catalogue/02_r16_to_r17.md) | measured synthesis-area reduction and easier physical capacity. The placed WNS improvement was small. This is an architecture transformation, not a local enable-removal pass. |
| [R17 to R18: remove alpha payload enables and preserve local validity](rules/historical-catalogue/03_r17_to_r18.md) | measured placed-timing improvement. Two related actions were combined: relaxing temporary output-register loading and preserving separate validity pipelines. |
| [R18 to R19: separate reset from temporary payload loading](rules/historical-catalogue/04_r18_to_r19.md) | targeted control-path removal and improved placed WNS, with a worse total failing-endpoint count. |
| [R25 to R27: source P×V result tokens from each local engine group](rules/historical-catalogue/05_r25_to_r27.md) | measured placed-timing and failing-endpoint improvement without intended result latency or arithmetic changes. |
| [R27 to R28: give each softmax group its own write-bank sequence](rules/historical-catalogue/06_r27_to_r28.md) | measured placed-timing, endpoint, and inter-region-link improvement. |
| [R28 to R31: local alpha-read traversal and staged reset distribution](rules/historical-catalogue/07_r28_to_r31.md) | measured placed-timing improvement for two combined control changes. The reset transformation changes internal reset arrival time and needs a launch-order contract. |
| [R31 to R33: fold packed-product correction into the accumulator addition](rules/historical-catalogue/08_r31_to_r33.md) | measured synthesis-resource reduction. Isolated placed timing regressed; this is not a standalone timing win. |
| [R31 to R34: compose local control, per-engine tokens, and carry correction](rules/historical-catalogue/09_r31_to_r34.md) | measured combined placed-timing and endpoint improvement. The independent arithmetic child R33 placed worse; the combined result is not attributable to that component alone. |
| [R34 to R42: compose memory prefetch, bank-read splitting, request staging, and local reset](rules/historical-catalogue/10_r34_to_r42.md) | measured placed WNS improvement across a multi-change lineage. Each component has a separate trigger and proof obligation; the aggregate timing result cannot isolate them. |
| [R42 to R43: queue Q-memory arrivals independently of consumer readiness](rules/historical-catalogue/11_r42_to_r43.md) | observed removal of the broad Q payload-enable family and a small placed WNS improvement. Total setup failures increased. |
| [R43 to R44: apply arrival-driven FIFOs to K and V panel outputs](rules/historical-catalogue/12_r43_to_r44.md) | large reduction in placed failing endpoints and removal of wide K/V enable paths. Worst placed slack became slightly worse. |
| [R45 to R46: reconstruct feature-quarter and bank tags beside each value group](rules/historical-catalogue/13_r45_to_r46.md) | measured placed WNS improvement with source-local progress metadata. R45's preceding reset change alone had regressed placed WNS. |
| [R46 to R47: deliver a stable sample-count command before its first use](rules/historical-catalogue/14_r46_to_r47.md) | measured placed WNS and endpoint improvement. This is configuration retiming with a first-use deadline, not arbitrary latency insertion into a data stream. |
| [R47 to R48: preserve a physical final data-register bank for every engine](rules/historical-catalogue/15_r47_to_r48.md) | measured placed WNS improvement, distinct-register/site proof, and disappearance of the targeted negative distribution family. Complete congestion relief was not demonstrated. |
| [R48 to R57: combine bank-local P-read keys with registered tile credit](rules/historical-catalogue/16_r48_to_r57.md) | measured improvement between two completed routes. The combined result does not establish that the credit component is independently beneficial. |
| [R63 to R64: send stall events instead of distributed running totals](rules/historical-catalogue/17_r63_to_r64.md) | verified structural communication-width reduction with exact tested final telemetry. No isolated completed R64 timing improvement is established by the listed evidence. |
| [R65fix to R67: source each score token from its own QK row stripe](rules/historical-catalogue/18_r65fix_to_r67.md) | measured improvement between completed legal full-shell routes. The final result still fails the requested 325-MHz setup constraint. |
