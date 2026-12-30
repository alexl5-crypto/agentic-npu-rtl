# Timing repair after component selection

The [December 20 tracking repair](../experiments/arch_subagent/reports/compute-pipelines-40/comp-pipe-20261220/runs/b0002-05-tracking/diagnosis.md) adds a third rule. If the selected direct row or column bit drives at least 4,096 loads and dominates the worst routed setup samples, the supported 48×48 adapter can use a distinct address register for each 4×4 tile. This preserves the edge that samples the old accumulators. The physical retry changed setup slack from −1.316 ns to +0.069 ns.

This isolated copy of the flow includes the prior working tree and uncommitted component library. The upstream checkout remains unchanged. These local runs do not use the external model API.

## Running the two repairs

The command below uses a fresh experiment directory and two existing bundles as parents. The driver checks their simulation receipts, report hashes and target clocks before choosing candidate modules. Each retry needs a distinct revision directory. Run from the root of this copy.

```bash
source=/home/alex/Documents/ppa-guidance-study-20261201/comp-pipe-20261218
output=/home/alex/Documents/ppa-guidance-study-20261201/comp-pipe-repair-20261218
/home/alex/agentic-npu-rtl-team-20261120/.venv/bin/python -m multigent.comp_pipe.repair \
    "$output" "$source/runs/b0001-04-stereo/consumer-local-codex-r03" \
    "$source/runs/n12-08-trellis-acs64/consumer-local-codex-r01" --revision repair-01
```

This invocation is already recorded. To reproduce in a new workspace, copy only the two controls folders into its controls directory and point output at that workspace. The driver refuses to overwrite any existing trial.

## How the process works

1. [Timing rules](timing_rules.py) read setup paths and exclude clock nets from data fanout. A measured worst path must be at least 80% routing and the historical WNS target must still be unmet. For the write-pointer rule, require a tail RAM write address and at least 512 loads. For the array rule, the worst and a majority of sample endpoints must have a busy or diagonal-clear source and a DSP accumulator reset destination. These are experimental heuristics.
2. [The repair driver](repair.py) checks the exact supported source components and parent hashes. It replaces a single adapter binding in a new build and resolves the catalog's transitive dependencies. Only the recognized implementation shapes are supported. Other cases require review. The original frozen inputs remain unchanged.
3. Each variant runs a full-size Verilator test. The same checked sources feed Vivado 2023.2. The implementation recipe, automatic placement and OOC target are inherited. The stereo build checks for exactly 4,480 mapped DSPs after synthesis. The orchestrator permits two concurrent jobs and retains errors and reports per workspace.
4. At completion the driver reimports the hashes and parsed metrics. A win requires strictly higher WNS than the better available no-block reference, nonnegative hold, a clean route, compliance with the resource limits and a passing testbench. The study's review script also compares the corrected stereo control if it passes with a higher score.
5. The copied [architect](../agents/architect.py) and [RTL generator](../agents/rtl_generator.py) also receive the preconditions and binding rules in the native model workflow. The [PPA node](../orchestration/ppa_node.py) maximizes WNS and hold when either is the objective, retains minimization for area and delay, and supplies matched path evidence as an advisory. A change to a frozen component requires a new selection. The native model path was tested with fixtures. The measured jobs used the deterministic local repair entry point.

[Experiment report](../experiments/arch_subagent/reports/compute-pipelines-40/comp-pipe-repair-20261218/README.md) · [Tests](../tests/test_timing_repair.py)
