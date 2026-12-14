# Setting up the RTL subagent study

Three collaborators will start with a shared pool of design prompts, run each through one round of physical optimization, then replay selected failures with a targeted rule enabled or disabled. At the first milestone, a collaborator on a second machine should be able to check out this branch, resolve an archived trajectory, and reconstruct its four slots without calling a model or running Vivado. The pilot then tests the same path on fresh designs. [Study workflow, diagrams and scoring tiers](STUDY_WORKFLOW.md)

The [December 13 full-project snapshot](../../../PROJECT_STATE_20261213.md) summarizes current datasets, physical outcomes, rules, integration work, known incorrect designs, budgets and parked processes. The dated release reports below preserve their original measurement scopes.

## Seed release

The [December 10 discovery cohort](reports/novel-discovery-20261210/README.md) launches twelve fresh prompts, ten outside GEMM/GEMV. It uses a frozen opt-in static-only study runtime with the source inspector and an explicit two-submission budget; the first implementation-failure repair occupies study round one. This experimental wrapper is separate from the default production graph discussed below.

The [dataset and extraction guide](DATASET.md) and [scorecard](reports/archive-20261207/README.md) are available in this checkout. The release includes the stored four-tuples, partial trajectories, official Vivado reports, compact source bundles and archived rule fixtures.

## What is already here

The shared branch is [arch_subagent_experiments on the experiment fork](https://github.com/alexl5-crypto/agentic-npu-rtl/tree/arch_subagent_experiments). Its starting commit, `e49fb37`, contains the routing-recovery fix submitted to Manvi’s upstream. Vivado can classify an explicitly illegal route, save diagnostics against the implemented RTL, and send the case to the debugger. The ordinary PPA optimizer accepts legally routed results; routing repair has a separate counter. The default graph also requires a fresh full functional regression before Vivado. A one-round study profile with a short functional check and the accumulator inspector still needs integration on this branch. [Recovery design](../../docs/routing_failure_recovery.md) · [Vivado and optimization gates](../../orchestration/ppa_node.py) · [Recovery tests](../../tests/test_routing_repair.py)

## Directory layout

The December 7 release populates the study data paths below. The production graph changes and fresh prompt cohorts are later milestones. Paths under `multigent/experiments/arch_subagent/` are relative to this directory.

```text
multigent/experiments/arch_subagent/
  README.md                         setup, ownership and acceptance criteria
  STUDY_WORKFLOW.md                 experiment design and scoring
  prompts/<design-id>/              request.md, spec.json, short self-check or reference
  cohorts/<release>.json            exact prompt revisions, family split, owner, settings
  schemas/                          contracts for study records and artifact references
  data/sources.json                 source collections and portable storage locators
  data/trajectories/<run-id>.json    one compact manifest per discovery or replay arm
  data/pairs/<pair-id>.json          comparison boundary, arm IDs, candidate rule, budget
  families/<family-id>.md           claim, evidence, hypothesis, owner, reviewer
  rules/<rule-id>/                  trigger spec, hint, positive and negative fixtures
  reports/<release>/                generated all-design CSV and Markdown scorecard
  scripts/                          archive import, manifest check and scorecard export

multigent/agents/                   shared Python detector and RTL-generator integration
multigent/orchestration/            opt-in study hook and round accounting
multigent/tests/                    graph, detector and evidence-integrity regressions

<shared-artifact-root>/<collection>/<run-id>/
  <native attempt bundles>          exact RTL, constraints, reports, logs and checkpoints
```

**Git holds the prompt corpus, small fixtures, code, immutable release manifests and reviewable results.** The shared artifact store holds the full attempt bundles. Give every artifact a collection ID, relative key, byte count and SHA-256. Let each collaborator map a collection to their mount or storage URL through local configuration. Preserve existing native bundle paths when indexing archives. Record hashes of the sources actually handed to Vivado and of any packaged kernel used by a shell link. A copied workspace or a mutable `rtl/` directory is insufficient evidence of which RTL produced a report. Use the native report parser and synthesis schema as the authority for PPA fields. Give simultaneous jobs distinct run IDs, write a final manifest only after hashing its finished attempt, and retain interrupted attempts for resume. Keep credentials and raw API payloads out of the shared Git dataset. [Vivado tool integration](../../tools/vivado.py) · [Synthesis result schema](../../schemas/synthesis_result.schema.json)

## Datasets to register first

| Collection | Source and first import | Use in the study |
|---|---|---|
| Archived design prompts and trajectories | Two ten-design batches in `gemm-trajectories-20261201`. Import the batch `specifications.json` files and each run’s `request.txt`, `trajectory-index.json` when available, and attempt manifests. | Recover prompt lineage and representative routed, timing-failed and pre-PPA examples. Group the two batches by design family before counting distinct designs. |
| Ten toy trajectories | `ppa-guidance-study-20261201/tuple-campaign-20261202`. Join the ten `toy1-*` run directories to the campaign manifest and archived tuple inventory. | Exercise the importer on smaller inputs, partial tuples and exact source/constraint hashes. Preserve their original static-only verification label. |
| Seven patch-up replays | `ppa-guidance-study-20261201/accum-readout-patchup-20261203`. Index original RTL, `patchup/inspection-*.json`, generated candidates, manual reviews and physical reports. | Link these as descendants of the corresponding baseline. Use Batch 1 tracking as an example of correct detection followed by a physical regression. |
| Native U55C dual GEMM | `u55c-tracking-slr-hbm-20261204`, including `build/physical/` and the readout audit. | One historical full-shell failure. The two `twoGEMM48x48Test*` directories initially contain copies of it. Give the original measurement one identity. Cross-device results belong in separate comparisons. |
| Historical rule ideas | `ppa-guidance-study-20261201/catalogue/release-0000` contains 18 historical optimization-stage writeups. | Index them as candidate explanations. Promotion to a tested detector requires an executable trigger, fixtures and replay evidence. |
| Fresh prompt pool | Each contributor proposes distinct application-motivated requests in `prompts/`. Record I/O behavior, precision, ordering, workload, FPGA, target clock, throughput or area constraint, and a minimal check. | Review overlap across contributors. Freeze discovery and held-out families in a cohort release before tuning rules. Track archive reuse, size variants and genuinely new families separately. |

Start the archive import with one routed example (`b0001-02-attention`), one routing failure (`b0001-05-tracking`), and one pre-RTL stop (`b0001-10-hybrid`). Import all attempts with available evidence and retain the remainder as partial records. Count complete tuples and measured wins separately from inventory size. All previously inspected designs belong to development or calibration when evaluating a new rule.

## Records and joining keys

| Record | Fields a collaborator needs |
|---|---|
| Prompt and cohort | Stable `design_id`, family, request/spec hash, hardware contract, author and verification fixture. The release pins prompt revisions, discovery/held-out split, graph commit, model ID, rule switches, tool profile and agreed budget. |
| Trajectory | `run_id`, design and cohort IDs, origin (archived or fresh), arm, parent run or shared starting hash, raw pre-inspection RTL reference, stages reached, minimal-check result and two scored round records. |
| Round and attempts | Round 0 or 1, exact implemented RTL, attempt ID, proposal or repair lineage, constraints and implementation profile, route status, legally routed PPA or null, reason and diagnostic references. Preserve all retries, tool versions, active time, queue time, calls and input/output tokens. Mark unavailable historical accounting as unknown. |
| Pair | `pair_id`, rule and version, failure-family ID, shared starting evidence, control/guided run IDs, pinned model, target, clock, seed/settings, stopping budget and milestone. Record the human trigger verdict separately from the physical result. |

The four slots are **(RTL0, PPA0, RTL1, PPA1)**. Each RTL slot identifies the source actually submitted for its scored implementation. Each PPA slot points to that attempt’s legal route and available numeric metrics. Negative routed setup slack is a valid measurement. A failed route leaves a null PPA slot and a route diagnostic. Track `attempted`, `pending`, `stopped_before_rtl` and other terminal reasons explicitly. Report both the count with two completed implementation attempts and the count with all four data points.

For example, two illegal routes with a genuine round-one edit give **(RTL0, —, RTL1, —)** and two diagnostic bundles. An architecture failure before RTL has four empty slots and a contract-failure reason. If the optimizer declines to propose a change, record `STOP` and leave round one absent. Recovery retries and duplicate source copies must keep their own provenance.

## Implementation order and ownership

| When and proposed lead | Change to land | Acceptance check |
|---|---|---|
| Week 1 · corpus and data owner | Add the first prompt records, cohort manifest, source registry, schemas and read-only archive importer. Reuse the native attempt layout. Add a resolver and scope generated-output ignores to the study workspace. | A second collaborator resolves the three pilot archive IDs from a clean checkout. Re-importing gives the same records. A mismatched source or report hash is surfaced, and a missing artifact remains visible. |
| Week 1 · flow owner | Port the local `accumulator_readout_guard.py`, `patchup_node.py`, generator hint handoff and focused tests. Add an opt-in profile pinned to `gpt-5.3-codex`, lint/elaboration and a small self-check. The normal graph retains full verification. | Offline tests cover match, nonmatch, unchanged pass-through, extra latency when permitted, and a failed short check. Record the actual verification scope and enforce the short-check policy only in the study profile. |
| Weeks 1–2 · flow and data owners | Wire one ordinary optimization opportunity after the first implementation, including an illegal route. Snapshot round 0 before recovery. For that failure, explicitly designate the single diagnostic-driven RTL proposal as the study’s round-one change and retain its native repair classification. Record further retries separately. | Replay a recorded failure through the graph. It retains null PPA0, uses the first route report, binds RTL1 to its own attempt and offers no second ordinary optimization. A routed baseline also gets its one opportunity. |
| Weeks 2–3 · all three, one review lead | Pilot one fresh design per collaborator. Measure throughput, tool hours and API use before expanding. Claim recurring failure families, build Python rules and run matched comparisons. | Each pilot has a trajectory or an explicit stop. The first rule PR includes a confirmed match, a similar nonmatch, human review of the changed RTL, both physical outcomes and a numeric comparison. |
| Weeks 4–6 · rotating maintainer | Freeze rule versions, evaluate held-out families, review regressions, and generate the all-design table from the manifests. | A colleague regenerates the table from the release. It includes both arms, negatives, incomplete runs, false triggers and the denominator of distinct designs. |

For routing failures, the family owner traces the failing phase and congestion back to placed cells and RTL. For timing failures, group the worst paths by endpoints and function, record the number sampled and worst slack, then investigate the dominant family. The rule returns the implicated module, location, evidence and a bounded rewrite hint. Independent review checks that the emitted RTL actually implements the change.

For a pre-synthesis rule, start both arms from the same raw RTL. For a timing rule, start from the same RTL and baseline timing report. Toggle only the candidate rule. Compare improvements at the same objective and budget across physical quality, attempts or time to milestone, avoided first-route failures, and model calls or tokens. Report partial timing gains, latency and throughput costs, and false positives. Treat roughly 30 improved designs as a goal and publish the denominator and regressions even if the team falls short. [Scoring and merge criteria](STUDY_WORKFLOW.md#four-ways-to-demonstrate-numeric-improvement)

## First collaborator handoff

1. The coordinator gives all three collaborators branch or fork/PR access, a resolvable artifact collection, and a shared run profile. Verify the read path from a second machine before scheduling a physical batch.
2. Each contributor opens a small PR with a prompt family, its minimal check and their name as owner. At triage, claim a failure family in Git and post its ID, design IDs and owner in Teams so another person can pick a different family.
3. Assign a reviewer from the other two collaborators. Merge a rule after paired evidence shows a numeric benefit and nonmatches have been checked for unnecessary rewrites or regressions. Keep unsuccessful rules and results identifiable for analysis.
4. Generate the pilot table at week three. Each row joins design, rule and pair IDs to trigger verdict, per-arm round 0/1 route status and WNS, time, attempts, tokens, functional result, performance tradeoff and evidence. Size the remaining batches from measured capacity. Discovery needs up to two scored implementations per design, and a fresh two-arm replay needs up to four before retries.
