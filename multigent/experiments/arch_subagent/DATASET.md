# December 7 seed release

The [ruleset/outcome index](RULESETS.md) maps each evaluated rule or guidance bundle to its per-design results and open validation.

Start with the [all-design scorecard](reports/archive-20261207/README.md), the [numerical attempt table](reports/archive-20261207/attempts.csv), or the [guided/control comparison table](reports/archive-20261207/pairs.csv). The [cohort](cohorts/archive-20261207.json) indexes the prompt text hashes, run IDs and pair IDs. Everything in the release is historical development data. Hold-outs and collaborator assignments are open for the new study.

The [failure analysis of all 30 original trajectories](reports/archive-20261207/failure-analysis.md) traces each baseline and available round-one result to its reported bottleneck. It includes a [searchable table of the 380 sampled setup paths](reports/archive-20261207/setup-paths.csv).

| Population | What was imported |
|---|---|
| Original discovery | 20 GEMM campaign trajectories across two related batches and 10 toy trajectories. Nine GEMM and five toy records have all four source-bound data points. The remaining attempts and stops are included. |
| Inspector experiments | Seven replays with frozen starting RTL, inspection outcomes, generator candidates, manual review receipts when available and physical evidence. Three have both measured rounds. One separate debugging trajectory exercises routing recovery. |
| Earlier temporary selector test | Four arm records from two paired experiments and two generation stops. The native pair records did not establish identical source evidence. |
| Other measured comparisons | Both measured arms for C02, C03, C04, C05 and H06, including failed C03 implementations. Five additional before/after comparisons reference nine standalone measurements. The two LSTM comparisons share a baseline. |
| U55C | One original full-shell routing failure with source, packaged kernels, placement, route report, first-result-register timing sample and simulation evidence. The Test0 and Test1 directory copies refer to this same run. |
| Rule material | The [18 historical rule cards](rules/historical-catalogue/), the [frozen zero-call inspector and fixtures](rules/accumulator-readout/), a separately labeled follow-up detector and [its offline replay](rules/accumulator-readout/followup/replay.json). |

## Front-end recovery experiment

The [December 7 front-end recovery report](reports/front-end-recovery-20261207/README.md) records architecture/review-only replays of the five corrected preimplementation cases. It includes the saved-source port-check results, development failures, follow-up repair phases and the final RTL handoff checks.

## Open a four-tuple after cloning

Run the following from the repository root. Python 3 and the checkout are sufficient. The validator recomputes evidence hashes, checks the two route flags, binds each PPA point to its implemented RTL, verifies native optimizer lineage, and exercises the inspector fixtures.

```bash
cd multigent/experiments/arch_subagent
python3 scripts/check_dataset.py
python3 scripts/show_run.py b0001-02-attention --extract unpacked/attention
python3 scripts/show_run.py b0001-05-tracking --extract unpacked/tracking
python3 scripts/show_run.py b0001-10-hybrid
```

The attention example has both rounds. Look under the two scored attempt names printed by the reader for `rtl/`, `timing.tsv`, `critical_paths.rpt`, native configuration and reports. The tracking baseline has a failed route and four nets in conflict. The hybrid example stopped at contract review before any implementation. The reader uses a new destination on extraction. For optional JSON Schema validation, install `jsonschema` in your environment and run `python3 scripts/check_dataset.py --schema`.

## How to interpret the records

- **Attempts and rounds.** Every discovered implementation bundle with a native manifest is indexed, including interrupted submissions with `NO_RESULT`. The round-zero selection uses the manifest cited by the optimizer when available. Otherwise the last finished implementation of that round is selected, falling back to a prepared attempt only if none finished. Check `first_submitted_attempt` and the full attempt list when studying upfront patch effectiveness. A queued or prepared attempt is evidence of submission, never a routed point. A replay that recovered during a baseline retry can still have a missing round one.
- **Missing PPA.** Null means a legal routed result was unavailable. Use the recorded native status, router flags, route counts, diagnostic excerpts, workflow status and stop detail to distinguish illegal routing, tool errors and a stop before submission. Keep negative routed WNS. Illegal-route timing estimates in raw reports are diagnostic only.
- **Lineage.** The complete-native-tuple flag requires two legally routed results with changed RTL, matching physical configuration and a round-zero optimizer plan bound to the source manifest. A controlled arm, fixed remeasurement, or copied workspace does not create a new native optimization trajectory. The historical guidance table compares the recorded arm outputs. The inspector table compares the original matching input implementation to the first patched physical attempt.
- **Verification and cost.** Most native data is static-only with functional simulation marked `NOT_RUN`. Fixed-benchmark and U55C simulation scopes are recorded independently. Available API accounting comes from a run-specific ledger query. Missing accounting is unknown. Original archived source paths in tool reports describe the producing machine. Use the ZIP member names and per-file hashes to resolve the portable copy.

## Contents and regeneration

Each record in [data/trajectories](data/trajectories/) points to a ZIP in [data/evidence](data/evidence/). ZIPs contain real user RTL, selected architecture specifications, optimizer plans, source manifests, constraints and reports, as available. Each ZIP includes a member index with SHA-256 and byte size. Full Vivado checkpoints, build trees, raw API payloads and credentials are outside the Git dataset. The run’s `archive_key` and [source registry](data/sources.json) locate additional lab artifacts for people with storage access. Original numbered rule cards retain their historical local evidence links.

Regenerate the tables with `python3 scripts/scorecard.py`. To rebuild the archive import in a separate checkout with the original storage mounted, run the following, substituting the two parent directories on your machine. Re-importing after a source run advances may produce a different snapshot.

```bash
python3 scripts/import_archive.py --archive-root /path/to/archive-parent --documents-root /path/to/documents-parent
python3 scripts/scorecard.py
python3 scripts/check_dataset.py
```

For a new family, start a separate cohort release. Register the prompt and contract, assign a collaborator, and reserve held-out families before tuning the rule. The [setup plan](README.md) covers the production graph work and the short-check experiment profile.
