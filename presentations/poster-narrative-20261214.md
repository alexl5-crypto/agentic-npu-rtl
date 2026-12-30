# From FPGA routing failures to reusable RTL architecture

## Poster copy

**What we asked.** Can physical implementation failures teach an RTL generation agent which architectures to choose? We ran a GPT‑5.3 flow on 42 FPGA design prompts and recorded the generated RTL and Vivado results before and after one optimization round. The dataset spans matrix engines and streaming designs. We retained partial runs so we could see where the flow stopped.

**What we measured.** We collected **28 complete before-and-after trajectories**. In a focused investigation of **seven baseline routing failures**, a low-cost source inspector identified wide accumulator readout and gave the RTL generator a targeted hint. **Three routed on the first guided rewrite. All seven eventually routed** after follow-up repairs, including tighter readout staging and block RAM mapping. Batch‑1 stereo subsequently met setup timing at **250 MHz**, with **+0.022 ns** of slack. Six of the seven still miss setup.

**What we will change.** The repair loop showed which architectural choices matter and where a source-only check can miss physical problems. Our next version will move those choices into the Architect. It will select reusable RTL components for pipelined result collection and synchronous block RAM banking, with explicit latency, reset and backpressure behavior. Cheap source and mapped checks will remain as feedback. On unseen prompts, we will compare this flow with the native flow under equal budgets and measure how many implementation attempts it takes to reach a functionally verified legal route.

**Optional supporting callout.** In a separate upfront-guidance experiment, three prompted designs met setup timing at **500 MHz** where their paired unguided versions missed. In the 96-term score design, setup slack moved from **−66.312 ns to +0.033 ns**. Those trials used bundled architecture hints and give us a reason to test selecting components up front. [Paired guidance evidence](../multigent/experiments/arch_subagent/RULESETS.md#generation-guidance-and-fixed-source-experiments)

## The 42 designs

A complete trajectory has four artifacts from a single recorded lineage. These are the baseline RTL, its routed Vivado PPA report, the round-one RTL, and its routed PPA report. A legal route with negative setup slack still supplies a physical measurement. Each prompt counts once, even when it has several retries.

| Furthest recorded outcome across descendants | Designs | What is available |
|---|---:|---|
| Complete four-tuple | **28** | 25 from the primary campaign records, including front-end recovery descendants, plus 3 completed in separate inspector replays |
| Legal route, incomplete four-tuple | **7** | 3 stopped on the API budget after the baseline report, and 4 have legal routing repair results without a complete baseline-to-round-one pair |
| RTL available, no legal routed PPA | **0** | Each design that reached accepted RTL now has a legal route in at least one descendant |
| Stopped before accepted RTL | **7** | 6 older architecture or port-validation cases and 1 decoder case. Five older cases later reached an architecture-only RTL handoff. |
| **Total** | **42** | **35** have at least one legal route, and **14** lack a complete four-tuple |

| Cohort | Designs | Complete four-tuples | Legal route with incomplete tuple | Stopped before accepted RTL |
|---|---:|---:|---:|---:|
| Original matrix prompts | 20 | 12 | 4 | 4 |
| Original toy prompts | 10 | 5 | 3 | 2 |
| Newer mixed prompts | 12 | 11 | 0 | 1 |

Among the **28 complete tuples**, 23 improved worst setup slack, 4 regressed and 1 was unchanged. **Three went from a setup miss to a pass**, 8 passed setup in both versions, and 17 missed in both. These numbers describe the exact measured implementations. The histogram is a known incorrect design included in the eight persistent timing passes. The RLE case is known incorrect and misses setup in both versions. Across the cohort, full functional verification remains outstanding. The recorded measurements are standalone U280 Vivado results.

The **7/7** routing result uses the original routing-failure subgroup and counts each design’s best documented descendant for legal routing. **3/7** measures the first guided rewrite on the same subgroup. The later FFN, tracking and hybrid builds preserve or reproduce legal routes without adding full four-tuples. The separate 500 MHz upfront-guidance arms are outside the 42-design inventory. Time and attempt savings for the proposed component-based flow are future measurements.

[42-design inventory](../DESIGN_STATUS_20261214.md) · [Seven routing investigations](../multigent/experiments/arch_subagent/reports/patchup-evaluation-20261214/README.md) · [December 14 route checks](../multigent/experiments/arch_subagent/reports/compute-pipelines-40/routing-review-loop-20261214/HOURLY_STATUS.md)
