# Start a collaborator experiment

Use this checkout to write new hardware prompts, collect a baseline and at most one PPA optimization, and investigate repeated failures. The shared branch is [`arch_subagent_comp_pipe_40`](https://github.com/alexl5-crypto/agentic-npu-rtl/tree/arch_subagent_comp_pipe_40). The original prompt collection uses **`gpt-5.3-codex`**.

A trajectory aims to collect **(RTL0, PPA0, RTL1, PPA1)**. A legally routed timing miss supplies a PPA point. Keep failed routes, stopped generations and passing baselines in the results too.

Read the [December 13 project-state snapshot](PROJECT_STATE_20261213.md) for the original counts, implemented rules, integration gaps, parked workers and known correctness failures. It separates the original archive from newer prompts and replay candidates.

## Inspect the 40-design study offline

The [result index](multigent/experiments/arch_subagent/reports/compute-pipelines-40/README.md) links each measured block and control, its RTL, and the timing report. Run the checker from the root of this checkout with Python 3.11 or later. It needs no API calls, vendor tools or external storage.

```bash
python3 multigent/experiments/arch_subagent/reports/compute-pipelines-40/verify_results.py
```

For a new experiment, the [component library](multigent/comp_pipe/README.md) describes the opt-in catalog and the [repair guide](multigent/comp_pipe/REPAIR.md) explains the path-based rules. Historical trial directories contain the exact measured inputs. Use a fresh workspace for new jobs.

## 1. Set up the checkout

Use Python 3.11 or 3.12. Run the commands below in Bash.

```bash
git clone --branch arch_subagent_comp_pipe_40 https://github.com/alexl5-crypto/agentic-npu-rtl.git
cd agentic-npu-rtl
python3 -m venv .venv
source .venv/bin/activate
python -m pip install -r multigent/requirements.txt
cp .env.example .env
```

Edit `.env` with your API key and your organization's endpoint. The runtime loads it automatically. Choose the endpoint's supported API mode. Keep the key local. For this study, set the following in your shell before launching Python.

```bash
export NPU_AGENT_MODEL=gpt-5.3-codex
export NPU_AGENT_REASONING_EFFORT=medium
export NPU_AGENT_VERBOSITY=low
export NPU_AGENT_MAX_OUTPUT_TOKENS=32768
```

For physical runs, use a Linux machine with Verilator, a C++ compiler, `make`, and a working Vivado installation/license. Load that machine's Vivado environment. Check availability with `verilator --version` and `vivado -version`. API calls and Vivado consume shared resources, so use the team's agreed per-batch allowances and record the actual usage.

The branch currently runs **full native functional verification** before implementation. Its short-check study profile and automatic accumulator-inspector hook remain integration work. The commands below run the available graph with one optimization allowance. The [study plan](multigent/experiments/arch_subagent/README.md) describes those remaining milestones.

## 2. Read one existing result

These commands use the checked-in evidence and make no model calls.

```bash
python multigent/experiments/arch_subagent/scripts/check_dataset.py
python multigent/experiments/arch_subagent/scripts/show_run.py b0001-02-attention --extract /tmp/attention-example
```

Start with the [30-design failure analysis](multigent/experiments/arch_subagent/reports/archive-20261207/failure-analysis.md), [all-design scorecard](multigent/experiments/arch_subagent/reports/archive-20261207/README.md), and [recent architecture/review repairs](multigent/experiments/arch_subagent/reports/front-end-recovery-20261207/README.md). The [four-tuple reader](multigent/experiments/arch_subagent/DATASET.md) explains source hashes, missing measurements and retries. Use a fresh extraction destination each time.

## 3. Claim a family and write a prompt

For worked family investigations, read the [accumulator-inspector process](multigent/experiments/arch_subagent/reports/accumulator-inspector-process-20261209.md) and [serial-reduction optimization with all-30 coverage](multigent/experiments/arch_subagent/reports/serial-reduction-family-20261209/README.md). The [hybrid physical follow-up](multigent/experiments/arch_subagent/reports/hybrid-physical-followup-20261209/README.md) is a labeled experimental driver, not the default shared graph.

The [December 10 novel-workload collection](multigent/experiments/arch_subagent/reports/novel-discovery-20261210/README.md) provides twelve new prompts, including ten non-matrix IPs, with a frozen static-only driver and two-submission accounting. Its first failed-implementation repair occupies study round one; that opt-in policy is separate from the default graph described below.

For front-end stops, the [ten-case classification and metadata recovery](multigent/experiments/arch_subagent/reports/novel-metadata-recovery-20261210/README.md) shows which draft repairs are generalizable, exact rejected-patch replay tests, and an example held for semantic analysis instead of an automatic scope expansion.

Use the [ruleset/outcome index](multigent/experiments/arch_subagent/RULESETS.md) to see which guidance has helped, regressed or lacks a measured comparison.

Look through the existing [prompt corpus](multigent/experiments/arch_subagent/prompts/) and [failure families](multigent/experiments/arch_subagent/families/). Choose a computation or interface/scheduling problem with a real application motivation. A new matrix size alone stays in the same family. Useful directions include multichannel filtering, packet checksums, segmented aggregation, queue scheduling or streaming transforms. Aim for differences in communication, state or access pattern, alongside arithmetic.

You can use the following request to draft candidates in a chat:

> Read the existing prompt corpus and propose five distinct, realistic FPGA IP workloads. For each, give the application motivation, exact computation, runtime inputs and outputs, widths, arithmetic, ordering, reset/stall rules, sustained throughput, state/storage needs, target FPGA and clock. Identify overlap with existing families. Leave microarchitecture choices to the RTL flow unless the application requires them. Make targets plausible and challenging. Preserve candidates that pass on the first attempt.

Review the candidates before launching. In each selected prompt, state:

- The exact computation, signedness, accumulation width and overflow/rounding rule.
- Exact public ports or a clearly specified interface. For atomic transactions, state that operands and tags share one ready/valid handshake.
- Dimensions, observable outputs, ordering, stalls, reset/restart and throughput requirements.
- Target device, clock, resource ceilings if applicable, and standalone OOC versus shell-integrated scope.
- Fixed build parameters and any genuinely supported alternatives. For 32 elements, indexes satisfy `0 <= index < 32`.

Before starting a failure-family batch, post its family ID, designs and owner in Teams and check for overlap with the other collaborators. Record the same assignment in Git.

Create a work branch and a new collection namespace. The December 7 importer/validator is pinned to its archived inventory. Put fresh pilot records under the new namespace below.

```bash
export COLLABORATOR=yourname
export COLLECTION=pilot-20261208
export DESIGN_ID="${COLLABORATOR}-001-your-workload"
export STUDY="$PWD/multigent/experiments/arch_subagent"
export PROMPT_DIR="$STUDY/prompts/$COLLECTION/$DESIGN_ID"
git switch -c "collaborators/${COLLABORATOR}-${COLLECTION}"
mkdir -p "$PROMPT_DIR"
```

Write the complete prompt to `$PROMPT_DIR/request.md`. Then register its ownership and content hash, filling in the family and target to match your prompt.

```bash
python - <<'PY'
import hashlib, json, os
from pathlib import Path
folder = Path(os.environ['PROMPT_DIR'])
record = {
    'design_id': os.environ['DESIGN_ID'],
    'family': 'replace-with-family-id',
    'owner': os.environ['COLLABORATOR'],
    'split': 'discovery',
    'source': 'collaborator',
    'request_sha256': hashlib.sha256((folder / 'request.md').read_bytes()).hexdigest(),
    'contract': {'part': 'xcu280-fsvh2892-2L-e', 'clock_mhz': 250}
}
(folder / 'spec.json').write_text(json.dumps(record, indent=2) + '\n')
PY
```

Record the prompt paths, hashes, owners, family splits and chosen run settings in `cohorts/pilot-20261208.json` under the study directory. Reserve separate families for later transfer tests. Commit prompts before generation so every result has a fixed input revision.

## 4. Launch one native trajectory

The following example targets **U280 at 250 MHz**, with a top-level clock named `clk`. Match the JSON configuration and prompt if you choose another target or clock. A full board implementation also needs its shell and memory interfaces specified.

Keep generated output outside the Git checkout. Give each invocation a distinct run ID and workspace. `NPU_WORKSPACE_ROOT` must be set before Python imports the flow.

```bash
export RUNS_ROOT="$HOME/ppa-runs/$COLLECTION"
export RUN_ID="${DESIGN_ID}-$(date -u +%Y%m%dT%H%M%SZ)"
export NPU_WORKSPACE_ROOT="$RUNS_ROOT/$RUN_ID"
mkdir -p "$NPU_WORKSPACE_ROOT"
cat > "$NPU_WORKSPACE_ROOT/vivado-config.json" <<'JSON'
{
  "part": "xcu280-fsvh2892-2L-e",
  "clock_port": "clk",
  "period_ns": 4.0
}
JSON
git rev-parse HEAD > "$NPU_WORKSPACE_ROOT/flow-commit.txt"
cp "$PROMPT_DIR/request.md" "$NPU_WORKSPACE_ROOT/request.md"
set -o pipefail
python -m multigent.orchestration.graph \
  --model gpt-5.3-codex \
  --request "$(cat "$NPU_WORKSPACE_ROOT/request.md")" \
  --run-id "$RUN_ID" \
  --vivado-config "$NPU_WORKSPACE_ROOT/vivado-config.json" \
  --vivado-timeout 21600 \
  --max-ppa-iterations 1 \
  --ppa-objective critical_path_delay_ns \
  --max-synthesis-repair-iterations 3 \
  2>&1 | tee "$NPU_WORKSPACE_ROOT/console.log"
```

The six-hour Vivado timeout is an example per-attempt limit. Pin it and the other budgets for the collection. The graph may spend several architecture, verification or implementation repairs before reaching PPA. One PPA iteration means at most one ordinary optimization proposal; the optimizer can return `STOP`, and earlier failures can prevent that proposal.

The standard Vivado adapter executes locally. On a shared implementation machine, schedule these runs through the team's resource allocation. The example uses the default OOC constraints derived by the adapter. If your prompt needs I/O delays, uncertainty or additional clocks, supply a matching XDC through the config's `xdc` field and keep it fixed across both rounds.

An illegal baseline route enters a bounded debugger/RTL-repair path. Those repairs remain native baseline attempts. The planned study convention that assigns the first such repair to the second tuple slot pair still needs integration. Preserve the native round and attempt history so the data owner can label that case accurately. [Executable routing and PPA gates](multigent/orchestration/ppa_node.py)

To resume an interrupted run, keep the same workspace and model and supply its saved state:

```bash
python -m multigent.orchestration.graph \
  --resume-state "$NPU_WORKSPACE_ROOT/state/latest.json" \
  --max-ppa-iterations 1
```

A run's final JSON and stage history establish its outcome. Check those even when the shell command returns successfully.

## 5. Collect the evidence

Read `$NPU_WORKSPACE_ROOT/reports/final.json` and `reports/final.md`. Keep the complete native workspace in the artifact store. Important files include:

| Evidence | Where to find it |
|---|---|
| Original request and flow revision | `request.md`, `flow-commit.txt` |
| Architecture and interface | `architecture/` |
| Verification scope and outcomes | `verification/`, final report |
| Every submitted RTL version and source hashes | `synthesis/<attempt>/rtl/`, `manifest.json` |
| Physical status and metrics | Each attempt's `result.json`, `timing.tsv`, `route_status.rpt` |
| Timing, area and estimated power | `critical_paths.rpt`, `timing_summary.rpt`, `utilization.rpt`, `power.rpt` |
| Failed-route diagnostics | `repair-evidence.json`, placed reports and `vivado.log`, as available |
| Ordinary optimization and lineage | `optimization/plan-p0.json`, `state/latest.json` history |
| Model calls and tokens | `logs/agent_traces/` |

Select the baseline attempt cited by the optimizer's evidence manifest and the implementation following that plan. Native directory tags contain `p0` and `p1`; repairs can produce several attempts at the same round. The mutable top-level `rtl/` directory contains the latest working source. Use each implemented bundle to identify which source produced a measurement.

Create a compact record at `data/pilot-20261208/<run-id>/summary.json` and a collection table at `reports/pilot-20261208/README.md`. Each row should give the design, owner, run ID, flow/prompt/constraints hashes, model and verification scope, all four slot references, native status, route flags, WNS/hold slack, utilization, estimated power when available, attempts, calls/tokens and artifact locator. Hash the referenced files or evidence bundle. Give the shared collection path or storage locator so a colleague can retrieve it from another machine.

| Result | Four slots and explanation |
|---|---|
| Two legal routes | `(RTL0, PPA0, RTL1, PPA1)`, including negative slack values |
| Route failure | Null PPA for that attempt, plus explicit route status and diagnostics |
| Optimizer stops | Baseline retained; round one absent with `STOP` recorded |
| Contract/generation/verification stop | Record the exact stage and error; preserve any candidate source |
| Interrupted or queued | Mark the pending attempt and last completed stage |

Count a PPA point from accepted native results and legally routed reports. Keep estimated sizing separate from measured implementation. Retain every attempt and regression. Fresh collection records use their own namespace; the archive-specific `scorecard.py` and importer currently regenerate the December 7 release. Follow its [record schemas](multigent/experiments/arch_subagent/schemas/) when preparing a new release for the shared data tools.

## 6. Share and investigate

Push the prompt/spec, ownership/cohort entry, compact results and evidence references on your collaborator branch, then open a PR to `arch_subagent_comp_pipe_40`. If your account has read access, use your own fork for the PR. Review `git diff --cached` before committing. Keep credentials, raw API transport payloads, checkpoints and simulator build trees in their intended local/artifact storage.

For a repeated failure, claim its family in Git and announce the claim in Teams. Trace report endpoints or routing conflicts to RTL, write a deterministic trigger, and give the existing generator a targeted hint. Test a known match and a similar nonmatch. Preserve the same source, target, constraints and budgets when comparing guided and control arms. Numeric gains can be better routing/slack, fewer implementation attempts, less elapsed time or fewer model tokens at equivalent quality. [Detailed workflow and comparison tiers](multigent/experiments/arch_subagent/STUDY_WORKFLOW.md)

For your first contribution, submit one novel prompt family and one fully recorded trajectory or explicit stop. The earlier [batch 1 hybrid](multigent/experiments/arch_subagent/reports/archive-20261207/stop-recovery.md#batch-1-hybrid--six-reviews-expose-different-gaps-before-approval) remains flagged for deeper architecture/review analysis.
