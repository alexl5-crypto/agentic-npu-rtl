# Ten more workloads with reusable compute pipelines

December 20, 2026 · [Final results](RESULTS.md) · [Physical status](STATUS.md) · [All trial scores](review.csv) · [Hourly checks](review.jsonl) · [Reference inventory](references.json) · [Queue log](queue.log)

This is a new local campaign in a [copy of the repaired flow](../../../../../../README.md). These ten design IDs do not overlap the [first 30](../comp-pipe-repair-20261218/updated-30.csv). The selection uses the five remaining primary workloads with physical evidence and all five supplemental guidance benchmarks. The seven other primary IDs had no archived numeric reference. The duplicate U55C tracking build is excluded.

## Selection and target

Each candidate must route on the archived U280 part with the same clock, I/O constraints, resource limits and throughput contract. For C02, C04, C05 and H06, take the larger setup slack of the archived control and guided designs. These were different guidance arms without this library. For Dot64, use the larger of iterations zero and one. For both tracking workloads and hybrid, use the later routed inspector results because the first unguided attempts never routed. The archived histogram truncates its bin bound to zero and therefore cannot supply valid timing for the full workload. Use a corrected no-block control. C03 never passed synthesis and can only count as a recovery. Retain every retry separately.

| ID and prompt | Target MHz | Historical WNS to compare (ns) | Component choice |
|---|---:|---:|---|
| [Dot64](controls/toy1-d01-dot64/request.md) | 300 | +0.467 | Credit-backed 64-product adder tree |
| [H06 dot128](controls/h06-dot128-500mhz/request.md) | 500 | +0.223 | 128-product tree, bounded credit return |
| [C02 four attention scores](controls/c02-upfront-bundle/request.md) | 500 | +0.033 | Four parallel 96-product trees, atomic tag |
| [C04 dual attention scores](controls/c04-upfront-pipeline/request.md) | 500 | +0.035 | Two 80-product trees |
| [C05 four convolution filters](controls/c05-upfront-conv/request.md) | 500 | +0.352 | Four 112-product trees |
| [C03 feature table](controls/c03-upfront-lookup/request.md) | 500 | Synthesis failed | Sixteen independent BRAM banks, registered two-level selector, 16 credits |
| [Histogram](controls/n12-07-histogram16x512/request.md) | 300 | Corrected control required | Sixteen private count tables, ordered pipelined merge |
| [Batch 1 tracking](controls/b0001-05-tracking/request.md) | 225 | −0.572 | Two 48×48 grids, K=64, local clear and registered readout |
| [Batch 2 tracking](controls/b0002-05-tracking/request.md) | 225 | −0.195 | Two 48×48 grids, K=96, skewed operands and local result collection |
| [Batch 2 hybrid](controls/b0002-10-hybrid/request.md) | 250 | −2.044 | Two 32×48 GEMMs and a concurrent 128-row GEMV with registered reduction |

## How to interpret the runs

The [worker](drivers/campaign.py) submits each successful full-size simulation automatically. At most three Vivado 2023.2 implementations run together. The driver checks exact RTL hashes and the testbench receipt, top ports, the archived target and original XDC, then binds the same RTL to the implementation. No new placement regions or timing exceptions are allowed. The matrix jobs check 4,608 or 4,096 DSPs at synthesis. Results are scored only after a clean route, design-rule review, setup and hold extraction, and resource checks. A negative setup result can be an improvement while timing remains open. A margin equal to the best prior score is a tie. The [hourly review](drivers/review.py) uses the higher score if a passed corrected no-block comparison becomes available. The controller and corrected controls are outside the ten candidate count.

These are local Codex implementations using the copied component library, its simulation and physical drivers, and workload-specific adapters. No external model was called. The experiment measures standalone implementations with unequal numbers of retries. It does not measure autonomous GPT-5.3 success or board throughput. A new block can alter latency within the application bounds. Comparisons with known incorrect archives are physical reference points only.

## Validation

All ten initial Lego designs passed their independent full-size simulations before submission. The five score/dot controls also passed [separate checks](control-tests.log) using their own permitted latencies. D01 and H06 accept a new vector every cycle with a ready sink and tolerate independent backpressure. C02/C04/C05 accept a vector on every valid edge without a ready signal. The [lookup test](runs/c03-upfront-lookup/lego-r01/functional/run.log) scans every address, flushes 16 pending reads on reset and scans again. The [histogram test](runs/n12-07-histogram16x512/lego-r01/functional/run.log) includes the exact count of 65,536 and all 512 output bins. [Both tracking grids](runs/b0001-05-tracking/lego-r01/functional/run.log), [the longer K=96 job](runs/b0002-05-tracking/lego-r01/functional/run.log) and [hybrid](runs/b0002-10-hybrid/lego-r01/functional/run.log) check all outputs, retained accumulation, reset and overlapping operations. None of the old archives were modified.

## Validity of the no-block controls

[Batch 1 tracking](diagnostics/b0001-05-tracking/README.md) passed the same numerical tests as its candidate. Three archived controls failed. Their original scores remain visible for context. For comparison, three additional builds use the archived designs with the following changes.

* **Histogram** now represents the exclusive bound 512 and suppresses output valid during reset. The old bound became zero in a nine-bit signal, so updates disappeared.
* **[Batch 2 tracking](diagnostics/b0002-05-tracking/README.md)** delays each row and column at the boundary to align the two operands at every PE. A simultaneous read can also finish sampling the old result before a clearing start. The [control patch](runs/b0002-05-tracking/control-fixed/control-fix.diff) removes two inherited placement directives, so both builds use automatic placement. The original arithmetic error was visible at row 0, column 1.
* **[Hybrid](diagnostics/b0002-10-hybrid/README.md)** advances the weight address so group 0 is issued once and group 127 is included. On reset, three reduction-valid bits are cleared to prevent old partial sums from entering a restarted job. The [control patch](diagnostics/b0002-10-hybrid/control-fixed.diff) preserves the original datapath.

Each corrected control passed the candidate's unchanged full-size simulation. These are additional checks for this follow-up study. The archived static-only runs retain their original verification labels. For tracking and hybrid the retry threshold also retains the old score as a conservative guard. Use the corrected score to report the like-for-like difference.

## Retry history

The first hour returned six higher scores and one recovery. At hour two, Batch 1 tracking and hybrid had routed with positive margins. Batch 2 tracking needed a retry. Its [readout diagnosis and repair](runs/b0002-05-tracking/diagnosis.md) compare the archived paths with both tracking builds and explain the replacement module. The copied [timing rules](../../../../../comp_pipe/timing_rules.py) and [replay driver](drivers/retry.py) record how to select the repair from the measured paths.
