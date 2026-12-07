# From RTL prompts to measured optimization rules

A 3–6 week working plan for three collaborators

## Build the shared prompt pool

Start with P distinct hardware design prompts in Git. For each, keep the four-tuple **(RTL0, PPA0, RTL1, PPA1)** from the first implementation and one optimization round. RTL is the register-transfer-level source. PPA records power, performance and area measurements available from implementation.

```mermaid
flowchart LR
    P["Git prompt pool"] --> T["One-round RTL/PPA trajectories"]
    T --> F["Failure families"]
    F --> R["Python rules + generator hints"]
    R --> V["Matched replays"]
```

### What belongs in a prompt

Give each prompt a stable ID, owner, workload motivation, observable inputs and outputs, arithmetic and ordering rules, target FPGA and clock, and a credible throughput or resource target. Specify design constraints that matter to the application. Leave room for GPT-5.3 to choose the architecture.

| Candidate prompt family | Example of an observable requirement |
| --- | --- |
| Tracking covariance | Compute two independent signed matrix products and stream each result in row-major order. State matrix dimensions, precision and the required panel rate. |
| Multichannel filter bank | Filter interleaved channels with independent coefficients. Specify sample rate, coefficient update behavior and how output stalls are handled. |
| Embedding-bag reduction | Accumulate variable-length lists of vectors from memory. Specify segmentation, output ordering and sustainable input bandwidth. |

Review the registry before adding an ID. A renamed prompt or a size-only variant belongs to its existing family. Reserve some prompt families for testing after rules are frozen. Log passing designs, failed designs and interrupted runs from the start.

**What the team will deliver.** A versioned prompt corpus, one-round trajectories, a reviewed library of deterministic failure detectors and a table of matched results. Aim for roughly 30 distinct designs that fail routing or timing without added guidance and show a measured benefit with it, if the pool yields them. Report the total attempted and every outcome.

## Collect one trajectory per prompt

Use GPT-5.3 for every model call and record the exact model identifier. The architecture agent and RTL generator produce the design. A cheap Python inspector runs before synthesis and asks the RTL generator for a targeted rewrite only when a known rule fires.

```mermaid
flowchart LR
    S["Prompt → architecture → draft RTL"] --> A["Inspector + short check"]
    A --> B["Implement RTL0 → PPA0 or failure"]
    B --> C["One evidence-led optimization"]
    C --> E["Inspector + short check"]
    E --> F["Implement RTL1 → PPA1 or failure"]
```

Pin the flow commit, detector version and switches for the collection batch. Save the raw generated RTL before inspection. RTL0 is the exact source submitted for the first scored implementation. RTL1 is the exact source submitted after one ordinary optimization decision. Record every intervening patch, recovery call, retry and tool attempt. A routing failure at attempt 0 must reach the optimization step with the Vivado diagnostics.

### What counts in the four slots

| Observed outcome | Trajectory record |
| --- | --- |
| Both versions route | (RTL0, PPA0, RTL1, PPA1). A legal route with negative setup slack still supplies a PPA point and a timing-failure example. |
| Only round one routes | (RTL0, —, RTL1, PPA1). Attach the baseline routing report and the round-one routed reports. |
| Only baseline routes | (RTL0, PPA0, RTL1, —). Keep the regression and its round-one routing diagnostic. |
| Both fail routing | (RTL0, —, RTL1, —). Both implementations were attempted. Keep both designs, both failure reports and the stopping phase. |
| Round one pending or stopped | Mark pending, budget stop, generator error or verification failure explicitly. A missing routed PPA value alone cannot tell these cases apart. |

For each legal route, capture route status, target clock, routed setup WNS (worst negative slack), hold slack, utilization and power if reported. Record the design and constraints hashes, tool version and settings, report paths, active runtime, queue wait, model calls and tokens. Use null with a reason for unavailable measurements.

**Minimal verification.** Run lint/elaboration and a small self-checking workload for arithmetic, order, valid/ready stalls and reset or restart where relevant. Record exactly what ran. Flag any allowed response-latency change and measure its throughput cost. Skip the full verification campaign for this study.

## Turn a repeated failure into a rule

Each collaborator owns a batch of trajectories. Compare RTL0 with RTL1 and record what changed, the implementation stage reached, and which failure persisted, moved or disappeared.

```mermaid
flowchart LR
    A["No routed PPA"] --> C["Failure stage + congestion or tool diagnostic"]
    B["Routed with negative slack"] --> D["Group worst paths into families"]
    C --> E["Match report evidence to RTL"]
    D --> E
    E --> F["Python detector + targeted generator hint"]
```

**Routing or earlier failure.** Identify the first failing phase. For placement or routing, examine the tool log, congestion windows, implicated hierarchy and available placed netlist. Trace the implicated nets or registers to RTL. Classify a tool, contract or queue failure separately when the evidence points there.

**Timing failure.** At the fixed target clock, group the worst setup paths by startpoint, endpoint and shared function. Record the sample size, number of paths per family, worst slack, logic levels and share of delay in wiring. Investigate the leading family and map it to the responsible RTL.

### What the rule author submits

| Field | Required contents |
| --- | --- |
| Trigger | A reproducible Python check, its inputs and cutoff, and the evidence it returns. Use generated RTL before implementation or RTL plus timing reports after implementation. |
| Resolution | The affected module, source location, endpoints and transformation to request from the existing GPT-5.3 RTL generator. State which arithmetic, interfaces and throughput constraints must hold. |
| Tests | One known match, one structurally similar nonmatch, and an independent review of the generated RTL. Verify that the intended structural change occurred before interpreting physical results. |

**Worked example · dual 48×48 GEMM.** The existing inspector found 2,304 accumulators feeding one result selector. The rewrite registered all 36 tile candidates, leaving 1,728 candidate bits at the final choice. On the same XCU280 target, routing conflicts grew from 4 to 98,656. The detector fired correctly and the rewrite made routing worse. A bounded local return tree is a hypothesis for a future test.

## Replay guided and unguided arms

Freeze the new rule before evaluation. Fork each pair from the same saved pre-inspection RTL for a routing rule, or the same RTL and timing report for a timing rule. Use new prompt families for the transfer test.

```mermaid
flowchart LR
    X["Same source and evidence"] --> U["Control: candidate rule off"]
    X --> G["Guided: candidate rule on"]
    U --> S["Same GPT-5.3, checks, tool settings and budget"]
    G --> S
    S --> Q["Compare at the same milestone"]
```

Keep the routing-recovery code, all other detector switches, model settings, target, clock, implementation directives and seeds, ordinary optimization allowance and stopping conditions matched. For a timing rule, issue the hint during the ordinary optimization round. For an upfront routing rule, count the guided rewrite in total calls, tokens and time. Reuse archived measurements only when the source, settings and comparison boundary match.

### Four ways to demonstrate numeric improvement

| Evidence tier | What the table must show |
| --- | --- |
| 1 · Better result | Only the guided arm reaches legal routing, timing closure, or a stated routed WNS or resource target within the matched budget. Report both outcomes and the budget limit. |
| 2 · Faster convergence | Both arms reach the same declared goal. Report implementation attempts and time to first reach it, for example on round 0 versus round 1. |
| 3 · Earlier routing | The upfront patch avoids a failed implementation. Compare initial route status, attempts to first legal route, and end-to-end time including patch overhead. |
| 4 · Lower model cost | At equivalent result quality, report model calls, input and output tokens and cost if available, including all retries. |

Report actual differences even below closure, such as a less-negative routed WNS at the same clock. Separate active time from queue wait and record latency or throughput tradeoffs. For failed routes, compare congestion or conflicting-net counts only at comparable tool phases. A numeric proxy supports a narrower claim than legal routing.

**When to merge.** Check known positives, held-out matches and nonmatches. Record missed cases, false triggers, unnecessary rewrites and regressions. Merge when the paired evidence shows a benefit and checks on nonmatching designs show no regression. A second collaborator reviews the diff and evidence. List all evaluated designs and their outcomes.

## Schedule, ownership and final handoff

Three weeks can deliver a pilot with real paired measurements. Use weeks four through six to broaden the prompt pool, test transfer and check promising results on more designs.

| When | Team activity | Deliverable |
| --- | --- | --- |
| Week 1 | Pin recovery and the inspector on Manvi’s study branch. Register prompts, reserve holdouts, and pilot a batch to measure tool hours and token cost. | Replayable flow revision, prompt IDs and first tuples. |
| Week 2 | Split the prompt pool across three owners. Run discovery batches, classify failures and claim families before coding. Begin cheap detectors for recurring failures. | Trajectory index, family claims, initial rules and controls. |
| Week 3 | Freeze pilot rules, compare both arms and review physical outcomes, overhead and false triggers. Publish the three-week result even if a rule regresses. | Pilot scorecard and reviewed rule pull requests. |
| Weeks 4–5 | Run held-out prompts. Keep regressions and nonmatches. Repeat marginal or seed-sensitive results as capacity permits. | Transfer evidence and measured coverage. |
| Week 6 | Review ambiguous cases, reconcile the denominator, and merge rules supported by paired evidence. | Versioned library, all-design results table and reproducible artifact index. |

**Coordination.** Each of the three collaborators owns prompts and diagnoses. One rotating maintainer pins the common environment, tracks queue and API spend, and reconciles results. Claim a failure family in Git with owner, design IDs and evidence links. Announce each claimed batch in Teams. A second person reviews the rule PR. At kickoff, verify that the study branch contains both the recovery change and the demonstrated inspector.

**Capacity.** P discovery designs require up to 2P scored implementations. A fresh two-arm replay starting before baseline adds up to four per design before retries. Use the pilot’s measured FPGA-tool hours and tokens to size the next batch.

### One row per design, rule and paired comparison

Index by prompt, rule version and starting RTL hash. For each arm show both route outcomes and WNS values, functional checks, throughput, attempts, time, calls and tokens. Add trigger verdict, tier and report links. Give separate totals for distinct designs, repeats, nonmatches, improvements, ties, regressions and incomplete runs.

For the repository starting point, see the [routing-recovery pull request](https://github.com/Severus-Matthew/agentic-npu-rtl/pull/1).
