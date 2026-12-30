# Reusable compute pipelines

[Final 40-design table and evidence](../experiments/arch_subagent/reports/compute-pipelines-40/README.md) · [Fourth cohort](../experiments/arch_subagent/reports/compute-pipelines-40/comp-pipe-20261220/RESULTS.md) · [Timing repair rules](REPAIR.md)

The catalog describes the modules available for native selection. The RTL directory also includes experimental modules assembled by local drivers. For the native graph, set `NPU_COMP_PIPE_CATALOG` to the absolute path of [catalog.json](catalog.json). The historical `study.py` launcher additionally needs your lab's `COMP_PIPE_GROUP_LAUNCHER` with the original pause and budget controls. No private launcher or credential files are distributed. To rerun a simulation, place Verilator on PATH or set `VERILATOR_ROOT`. Set `COMP_PIPE_VIVADO` to choose a specific Vivado executable. The measurements use 2023.2.

The [December 18 third cohort](../experiments/arch_subagent/reports/compute-pipelines-40/comp-pipe-20261218/README.md) adds ten workload IDs under automatic placement. The [implementation table](../experiments/arch_subagent/reports/compute-pipelines-40/comp-pipe-20261218/STATUS.md) lists each attempt separately. [Final results](../experiments/arch_subagent/reports/compute-pipelines-40/comp-pipe-20261218/RESULTS.md) show ten legal routes after four stereo retries. Six met both setup and hold at the original target frequencies. These local experiments use the `cp_p3_*` components with independent top-level tests, separate from the original catalog.

The default experimental stereo engine matches revision 03 for both 40 × 56 arrays. Use `cp_p3_stereo_pe`, `cp_systolic_skew`, `cp_p3_stereo_spatial_readout` and `cp_indexed_readout`, with the `tb_p3_stereo1_spatial` or `tb_p3_stereo2_spatial` test and the respective workload wrapper. The older linear readout and three-cycle tests describe the failed early revisions. The selected engine uses one fused DSP per MAC, 2 × 2 registered scalar selection and a seven-cycle read response. Review the [trigger, measured tradeoffs and original trial sources](../experiments/arch_subagent/reports/compute-pipelines-40/comp-pipe-20261218/FOLLOWUPS.md) before adapting the rule to other shapes.

The [December 17 automatic-placement follow-up](../experiments/arch_subagent/reports/compute-pipelines-40/comp-pipe-20261217/README.md) covers the identical-RTL QKV replay, fresh local-agent QKV and Attention variants, and ten additional workloads. Its [live queue](../experiments/arch_subagent/reports/compute-pipelines-40/comp-pipe-20261217/STATUS.md) separates routed results from jobs still waiting for Vivado. The `cp_p2_*` sources are experimental blocks used by these local runs. The original ten-workload catalog remains unchanged.

The comp_pipe catalog describes synthesizable components, their typed interfaces, parameters and immutable implementation dependencies. The Architect can choose a component for arithmetic, ingress, or result collection. The application owns the adapter and preserves the external contract. The library and the study use the same RTL bytes. [Catalog](catalog.json) · [Ten workload bindings](benchmark_cases.json)

## Flow-control choices

**Elastic stages with registered backpressure.** Use `cp_elastic_stage` when neighboring stages need independent progress. Each boundary has two storage slots so an already authorized transfer can complete when its successor stalls. `cp_load_dispatch` uses this pattern per engine. Load metadata and data occupy the same queue. The wrapper holds compute start until the corresponding queued commands have committed.

**Output space reserved on acceptance.** Use `cp_credit_sink` where a transaction has a known private result slot. Reserve on ingress and return the credit when the result transfers. The unstalled core carries valid with data and metadata. This removes a backward stall tree from the compute stages. Use the same idea at the job level where each accepted tile or row has known result capacity. For a variable-rate encoder, reserve a private token that can be packed or split over multiple transfers. Retain its credit until its last transfer.

**Scheduled operand delivery.** Use `cp_operand_broadcast` when the physical issue is on the feed to the pipeline. Issue after operand and destination ownership is established and distribute the packet through group-local registers. Delay the other operand, row/job metadata and completion consistently. Use placement and fanout evidence to check that separate copies survive mapping.

| Workload | Comp pipe | Placement of the cut and flow control |
|---|---|---|
| Argmax64 | `cp_argmax_tree` | Registered compare stages, signed maximum with lowest-index ties, either local elastic boundaries or a credit-backed result FIFO. |
| Stable compaction | `cp_compact_tree` | Local stable packing and bounded registered merges. Reserve one packed result per input, including an empty keep mask. |
| Image window | `cp_window_sum3x3` | Synchronous line banks, window registers and a staged sum. Reserve a result slot only for pixels that complete interior windows. |
| Byte RLE | `cp_byte_rle` | Register the parallel local byte-transition work. Carry only the trailing run between beats and reserve the pair-packer token. |
| CSR SpMV | `cp_csr_gather_sum` | Register nonzero-record addresses, dependent vector lookups, products and sums. Retain segmentation and reserve the ordered row results for the job. |
| Batch‑1 QKV | `cp_indexed_readout`, `cp_systolic_skew` | Skew lane feeds into the array and sample local accumulator leaves. Return the accepted engine's selected word through registered merges with a reserved result slot. |
| Batch‑1 GRU | `cp_operand_broadcast` | One aligned vector distribution register per row group, plus matching weight and valid alignment before the product. |
| Batch‑2 LSTM | `cp_operand_broadcast` | Split vector feed into eight-row groups. Move an existing identity register to the input with aligned weights in the fixed-source pilot. |
| Batch‑1 two-tower | `cp_operand_broadcast` | Move existing vector operand registers into eight-row groups. Keep the weight register and original compute schedule. |
| Batch‑1 attention | `cp_load_dispatch` | Stage one accepted load command per engine behind registered local queue state, then decode the enable close to the bank. |

The fixed-source attention adapter also extends the wavefront drain to include the last synchronous-memory-fed terms. GRU's adapter corrects a truncated loader address bound and aligns the existing launch skew. QKV's adapter repairs an independently observed operand-alignment defect and stale response issue. Both archived RLE variants fail legal packet cases. Compare these candidates with their archived physical numbers as combined interventions. A source-matched corrected control is needed to attribute their timing change solely to the component. [Fixture checks](tests/verification.md) · [Original ten-case path analysis](../experiments/arch_subagent/reports/wns-ten-case-audit-20261215/README.md)

## Architect selection and implementation evidence

Enable the catalog with `NPU_COMP_PIPE_CATALOG` or `--comp-pipe-catalog`. The flow records typed choices and content hashes in the reviewed architecture, materializes the chosen library sources with generated adapters, and protects the library files through RTL generation and repair. A lean planning mode exercises the Architect's component choice with a bounded structured response. A full native run adds contract review, generated RTL and an elaboration gate. Canned adapters in `adapters/` are independently authored mechanism probes with separate run IDs.

The study runner uses the designated GPT‑5.3 account. The physical runner uses a matching archived Vivado Tcl sequence, target, clock, I/O constraints and thread count. It verifies the exact assembled top before submission. The reporting tool compares both the first unaided result and its measured optimization where available. The reference is a routed timing artifact. A newer positive slack on a corrected workload should be read beside the arithmetic and schedule evidence.

The lab runs and hourly polling log are under `/home/alex/Documents/ppa-guidance-study-20261201/comp-pipe-20261215`. The monitor updates its status from saved receipts without model calls. [Current run status](../experiments/arch_subagent/reports/compute-pipelines-40/comp-pipe-20261215/STATUS.md)
