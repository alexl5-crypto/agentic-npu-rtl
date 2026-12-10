# Next optimization family: serial dot-product reductions

December 9, 2026. This report screens **all 30 original trajectories**, not the later inspector replays or separate C02/C04/C05 experiments. **Six designs have a measured serial-DSP reduction bottleneck.** Five have a measured ordinary round-one rewrite; all five gain setup slack and two meet timing. One stopped on API budget. These are ordinary-flow outcomes, not new inspector-guided wins.

The cohort has 17 legally routed baselines: 13 timing misses and four passes. The other 13 have seven illegal routes and six stops before physical implementation. The latter are **unknown for this routed-timing trigger**, rather than negative examples. The [reproducible coverage table](coverage.csv), [path-level screen](screen.json), [six positive RTL source identities](rtl-confirmation.json), [frozen source/report archive](../archive-20261207/failure-analysis.md) and [source-screening script](../../scripts/screen_serial_reductions.py) identify exact sources, reports and attempts.

## Producer/consumer abstraction and the old mistake

The producers are independent lane products: `p[i] = signed(a[i]) * signed(b[i])`. The consumer wants their sum. For sixteen lanes, it wants `p[0] + ... + p[15]`, not a prescribed serial order of sixteen dependent operations in one cycle.

Several generated modules used a combinational loop like this:

```systemverilog
sum_comb = '0;
for (int i = 0; i < LANES; i++)
    sum_comb = sum_comb + sign_extended_product[i];
// The entire loop is combinational before this register.
always_ff @(posedge clk) sum_pipe[0] <= sum_comb;
```

Hardware executes all loop iterations as a combinational network, rather than executing one software iteration per clock. Every running sum depends on its predecessor. Vivado mapped these examples into long DSP arithmetic cascades. Some modules then delayed the already completed sum through several registers. Those delay registers increase response latency but do not shorten the work before the first register.

```mermaid
flowchart LR
  A[Independent products] --> B[Serial running sum: many dependent additions in one clock]
  B --> C[First sum register]
  C --> D[Several delay registers]
```

A balanced reduction first adds independent pairs, then pairs of pair sums, and so on. Sixteen inputs need four addition levels rather than a fifteen-add dependency chain. Where the latency contract already permits multiple cycles, put registers **between** these levels and move valid/tag alongside the data. Existing trailing delay stages can be repurposed rather than simply adding latency.

```mermaid
flowchart LR
  A[16 independent products] --> B[8 pair sums and registers]
  B --> C[4 sums and registers]
  C --> D[2 sums and registers]
  D --> E[1 final sum and register]
  E --> F[Valid result with aligned tag]
```

This family has two related transformations. **Balance the combinational arithmetic** when the existing register boundaries must remain; or **distribute arithmetic across existing pipeline stages** when the contract permits it. The GRU example below used the first. The other measured cases used registered tree work. Calling all five rewrites “more pipeline stages” would misdescribe the GRU change.

## Formal trigger, permitted transformation and proof obligations

The [report inspector](../../rules/serial-dsp-reduction/inspector.py) makes no model calls. Its initial retrospective trigger is:

1. Require a legally routed baseline with negative setup WNS. A failed route's placed paths are a different evidence level.
2. Require at least eight `DSP_ALU` stages in the worst reported setup path and the same depth threshold on at least half the sampled ranked paths. In these six cases all ten paths qualify.
3. Confirm in RTL that the arithmetic is a reduction of **independent** lane products before a register. Locate the loop/function, output register and surrounding valid/control. A DSP path count alone cannot establish that reassociation is legal.
4. Determine available latency and storage before choosing combinational balancing versus retiming into a registered tree. Protect any true across-cycle row accumulator feedback separately.

The repair request names those locations and asks GPT-5.3 to implement bounded partial sums, balanced merges and correctly aligned valid/tag. Preserve all lanes, engine concurrency, exact arithmetic, initiation interval, ordered outputs, backpressure and reset cancellation. Preserve public latency, or obtain an explicit contract change if no existing slack accommodates the pipeline. Never relax the clock or remove arithmetic to obtain a pass.

For exact signed INT16 products, use signed INT32 products. A sufficient width for N independent products is `32 + ceil(log2(N))`; pair levels must sign-extend before addition. A wider signed INT48 result preserves the exact sum for the supported shapes. Reassociation is valid only after checking that no intermediate narrowing, saturation, rounding or ordered side effect changes the result. A modulo-width accumulator needs a separate proof of the intended wrap semantics. Floating-point or saturating reductions are not covered by this simple rule.

Valid/tag movement follows the same advancement event as its payload. For an elastic stalled pipeline, all occupied stages must hold or advance consistently; independent groups retain independent flow control. For a GEMV with a recurrent row accumulator, do not pipeline its feedback casually: pending partial sums must be drained before `done`, a new job or result streaming. The D03 case illustrates why this is more than a purely syntactic replacement.

The eight-DSP and half-sample thresholds were chosen after seeing this cohort. They produce six candidates and no triggers on the other eleven legally routed baselines here, but this is **not held-out precision/recall**. It can miss deep LUT/carry reductions or reductions outside the sampled worst paths. Matching designs still require semantic source review.

## All 30 designs: where this specific trigger applies

“Yes” means the routed report trigger matches and the saved RTL confirms the reduction. “No” means the sampled baseline has another leading family or already passes. “Unknown” means no legal routed baseline exists for this trigger. WNS values below are accepted routed setup measurements; illegal-route estimates are deliberately omitted. All original matrix runs target U280; the toy prompts additionally specify clock uncertainty, I/O delays and area ceilings. Compare only a design with its own unchanged constraints.

| Original design | Baseline outcome; WNS → round-one WNS (ns) | Worst baseline DSP_ALU depth | Applies? Why |
|---|---|---:|---|
| [b0001-01-qkv](../../data/trajectories/b0001-01-qkv.json) | Timing miss; −0.523 → −0.490 | 0 | No: accumulator result selection dominates. |
| [b0001-02-attention](../../data/trajectories/b0001-02-attention.json) | Timing miss; −0.986 → −0.505 | 0 | No: response control drives distant capture enables. |
| [b0001-03-gated-ffn](../../data/trajectories/b0001-03-gated-ffn.json) | Illegal route | — | Unknown: broad accumulator collection; later special FFN packing regression is deferred. |
| [b0001-04-stereo](../../data/trajectories/b0001-04-stereo.json) | Illegal route | — | Unknown: readout/forwarding congestion and broad DSP clear. |
| [b0001-05-tracking](../../data/trajectories/b0001-05-tracking.json) | Illegal route | — | Unknown: selected accumulator collection. |
| [b0001-06-gru](../../data/trajectories/b0001-06-gru.json) | Illegal route | — | Unknown: placed sample implicates weight-memory-to-product delivery; not the same evidence as batch-2 GRU. |
| [b0001-07-lstm](../../data/trajectories/b0001-07-lstm.json) | Timing miss; −2.374 → −1.638 | 0 | No at baseline: distant weight-bank write enables. Row arithmetic becomes a later bottleneck, outside this baseline trigger. |
| [b0001-08-beamforming](../../data/trajectories/b0001-08-beamforming.json) | Timing miss; −1.425 → −0.814 | 0 | No at baseline: busy/legality control to bank write enables. Later row arithmetic merits a broader follow-up. |
| [b0001-09-two-tower](../../data/trajectories/b0001-09-two-tower.json) | Timing miss; −0.553 → −0.188 | 1 | No: vector BRAM to multiplier/operand register. |
| [b0001-10-hybrid](../../data/trajectories/b0001-10-hybrid.json) | Architecture review stop | — | Unknown: no physical baseline. |
| [b0002-01-qkv](../../data/trajectories/b0002-01-qkv.json) | RTL port-checker stop | — | Unknown: no physical baseline. |
| [b0002-02-attention](../../data/trajectories/b0002-02-attention.json) | RTL port-checker stop | — | Unknown: no physical baseline. |
| [b0002-03-gated-ffn](../../data/trajectories/b0002-03-gated-ffn.json) | Architecture range-validation stop | — | Unknown: no physical baseline. |
| [b0002-04-stereo](../../data/trajectories/b0002-04-stereo.json) | Illegal route | — | Unknown: readout-index distribution and result collection. |
| [b0002-05-tracking](../../data/trajectories/b0002-05-tracking.json) | Illegal route | — | Unknown: combinational readout grouping and earlier crossing pressure. |
| [b0002-06-gru](../../data/trajectories/b0002-06-gru.json) | Timing miss; **−6.652 → −1.611** | **15** | **Yes:** serial sum of sixteen registered products. |
| [b0002-07-lstm](../../data/trajectories/b0002-07-lstm.json) | Timing miss; −1.096 → −0.835 | 0 | No: indexed row-result collection. |
| [b0002-08-beamforming](../../data/trajectories/b0002-08-beamforming.json) | Timing miss; **−11.311 → −2.390** | **16** | **Yes:** lane products and running sum before one register. |
| [b0002-09-two-tower](../../data/trajectories/b0002-09-two-tower.json) | Timing miss; **−11.098 → −2.731** | **16** | **Yes:** serial reduction before a five-stage sum-delay pipe. |
| [b0002-10-hybrid](../../data/trajectories/b0002-10-hybrid.json) | Illegal route | — | Unknown for this family: readout and GEMV memory/address problems are under a separate trial. |
| [toy1-d01-dot64](../../data/trajectories/toy1-d01-dot64.json) | Pass; +0.362 → +0.467 | 0 | No: passes; leading path is valid-to-enable. |
| [toy1-d02-groups8x16](../../data/trajectories/toy1-d02-groups8x16.json) | Timing miss; **−8.877 → +0.627** | **16** | **Yes:** each group's dot16 function performs the full sum before stage zero. |
| [toy1-d03-gemv32x128](../../data/trajectories/toy1-d03-gemv32x128.json) | Timing miss; **−5.073 → unmeasured** | **8** | **Yes:** eight-product block sum plus row-accumulator update; optimizer stopped on API budget. |
| [toy1-d04-argmax64](../../data/trajectories/toy1-d04-argmax64.json) | Pass; +1.181 → +0.924 | 0 | No: passes; argmax/control family. |
| [toy1-d05-dot64-500mhz](../../data/trajectories/toy1-d05-dot64-500mhz.json) | Timing miss; **−43.624 → +0.130** | **64** | **Yes:** all 64 products summed before the first of eight delay registers. |
| [toy1-h01-dot96](../../data/trajectories/toy1-h01-dot96.json) | Pass; +0.333 → unmeasured | 0 | No: passing baseline; downstream-ready distribution leads; API budget stopped round one. |
| [toy1-h02-groups6x24](../../data/trajectories/toy1-h02-groups6x24.json) | Contract patch stop | — | Unknown: no physical baseline. |
| [toy1-h03-groups4x48](../../data/trajectories/toy1-h03-groups4x48.json) | Contract patch stop | — | Unknown: no physical baseline. |
| [toy1-h04-gemv48x192](../../data/trajectories/toy1-h04-gemv48x192.json) | Timing miss; −3.362 → unmeasured | 1 | No for this threshold: operand selection, carry additions and accumulator feedback are related but not a long DSP cascade. |
| [toy1-h05-argmax96](../../data/trajectories/toy1-h05-argmax96.json) | Pass; +1.086 → +1.395 | 0 | No: passes; stage-valid to payload enable. |

## The six matching designs, mapped to actual logic

### Batch-2 GRU: balance a sum between existing registers

The [prompt](../../prompts/b0002-06-gru/request.md) requests three concurrent 96-row GEMVs, sixteen products per row/cycle, K=1024, at 250 MHz. It computes recurrent projections; gates/nonlinearities are external. Producers are `prod_reg[0:15]` in `gru_row_dot16.sv`; the consumer is `partial_sum_reg`, a signed 36-bit block result sent onward to the engine's row accumulation.

Originally, `reduce_sum_comb` repeatedly adds each sign-extended `prod_reg[l]` before `partial_sum_reg` captures it. The worst path has 15 DSP_ALU stages and 29 mapped logic levels. The ordinary optimization builds `sum_l1`, `sum_l2`, `sum_l3` and `reduce_sum_tree`: independent pairs, fours, eights and the final sixteen-product sum, annotated `use_dsp="no"` for addition. **These tree levels are combinational**, between the existing product and partial-sum registers; no extra arithmetic register stages were inserted inside this module's tree.

WNS improves **5.041 ns**, from −6.652 to −1.611. The new worst path is vector BRAM → product DSP, with one DSP_ALU stage. This supports arithmetic balancing/mapping as a useful repair, while operand delivery still misses the clock. LUTs increase 18,575 → 99,232; DSPs remain 4,608. It is a timing gain with a large LUT cost, not an unconditional area/PPA win.

### Batch-2 beamforming: pipeline products and pair sums

The [prompt](../../prompts/b0002-08-beamforming/request.md) requests four concurrent 64-row, sixteen-lane GEMVs over K=1024 at 300 MHz. They produce the four real projections used for complex beamforming. The consumer eventually combines completed row values into signed 49-bit real and imaginary results.

In `lane16_dot_reduce.sv`, the original `always_comb` both multiplies lanes and serially updates `sum_comb`; one `sum_out` register captures the whole calculation. The worst path starts at vector BRAM and crosses sixteen DSP_ALU stages, 35 mapped logic levels. The ordinary rewrite registers products, then 8/4/2/1 pairwise sums in `sum_s1`, `sum_s2`, `sum_s3` and `sum_out`, carrying `v_s*` and adjusting the surrounding projection pipeline.

WNS improves **8.921 ns**, −11.311 → −2.390. The new leading path is the top-level complex result combiner, principally wiring from the selected row to `combined_imag`, rather than the dot-product cascade. LUTs increase 18,838 → 144,482 and FFs 18,959 → 148,495; DSPs remain 4,096. That resource cost belongs in any comparison.

### Batch-2 two-tower: use the existing latency for actual arithmetic

The [prompt](../../prompts/b0002-09-two-tower/request.md) requests two concurrent 128-row, sixteen-lane embedding GEMVs, K=1024, at 225 MHz. Producers are packed 32-bit product lanes passed from `gemv_row_mac` to `lane_reduce16`; the consumer is its signed 40-bit `out_sum`, then the row accumulator.

The original `lane_reduce16.sv` computes all of `sum_comb` before `sum_pipe[0]`, then shifts the finished sum through `REDUCE_PIPE_STAGES`, default five. The ordinary rewrite implements parameter-dependent registered partial-sum stages. For the default, it performs the tree across real stages and uses remaining registers as aligned tail delay. It changes `gemv_row_mac` as well to preserve the surrounding pipeline.

WNS improves **8.367 ns**, −11.098 → −2.731. DSP_ALU depth on the new worst path falls from 16 to two; the remaining bottleneck starts at vector BRAM. Mapped DSP use increases **4,096 → 5,888**, even though the intended product-lane workload remains. LUTs fall 107,088 → 91,728. A future rule must check mapping/resource objectives rather than assuming that a balanced tree always saves DSPs.

### Toy D02: eight independently stalled dot-product groups

The [prompt](../../prompts/toy1-d02-groups8x16/request.md) requests eight independent 16-lane exact signed dot products at 300 MHz, each with a tag, its own ready/valid and independent stalls. A stalled group must not block other ready groups. The producer operands enter `dot16_pipe`; the consumer is that group's output queue/stream.

Originally, `calc_dot()` performs all sixteen multiplies/adds before `sum_pipe[0]`; subsequent stages delay the result. The ordinary rewrite builds registered products and pairwise reductions in the `gen_balanced_tree` branch, uses the configured remaining latency as tail delay, and retains compatibility branches. The actual configured tree must be checked; a fallback serial function remaining in source does not establish that the measured build still uses it.

WNS improves **9.504 ns**, −8.877 → **+0.627**, meeting setup at the unchanged clock. The worst path moves to inflight/enable control. DSPs rise 128 → 160, within the prompt ceiling of 256; LUTs rise 456 → 1,280. Hold slack remains positive. Full arithmetic/stall testing was not run in the original static-only trajectory, so this is physical closure rather than verified functional acceptance.

### Toy D03: a block reduction feeding true recurrent state

The [prompt](../../prompts/toy1-d03-gemv32x128/request.md) requests a 32-output resident-weight GEMV, K=128, eight products per row/cycle, at 300 MHz. Software loads all weights/vector, starts one job, and consumes rows in order. It allows a bounded total job latency rather than requiring a fixed one-cycle block sum.

In `gemv_engine.sv`, `dot_lanes()` loops through eight products, then the main sequential block performs `accum[r] <= accum[r] + dot_lanes(...)`. The consumer is the **persistent per-row accumulator**, not merely an output-delay pipeline. The worst path includes eight DSP_ALU stages and 20 levels. A useful repair would separate operand selection/products, a balanced block sum and the row update, then count pending sums so completion/result streaming occurs only after the final sum commits. Reset/start must clear the pipeline and row state consistently. Adding latency only to the RHS while leaving `engine_reduce_done` unchanged would be incorrect.

Baseline WNS is −5.073 ns. The ordinary optimizer proposed a reduction repair but the API budget prevented a measured round-one implementation. This is a confirmed trigger/source match with **no demonstrated new result in this original trajectory**. Separate fixed-source D03 experiments use different lineage and are not substituted into this row.

### Toy D05: sixty-four lanes behind an eight-register delay pipe

The [prompt](../../prompts/toy1-d05-dot64-500mhz/request.md) requests one exact 64-lane signed dot product per cycle, ordered tags, backpressure and a 16-cycle ready-sink latency bound at 500 MHz. In `dotp64_pipeline_core.sv`, `dotp_exact()` originally computed the full sum before `sum_pipe[0]`, and the remaining seven registers merely delayed that completed result. The worst path traverses **64 DSP_ALU stages and 131 levels**.

The ordinary rewrite uses the `g_tree` branch for the configured eight stages: registered products, 32/16/8/4/2 partial sums, final sum and the required input/output staging, with aligned tags/valid and stall handling. WNS improves **43.754 ns**, −43.624 → **+0.130**, meeting setup at 500 MHz; reported hold slack is 0.000 ns. The new worst path has one DSP_ALU stage. DSPs rise 64 → 80, within the 128 ceiling; LUTs rise 6 → 527. This case illustrates how a long external latency can hide a completely unpipelined first calculation. Functional acceptance remains unverified in the original static-only experiment.

## How to evaluate the new rule fairly

These six originals are discovery/training examples. An experiment that gives the rule their already-known fixes and replays them measures recovery or efficiency on known cases, not held-out generalization. Fork the same baseline RTL into unguided and guided arms, preserve budgets/constraints, and record legal routing, setup/hold, resources, physical attempts, model calls/tokens and time. D02 and D05 already close in one ordinary optimization; a guided replay must improve upfront generation or time/token cost to add a meaningful win. For the three matrix cases, a better first optimization can count even without closure. D03 needs its missing comparison completed.

Add negative fixtures for an already staged dot product, passing enable-limited controls, an actual recurrence, saturating/narrowed sums and unrelated DSP chains. Keep unknown designs unknown until legal reports or a separate source-family analysis exist. The rule currently screens reports and supplies a constrained hint; no new serial-reduction generator replay or production graph hook has been launched by this report.
