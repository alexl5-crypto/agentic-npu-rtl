# Memory-to-compute streaming graph audit · December 15, 2026

**43 of 48 cases fit a standard buffered streaming architecture.** Eighteen are regular beat pipelines, one is a pipelined memory lookup, and 24 need a deterministic tile or job schedule around locally II=1 engines. The other five can use the same memory and stream boundaries. Their central stage needs an explicit recurrence, collision or variable-rate contract. These counts describe architectural fit and opportunities to improve the designs. They do not count measured PPA improvements.

The denominator is the **42 primary designs plus five guidance benchmarks and one native U55C build of the batch‑1 tracking workload**. That is 48 experimental cases and 47 design IDs. The two U55C test directory copies, alternate arms and replays are the same cases. Other one-off lab variants are outside this inventory. [Primary inventory and the six supplemental entries](../../../../../DESIGN_STATUS_20261214.md#additional-paired-guidance-benchmarks-outside-the-42-primary-id-inventory)

| Cases | Regular beat pipeline | Regular banked lookup | Scheduled tiled compute | Needs specialized stage | Total |
|---|---:|---:|---:|---:|---:|
| Original matrix designs | 0 | 0 | 20 | 0 | 20 |
| Original toy designs | 8 | 0 | 2 | 0 | 10 |
| Newer mixed designs | 6 | 0 | 1 | 5 | 12 |
| Guidance benchmarks | 4 | 1 | 0 | 0 | 5 |
| U55C native tracking | 0 | 0 | 1 | 0 | 1 |
| **Total** | **18** | **1** | **24** | **5** | **48** |

## What would be standardized

**II=1 means the stage can start one defined unit of work per cycle when its inputs and destination have capacity.** The unit can be a whole vector, one GEMM K step, one group of sparse entries, or a query address. There is no universal one-job-per-cycle claim. A stage may produce a wider or narrower beat, emit a known number of beats on a different schedule, or hold local state. Use a registered stage contract that names which of these it does.

```mermaid
flowchart LR
    M[Input memory or on-chip producer] --> R[Read address generator and request credits]
    R --> B[Ingress FIFO, window or operand banks]
    B --> F[Align, replicate or join tagged inputs]
    F --> C0[Local compute pipeline or systolic mesh]
    F --> C1[Other local compute pipeline]
    C0 --> O[Result banks, merge or packer]
    C1 --> O
    O --> W[Write address generator and output credits]
    W --> D[Output memory or on-chip consumer]
```

Separate optimization into three parts.

| Part | What the Architect must specify | What to optimize and measure |
|---|---|---|
| Memory and buffering | Addresses, data layout, effective port bytes per cycle, request reordering and tag rules, bank ownership, live data and outstanding credit. Define the address unit and when a transfer advances it. | Coalesce or reuse reads, skew or repack into local operand banks, pipeline long transfers, preserve appropriate RAM mapping and bank bandwidth, keep DMA and output packing off critical arithmetic paths. Measure actual accepted bytes and stalls per boundary. |
| Compute | Atomic beat and output format, latency, II, valid/provenance alignment, exact numeric widths, local state and dependencies. | Select the appropriate architecture. Use a systolic mesh for tiled reusable operands, row-parallel vector MACs for GEMV, registered DSP/add or compare trees for fixed-width transactions, and a registered window generator for stencil work. Use local registered selection, reset and control where they meet the interface. |
| Exchange and drain | Define a fork's consumers and a join's matching key, output order, maximum production per step, expected minimum consumer service, and who can release a bank. | Separate ready paths with elastic boundaries. Reserve output space before issuing work into a fixed-latency stage that cannot stall. Drain array-local result groups into ordered streams. Check placed fanout, inter-region wiring, and occupancy of queues and staging banks. |

Use bounded buffers. A queue needs space for the largest legal gap between cumulative production and consumption, including already-issued operations that cannot stop. A FIFO can absorb finite bursts. If a producer can sustain a higher rate than its consumer, the schedule needs throttling, wider or additional output ports, or local data reduction. Preserve tags across width changes, and advance counters and addresses on the event that changes ownership, especially under stalls. For multiple in-flight jobs, carry job/engine identity with the data. Place common input duplication near the consumers and keep large fanout out of per-PE activity control.

Most cases here are standalone cores. The graph source and sink may be **on-chip memory or neighboring registered logic**. Keep the archived top ports for matched PPA tests. A real HBM mover, wider DMA drain, new memory map or double buffering across jobs makes a different integration experiment where it changes the contract. Likewise, C02/C04/C05 use valid-only, non-stalling interfaces. Credit the output capacity before injecting into their cores, or guarantee continuous sink service. A ready/valid shell must preserve the behavior of those inner ports.

## The scheduled cases and why the buffers matter

The 20 primary matrix prompts specify signed INT16 operands, retained signed INT48 sums, fixed concurrent engines, a 512-bit addressed loader and scalar 64-bit result responses. Ten use GEMM, eight use GEMV, and two mix them. The existing jobs load addressed operand banks before start. Feed, wavefront or reduction drain, and result readout are separate phases. For GEMM the inner unit is one aligned K step of the wavefront. For GEMV it is one group of K operands to every active row. Four matrix prompts stopped before accepted RTL. Their entries assess the required design, with no corresponding physical comparison.

**Example · batch‑2 tracking.** Two 48×48 arrays at 225 MHz want, together, 192 signed INT16 operand words per K step. That is **3,072 local bits per compute cycle**, or **86.4 GB/s** sustained within the two banked engines while feeding. The common 512-bit loader is at most **14.4 GB/s** at that clock. A fresh full dual-panel load takes **768 accepted loader beats** with the prescribed 32-lane groups, versus **96 compute feed steps** plus wavefront fill and drain. Reading all 4,608 results over the scalar public port takes **at least 4,608 response transfers**, even at one per cycle. The actual port's response cadence may be lower. A single FIFO cannot reconcile these schedules. Local lane banks, deliberate operand reuse and local result collection are the architecture. If full-panel store bandwidth becomes the goal, compare a separately contracted banked writeback path and measure it up to memory. [Batch‑2 tracking prompt](../../prompts/b0002-05-tracking/request.md) · [Routed readout evidence](../accum-readout-refinement-20261208/README.md)

### Original matrix cases

Here `M×N,K` gives each GEMM output shape and reduction length. For GEMV, `R rows × L lanes,K` gives per-engine rows, parallel products per row and full reduction length. Designs in the same row below share a template with different parameters or implementation evidence.

| Cases | Local compute and issue unit | What the graph should make explicit |
|---|---|---|
| [b0001-01-qkv](../../prompts/b0001-01-qkv/request.md), [b0002-01-qkv](../../prompts/b0002-01-qkv/request.md) | 3 × GEMM 32×48, K64/K96 | A multicast feeds three local activation paths, each paired with its own B banks. Use a registered fanout tree and per-engine result queues rather than one broad read mux. B2 stopped before RTL. B1 needs distinct consecutive reads checked before relying on its result path. |
| [b0001-02-attention](../../prompts/b0001-02-attention/request.md), [b0002-02-attention](../../prompts/b0002-02-attention/request.md) | 4 × GEMM 32×32, K64/K96 | Four head-local query/key streams and score drains. Keep head and transpose/index mapping with data. These prompts stop at dense QK scores, before mask and softmax. B2 stopped before RTL. |
| [b0001-03-gated-ffn](../../prompts/b0001-03-gated-ffn/request.md), [b0002-03-gated-ffn](../../prompts/b0002-03-gated-ffn/request.md) | 2 × GEMM 32×64, K64/K96 | Replicate activation streams locally for the two projection weights, preserve clear and PE forwarding, and drain local results. The gate and down projection are external. B1 has an inherited compute-wavefront defect. B2 stopped before RTL. |
| [b0001-04-stereo](../../prompts/b0001-04-stereo/request.md), [b0002-04-stereo](../../prompts/b0002-04-stereo/request.md) | 2 × GEMM 40×56, K64/K96 | Independent left/right banks and result streams. This non-square layout tests whether bounded selection groups and local clear carry over beyond tracking. Both original inspector patches routed. |
| [b0001-05-tracking](../../prompts/b0001-05-tracking/request.md), [b0002-05-tracking](../../prompts/b0002-05-tracking/request.md) | 2 × GEMM 48×48, K64/K96 | Retain distinct hypothesis jobs and original snapshot edges. Use small local stages for selection and a registered return tree. Existing later routed RTL is a starting point for the component. |
| [b0001-06-gru](../../prompts/b0001-06-gru/request.md), [b0002-06-gru](../../prompts/b0002-06-gru/request.md) | 3 × GEMV 96 rows × 16 lanes, K512/K1024 | Common vector feeds three row-local bank groups. Stage the 16-lane products and reduction, with local row accumulators and bounded readout. These are projections. The GRU state update and nonlinear operations are external. |
| [b0001-07-lstm](../../prompts/b0001-07-lstm/request.md), [b0002-07-lstm](../../prompts/b0002-07-lstm/request.md) | 4 × GEMV 64 rows × 16 lanes, K512/K1024 | Reuse hidden-state words across four groups, each with private weights. Check bank mapping and select row results locally. The cell recurrence is external. |
| [b0001-08-beamforming](../../prompts/b0001-08-beamforming/request.md), [b0002-08-beamforming](../../prompts/b0002-08-beamforming/request.md) | 4 × GEMV 64 rows × 16 lanes, K512/K1024 | Four real branches feed a keyed real/imaginary join. Match by job and row and preserve the signed 49-bit add/subtract before packing. |
| [b0001-09-two-tower](../../prompts/b0001-09-two-tower/request.md), [b0002-09-two-tower](../../prompts/b0002-09-two-tower/request.md) | 2 × GEMV 128 rows × 16 lanes, K512/K1024 | Independent towers keep weight banks resident. Register vector-word distribution and keep row reductions local. The embedding lookup and final similarity score are external. |
| [b0001-10-hybrid](../../prompts/b0001-10-hybrid/request.md), [b0002-10-hybrid](../../prompts/b0002-10-hybrid/request.md) | 2 × GEMM 32×48 plus GEMV 128 rows × 8 lanes, GEMM K64/K96 and GEMV K512/K1024 | Separate per-engine banks and output credits. Arbitrate common loader/result access without making GEMV wait behind an entire GEMM drain. B1 stopped at contract review. B2 recovered routing after combined GEMM readout and GEMV BRAM changes. |

Of the 16 matrix baselines that reached physical implementation, seven failed routing and nine missed setup after routing. The nine leading setup families span serial arithmetic (3), distributed control (3), result collection (2) and operand delivery (1). That spread supports separate optimization of compute, buffering and exchange. A reusable MAC datapath addresses only some of the measured problems. [Original failure families and archived physical evidence](../archive-20261207/failure-analysis.md) · [Seven routing recoveries and their limits](../patchup-evaluation-20261214/README.md)

### Original toy cases

| Design | Fit and unit of work | Reusable architecture and evidence |
|---|---|---|
| [toy1-d01-dot64](../../prompts/toy1-d01-dot64/request.md) | Beat · 64 pairs to one sum | Exact signed products and registered sum tree. Already passes setup in both versions, so compare area, latency or tool effort. |
| [toy1-d02-groups8x16](../../prompts/toy1-d02-groups8x16/request.md) | Beat · eight independently ready groups | One 16-pair tree and credits per group. One stalled group must leave independent groups usable. Ordinary optimization improved setup slack from −8.877 to +0.627 ns. |
| [toy1-d03-gemv32x128](../../prompts/toy1-d03-gemv32x128/request.md) | Scheduled · eight terms per row each compute step | 32 local row banks plus the vector bank drive 256 products per step, with 16 feed steps and 32 ordered outputs per job. The local banks deliver 4,224 operand bits per step including the shared vector word. The external loader is 128 bits. |
| [toy1-d04-argmax64](../../prompts/toy1-d04-argmax64/request.md) | Beat · 64 values to one value/index | Signed compare tree with lowest-index tie breaking. A positive control for the graph and a no-match control for accumulator readout. Legal setup pass in both versions. |
| [toy1-d05-dot64-500mhz](../../prompts/toy1-d05-dot64-500mhz/request.md) | Beat · 64 pairs to one sum | Same arithmetic template at a 500 MHz target. Upstream supplies 2,048 payload bits per valid input. Ordinary optimization improved setup slack from −43.624 to +0.130 ns. |
| [toy1-h01-dot96](../../prompts/toy1-h01-dot96/request.md) | Beat · 96 pairs to one sum | Non-power-of-two reduction and tag alignment. Baseline routed with +0.333 ns, and optimization stopped on budget. |
| [toy1-h02-groups6x24](../../prompts/toy1-h02-groups6x24/request.md) | Beat · six independently ready 24-pair groups | Independent elastic trees with explicit group handshakes. Suitable template check. Later architecture-only handoff, with no accepted RTL. |
| [toy1-h03-groups4x48](../../prompts/toy1-h03-groups4x48/request.md) | Beat · four independently ready 48-pair groups | Same component scaled to a wider reduction. Later architecture-only handoff, with no accepted RTL. |
| [toy1-h04-gemv48x192](../../prompts/toy1-h04-gemv48x192/request.md) | Scheduled · eight terms per row each compute step | 48 row banks drive 384 products per step, with 24 feed steps and 48 ordered outputs. Local demand is 6,272 operand bits per step including the shared vector word. Routed baseline misses setup. |
| [toy1-h05-argmax96](../../prompts/toy1-h05-argmax96/request.md) | Beat · 96 values to one value/index | Compare tree with explicit odd groups, stable tags and ties. Both recorded versions meet setup. |

### Newer mixed cases

| Design | Fit and unit of work | Reusable architecture and evidence |
|---|---|---|
| [n12-01-adaptive-fir8x32](../../prompts/novel-discovery-20261210/n12-01-adaptive-fir8x32/request.md) | Beat · eight samples and 32 coefficients to eight sums | Shift/tap buffer changes on accepted beats. Snapshot coefficients with samples and use parallel products and reduction trees. Both builds meet setup. |
| [n12-02-image-window3x3](../../prompts/novel-discovery-20261210/n12-02-image-window3x3/request.md) | Beat · one pixel input, result on valid interior windows | Two line buffers and a moving window, then a small sum tree. The 900 outputs over 1,024 inputs result from known coordinates. Round one balanced arithmetic but increased route delays. |
| [n12-03-stable-sort32](../../prompts/novel-discovery-20261210/n12-03-stable-sort32/request.md) | Beat · 32 records to 32 sorted records | Pipelined compare/exchange with original lane as the stable tie break. Hold payload and tag together across the exchange. Both builds meet setup. |
| [n12-04-compact32](../../prompts/novel-discovery-20261210/n12-04-compact32/request.md) | Beat · one 32-lane mask/data bundle to one packed bundle and count | Variable keep count inside one fixed-width output beat. Use local rank, registered stable merges and a stage boundary before global exchange. Prior unregistered grouping regressed −0.839→−2.423 ns and doubled LUT use. |
| [n12-05-packet-crc512](../../prompts/novel-discovery-20261210/n12-05-packet-crc512/request.md) | Specialized · one accepted beat updates same packet CRC | The next beat needs the previous CRC. Use a one-cycle GF(2) state update or an exact lookahead with proven throughput. Keep packet-final output buffering outside the cycle-to-cycle feedback. Both builds meet setup. |
| [n12-06-ternary-classifier128](../../prompts/novel-discovery-20261210/n12-06-ternary-classifier128/request.md) | Beat · one lookup key to one selected match in lookup phase | Parallel rule clusters and staged lowest-index priority selection. Drain pending lookups at configuration changes. Optimization improved setup slack from −1.914 to −1.105 ns. |
| [n12-07-histogram16x512](../../prompts/novel-discovery-20261210/n12-07-histogram16x512/request.md) | Specialized · 16 possibly colliding updates per beat | A FIFO and banked memory alone cannot accept arbitrary same-bin updates every clock. Combine duplicates or use lane-private counters, handle consecutive same-bin hazards, then merge and drain 512 ordered counts. Archived logic loses the histogram because of a truncated bound, so its favorable slack is invalid as a performance reference. |
| [n12-08-trellis-acs64](../../prompts/novel-discovery-20261210/n12-08-trellis-acs64/request.md) | Specialized · one trellis step with 64 new metric/decision slots | Preserve the one-step feedback on saturated add/compare/select. Extra pipeline stages in this loop need an equivalent lookahead or other valid transformation. An output queue can isolate backpressure from local state. Both versions meet setup. |
| [n12-09-check-node16x12](../../prompts/novel-discovery-20261210/n12-09-check-node16x12/request.md) | Beat · 16 independent checks × 12 finite messages | Parallel min1/min2 and sign parity with an extrinsic per-edge result. Preserve tied minima and index/parity exclusion. The prompt is a regular graph even though the case stopped before RTL on its contract. |
| [n12-10-byte-rle8](../../prompts/novel-discovery-20261210/n12-10-byte-rle8/request.md) | Specialized · one 8-byte full beat per cycle, variable encoded output | Parallel transition detection feeds a carried-run stage and a rate-aware packer. Bound the carry and final flush, including partial final beats and 255-length splits. Alternating bytes can make eight pairs per beat. Both archived versions fail legal-input behavior. |
| [n12-11-csr-spmv32x256](../../prompts/novel-discovery-20261210/n12-11-csr-spmv32x256/request.md) | Specialized · target one group of nonzero records per compute step, not one row per cycle | Row-pointer traversal, indexed vector gather with arbitrary same-bank lookups, parallel multiplication and segmented summation. Preserve empty rows, repeated columns, ordered results and the 512-cycle worst-job bound. Slack −2.785→−2.721 ns. |
| [n12-12-affine-gemm8x8](../../prompts/novel-discovery-20261210/n12-12-affine-gemm8x8/request.md) | Scheduled · one K step into an 8×8 tile | Capture affine offsets and apply signed 9-bit differences, then 64 product/accumulation lanes, add bias and drain ordered results. Round one mapped 64 DSPs instead of zero and improved slack −3.577→−2.509 ns. |

[All 12 newer design measurements](../novel-batch-review-20261212/README.md) · [Optimizer regression and RLE audit](../optimizer-regression-audit-20261212/README.md)

### Six supplemental cases

| Case | Fit and work unit | Reusable architecture and evidence |
|---|---|---|
| [C02 · 96-term scores](../../prompts/c02-upfront-bundle/request.md) | Beat · one common query plus four keys to four scores | Broadcast the query locally to four 96-product trees, preserve an atomic tag. The fixed on-chip interface provides 7,680 operand bits/cycle at full rate. Setup slack −66.312→+0.033 ns at 500 MHz with bundled guidance. |
| [C03 · feature lookup](../../prompts/c03-upfront-lookup/request.md) | Banked lookup · one query address/tag per cycle in the read phase | Quiescent load priority, local synchronous BRAM banks, then a registered return mux and an ordered response buffer. The 16,384 runtime words must survive reset and the interface caps outstanding queries at 16. Both historical versions failed synthesis size limits. This case tests the storage and exchange components with no arithmetic core. |
| [C04 · 80-term scores](../../prompts/c04-upfront-pipeline/request.md) | Beat · one common query plus two keys to two scores | Use the same exact tree component with two branches and the required bubble/tag behavior. Setup slack −54.615→+0.035 ns at 500 MHz with bundled guidance. |
| [C05 · convolution scores](../../prompts/c05-upfront-conv/request.md) | Beat · registered 7×16 patch and four runtime filters to four scores | Four exact 112-product trees. Window formation is outside the measured tile. Setup slack −4.872→+0.352 ns at 500 MHz with bundled guidance. |
| [H06 · 128-lane dot](../../prompts/h06-dot128-500mhz/request.md) | Beat · 128 signed pairs to one sum | Elastic registered reduction at the 128-DSP cap. Full-rate input is 4,096 bits/cycle of on-chip operand traffic. Both compared versions meet setup, and guided margin was smaller, +0.223→+0.076 ns. |
| [U55C native tracking](../../data/trajectories/u55c-native-tracking.json) | Scheduled · two 48×48×64 GEMMs with a native shell | The HBM mover in SLR0 sends 512-bit beats through the existing SLR1 relay to the far SLR2 engine. The scalar return is 64 bits. Focus on local PE result collection first. The run reached placement and failed routing at congestion level 7. The placed audit traced the first return register back to all 2,304 accumulators and 30,576 LUTs per engine. OOC U280 recovery does not establish a U55C route. |

The valid-only C02/C04/C05 bundles represent on-chip width. For example, driving C02 at 7,680 bits every 500 MHz cycle is **480 GB/s of local operand delivery** before tags, excluding output. Any memory-level implementation must account for reuse or demonstrate that aggregate service. [Guidance comparison evidence](../../RULESETS.md#generation-guidance-and-fixed-source-experiments) · [U55C source and checkpoint audit archive](../../data/evidence/u55c-native-tracking.zip)

## Which parts are most likely to show measurable progress

| Reusable module or optimization | Cases to use first | Numeric comparison |
|---|---|---|
| **Array-local operand banks and registered result collection** | Both tracking designs and batch‑2 stereo. Use argmax64 as a no-match control. | Use the same U280 core interface and fixed clock. Hold the PE compute and operand banks fixed to test the readout, then isolate banking separately. Record first legal routes, attempts, active tool time and wall time, setup/hold, resources, and actual cycles per compute step and response. The prior guided start routed 3 of 7, with all seven eventually routed after follow-ups. |
| **Exact registered product/reduction and compare trees** | D02 grouped dot and D05 high-clock dot, then crossover to C04 or C05 | These cases have ordinary or bundled-guidance setup improvements at fixed clocks. Compare the pre-made tree with the current generator on first-route setup, DSP/LUT/FF counts, latency, and sustained ready-sink throughput. Keep independent stalls for grouped dots. |
| **Memory layout, response credits, and local address/data paths** | C03 for banked lookup; hybrid for memory feeding arithmetic | C03 tests whether the chosen physical banking avoids the synthesis limit at all, while preserving every runtime word. Hybrid already has proof that preserved synchronous banks change mapping. Compare a readout × BRAM 2×2 at the same clock and over the same independent correctness checks. |
| **Registered routing and stable exchange** | Compaction as the clean negative result from an insufficient combinational hierarchy | Compare retained stage boundaries, critical-path depth/delay, LUT/FF growth, and cycle-level stability of the reordered payload. |
| **Full shell and bandwidth** | U55C tracking after a source-local collection passes in the engine | Same mover, relay, shell, clock and placement. Change collection in both engines, then measure legal link, path families and observed drain rate on the same result count. Shell closure and memory throughput have their own acceptance. |

A useful Architect output is a typed graph of **ports, rates, bank capacities, latency and state ownership**. Pick a checked component at each node and derive address progression, credit checks, tag/valid alignment and compatible memory widths from that graph. Start with the scheduled GEMM/GEMV and fixed-width reduction designs. Add recurrence, collision and variable-rate actors as explicit node types when their semantics and test oracles are available. The audit suggests strong reuse coverage. Only matched builds with unchanged public semantics can turn it into an improvement count.

[Reusable component pilot and matched evaluation plan](../component-pilot-20261214/README.md) · [Original path-family analysis](../archive-20261207/failure-analysis.md) · [Reduction path screen](../serial-reduction-family-20261209/README.md)
