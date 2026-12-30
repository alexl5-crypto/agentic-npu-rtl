# Ten workloads with weak worst-slack results after optimization

December 15, 2026

**Five archived designs lost or held worst setup slack after one optimization round.** I selected all five and added the **five smallest WNS gains among designs that still missed setup**. The ten therefore include four regressions, one exact tie and five partial gains. This gives coverage of stream processing, compare/reduction control, matrix pipelines and sparse memory access. Two-tower and attention, in particular, removed many failing endpoints despite a modest gain in the worst path.

I screened the same 48-case inventory used in the streaming-graph audit. Twenty-eight cases have an archived baseline and one ordinary optimization with two legally routed, source-bound results. Of these, **23 improved WNS, one tied and four regressed**. The five supplemental guidance benchmarks compare different generation or guidance arms, and the supplemental U55C shell lacks a routed pair. Batch‑1 GRU uses the complete inspector replay as its lineage. Iteration 0 is that replay's routed baseline, after its initial readout repair. Iteration 1 is its ordinary report-driven PPA optimization. [Inventory](../../../../../DESIGN_STATUS_20261214.md) · [48-case scope](../stream-graph-fit-20261215/README.md)

For each case I checked the actual input RTL, the baseline-bound optimizer plan, the generated RTL diff and the two routed `critical_paths.rpt` reports. Device, target period, clock port, thread count and archived constraint inputs match within each pair. The 20 reports contribute **200 sampled setup paths**, with ten per implementation. Several paths can be bits of one bus or one physical net. **WNS** is the worst setup slack. **TNS** sums negative slack over failing setup endpoints. A less-negative number is better for both. All twenty routed results also have nonnegative reported hold slack. The archived flow used static checks, and the separate RLE simulation demonstrates functional failures in both versions. [Dataset and scoring](../../DATASET.md) · [RLE directed check](../optimizer-regression-audit-20261212/rle-directed-result.json)

## Results at a glance

| Design | Target | WNS0 → WNS1 (ns) | Δ WNS | Worst path family, iteration 0 → 1 | Failing setup endpoints |
|---|---:|---:|---:|---|---:|
| Stable compaction | 400 MHz | −0.839 → −2.423 | **−1.584** | Input keep mask → packed-data register in both | 1,027 → 1,435 |
| Argmax64 | 300 MHz | +1.181 → +0.924 | **−0.257** | FIFO pressure → tree payload enable becomes final-stage valid → tree payload enable | 0 → 0 |
| Byte RLE | 350 MHz | −3.324 → −3.510 | **−0.186** | Carried run → pair packer becomes input byte count → pair FIFO write data | 906 → 774 |
| Image window | 400 MHz | −0.183 → −0.279 | **−0.096** | Column address → line-buffer select and sum → output port in both | 8 → 7 |
| Batch‑1 GRU | 250 MHz | −1.292 → −1.292 | **0.000** | Cross-SLR BRAM → first product DSP. Exact same paths. | 221,372 → 221,372 |
| Batch‑1 QKV | 250 MHz | −0.523 → −0.490 | **+0.033** | PE accumulator → wide addressed result register in both | 3,907 → 3,528 |
| CSR SpMV | 300 MHz | −2.785 → −2.721 | **+0.064** | Vector lookup → row-result RAM becomes row-end control → dependent gather and accumulator | 96 → 48 |
| Batch‑2 LSTM | 275 MHz | −1.096 → −0.835 | **+0.261** | Indexed row result → top response becomes vector BRAM → first product DSP | 189,255 → 186,554 |
| Batch‑1 two-tower | 225 MHz | −0.553 → −0.188 | **+0.365** | Vector BRAM → registered product becomes vector BRAM → DSP operand input | 218,526 → 2,435 |
| Batch‑1 attention | 300 MHz | −0.986 → −0.505 | **+0.481** | Cross-engine response control → request enable becomes busy/load control → BRAM enable | 111,375 → 39,991 |

The tables below give example endpoint pins from the worst path in each report. Logic and route delay are in ns. Launch type, timing requirement, skew and setup cost can differ between the two reported worst paths. Compare the WNS values for the actual deadline comparison.

## 1. Stable compaction · global placement remained in one cycle

The design takes a 32-lane beat and a keep mask. Surviving lanes must move to the front in their original order. The mask therefore controls the destination of many payload bits.

| Iteration | Worst path | Logic + route | Levels | Sampled family |
|---|---|---:|---:|---|
| 0 | `in_keep[6]` → `out_data_reg_reg[7]/D` | 0.912 + 2.088 | 9 | 10/10 keep to data register |
| 1 | `in_keep[13]` → `out_data_reg_reg[334]/D` | 1.082 + 3.501 | 13 | 10/10 keep to data register |

The plan called for four local eight-lane compactors, group prefix counts and final placement. It kept the frozen exact one-cycle retirement. The generator computed local destinations with running indices and then used `compact_data_comb[dst_lane*LANE_WIDTH_BITS +: LANE_WIDTH_BITS]` to scatter into a shared vector. A mask bit can still affect local rank, offsets and global placement before the sole output register. LUTs rose **12,043 → 24,979**, while FFs held at **1,047**. The routing portion of the leading path alone grew **1.413 ns**. TNS worsened **−614.966 → −2353.625 ns**. The public prompt's 24-cycle bound leaves room for a reviewed local-rank and bounded-merge pipeline. [Exact source diff and timing reports](../optimizer-regression-audit-20261212/evidence.zip)

## 2. Argmax64 · local enable names shared one physical control

The pipelined signed compare tree selects a maximum and its index. A FIFO holds winners. Backpressure from the output can stall tree payload registers across several stages.

| Iteration | Worst path | Logic + route | Levels | Sampled family |
|---|---|---:|---:|---|
| 0 | `u_rv_result_fifo/count_reg[4]/C` → `u_argmax64_core/s4_data_reg[0][val][3]/CE` | 0.167 + 1.781 | 1 | 10/10 tree payload enables, nine launched by final-stage valid |
| 1 | `u_argmax64_core/s6_valid_reg/C` → `u_argmax64_core/s1_data_reg[8][val][12]/CE` | 0.129 + 2.076 | 1 | Six final-valid and four reset launches into payload enables |

The optimizer asked for local registered control. The generator split code into stage blocks and introduced `en_root`, group and stage aliases of `!stall_in`. The underlying stall still depends on a valid winner and FIFO readiness, and the new signals are combinational aliases. The worst path still sees a **1,160-sink enable net**. Its routed delay grew even as logic fell. The logic resource totals stayed at **2,120 LUTs and 2,208 FFs**. Both designs meet setup, so this is lost margin on a passing design. A registered ready cut or a credit-backed tree changes the actual stall dependence and would require a capacity and ordering check. [Exact plan, RTL and both builds](../../data/evidence/toy1-d04-argmax64.zip)

## 3. Byte RLE · the run-update loop still drives packing and readiness

An accepted beat has up to eight bytes. Each byte can extend the current run or close it and emit a pair. The encoder carries the pending run across beats and must pack a data-dependent number of pairs into its FIFO.

| Iteration | Worst path | Logic + route | Levels | Sampled family |
|---|---|---:|---:|---|
| 0 | `u_rle8_core/run_value_q_reg[6]/C` → `packer_pairs_q_reg[67]/R` | 2.191 + 3.771 | 24 | All ten launch from carried run value, seven to packer and three to FIFO data |
| 1 | `in_count[1]` → `u_rle8_core/fifo_pairs_mem_reg_0_15_112_125/RAMF_D1/I` | 2.378 + 3.566 | 26 | 10/10 input byte count to distributed FIFO write data |

The plan asked for bounded counts and a ready decision based on capacity rather than the pair datapath. The new RTL guarded destinations and renamed count intermediates, while the serial `sim_run_*` loop still produces the emitted count used by `input_feasible`, readiness and the write mux. Composition of the run update, count logic and packing therefore still leads the report. The baseline endpoint's `/R` pin implements a mapped control term and the path launches from the run value. The round-one port launch consumes a different timing budget, so raw data delay falls **0.018 ns** while WNS loses **0.186 ns**. TNS improves **−2597.523 → −2393.881 ns**, on RTL that has a confirmed functional defect. The directed test finds malformed partial-final counts in the baseline and permanent rejection of the same legal input in the rewrite. The frozen last-beat deadline is three cycles versus the public 64. A staged run detector, explicit carried-run boundary and credit-backed packer need the correct partial-final oracle first. [Exact reports and directed simulation](../optimizer-regression-audit-20261212/README.md)

## 4. Image window · the adder improved while its wiring got longer

The 3×3 sum uses line buffers and horizontal history. The current column selects stored pixels. On the ready-sink fast path the candidate sum reaches the output directly. The hold register captures a pending result on a stall.

| Iteration | Worst path | Logic + route | Levels | Sampled family |
|---|---|---:|---:|---|
| 0 | `in_col_reg[1]/C` → `out_sum[11]` | 0.941 + 1.327 | 7 | Nine to output sum, one to held sum |
| 1 | Same endpoints | 0.796 + 1.569 | 8 | 10/10 column/line buffer to output sum |

The optimizer requested three row partial sums followed by a balanced final addition. The generator emitted that arithmetic and separated valid control, yielding **0.145 ns** less logic delay and **14 fewer LUTs**. The critical path still crosses address selection, read, sum and the output mux in one cycle. Its **0.242 ns** of added wire delay outweighed the faster logic. This pair measures a placement and mapping change. A repeatable effect across implementations remains unmeasured. The architecture freezes final retirement with the 1,024th accepted pixel. The original prompt allows 1,100 clocks under ready-sink conditions, which gives a reviewed pipeline cut room to trade a few cycles for a shorter path. [Exact source diff and timing reports](../optimizer-regression-audit-20261212/evidence.zip)

## 5. Batch‑1 GRU · identical BRAM-to-DSP path after a wiring refactor

This design contains three concurrent GEMVs. In the measured inspector replay, staged accumulator readout had already supplied a legal route. The remaining critical path is in operand delivery for the first product stage of a row.

| Iteration | Worst path | Logic + route | Levels | Sampled family |
|---|---|---:|---:|---|
| 0 | Engine 1 `g_row[0].u_wbank/...mem_reg_1/CLKARDCLK` → `g_row[81].u_dot/p0_reg[5]/DSP_OUTPUT_INST/ALU_OUT[20]` | 2.242 + 2.990 | 5 | 10/10 bits of the same BRAM-to-product path |
| 1 | Same launch, destination, cells and route delay | 2.242 + 2.990 | 5 | Same ten paths |

The planner saw the synthesized BRAM source, its **1,440 sinks** and an **SLR1→SLR2** crossing. It recommended local weight wiring. The generator replaced the packed `weight_word[r]` with a generate-local `weight_word_row`, between the same logical bank and dot-product port. Each baseline row already used its own constant-index slice. The shared vector path and DSP input staging stayed as before. Vivado produced the same critical path report apart from the date, the same resource totals and the same **−152,261.562 ns TNS**. The post-mapping source name establishes where the path launches. Its inferred BRAM sharing and exact operand ownership require pin tracing before choosing which read path to replicate or register. A scope-name change by itself leaves those physical choices to synthesis. [Plan, source and exact replay reports](../../data/evidence/inspector-b0001-06-gru.zip)

## 6. Batch‑1 QKV · grouped selectors still terminate at one register

Three 32×48 systolic arrays supply independent Q, K and V projection results. Each engine's read request selects one of 1,536 PE accumulator words.

| Iteration | Worst path | Logic + route | Levels | Sampled family |
|---|---|---:|---:|---|
| 0 | Engine 0 PE `[1][32].acc_out_reg/DSP_OUTPUT_INST/CLK` → `read_data_reg[1]/D` | 0.653 + 3.817 | 7 | 10/10 PE accumulator to result register |
| 1 | Engine 0 PE `[14][24].acc_out_reg/DSP_OUTPUT_INST/CLK` → `read_data_reg[17]/D` | 0.911 + 3.530 | 7 | 10/10 same family |

The plan correctly located the wide result mux and asked for local groups while preserving the frozen two-cycle response. The generated `col_local_sel`, `row_group_sel` and `col_group_sel` are all combinational. They express groups of eight columns and four rows, but the first registered result still sits after collection across the engine. The reported wire delay falls **0.287 ns** as logic rises **0.258 ns**. LUTs rise **69,708 → 101,185** with the same 4,608 DSPs. The modest gain comes with substantially more fabric. A true staged collection tree would need an externally compatible response schedule and an independent check that accepted coordinates and returned data correspond, including consecutive distinct reads. [Exact plan, RTL and both builds](../../data/evidence/b0001-01-qkv.zip)

## 7. CSR SpMV · the final write was staged, exposing the gather feedback

Each row sums product terms selected by runtime sparse records. A nonzero record supplies a column, that column selects the vector element, and the product contributes to the row sum. Empty rows and repeated indices are legal. The job deadline is 512 clocks for a full input with a ready sink.

| Iteration | Worst path | Logic + route | Levels | Sampled family |
|---|---|---:|---:|---|
| 0 | `u_cfg_store/x_mem2_reg_0_63_7_13/RAMB/CLK` → `result_row_buffer.../I` | 4.442 + 1.448 | 19 | 10/10 vector LUTRAM through multiply/sum to row-result RAM |
| 1 | `u_spmv_engine/row_end_ptr_r_reg[2]/C` → `row_accum_r_reg[46]/D` | 3.146 + 2.788 | 27 | 10/10 row bound through gather and arithmetic to accumulator |

The generator implemented the requested `row_finalize_pending_r` and writes results from the registered `row_accum_r` instead of `accum_next`. It removed the long arithmetic-to-output-write cone from the top ten. The new worst path still combines row-end and lane selection, the dependent nonzero-column and vector reads, multiplication and accumulation in one cycle. WNS gains **0.064 ns** and TNS improves **−242.833 → −122.176 ns**. The structural improvement is real. The next limiting stage requires aligned row/valid metadata across a registered gather and a schedule that proves the original worst-case job deadline. [Exact plan, RTL and both builds](../novel-discovery-20261210/n12-11-csr-spmv32x256.zip)

## 8. Batch‑2 LSTM · readout improved, with BRAM delivery next

Four row-parallel projection engines consume vector words from memory. They retain row accumulators. The result interface selects a row and one of four engines.

| Iteration | Worst path | Logic + route | Levels | Sampled family |
|---|---|---:|---:|---|
| 0 | Engine 0 `row_accum_reg[6][43]/C` → top `resp_p0_reg[43]/D` | 0.590 + 4.120 | 5 | Nine indexed readout paths, one vector BRAM to DSP |
| 1 | `g_vec_bank[0].vec_mem_reg_2/CLKARDCLK` → engine 0 `p_0_out__140/DSP_OUTPUT_INST/ALU_OUT[19]` | 2.242 + 2.176 | 5 | 10/10 bits from one vector BRAM-to-DSP path |

The baseline gathers by row and engine before the top response capture. The generator uses the existing response slots differently. It samples the candidate 48-bit word from each engine and the accepted engine ID into `resp_accum0` and `resp_eng0`, then selects and sign-extends in the next slot. The old report already had a vector-read-to-DSP path at **−1.039 ns**. The new worst stage still puts a **960-sink** BRAM data net and five DSP logic levels in the same cycle. The engine compute is byte-identical across the two implementations. Fixing the readout made room to see an existing operand-feed problem, with WNS improving **0.261 ns**. [Exact plan, RTL and both builds](../../data/evidence/b0002-07-lstm.zip)

## 9. Batch‑1 two-tower · the multiply moved, while the broadcast stayed

Two separate resident-weight matrix-vector projections distribute vector operands to many physical row MACs. Each row consumes a shared vector word and its own weight word.

| Iteration | Worst path | Logic + route | Levels | Sampled family |
|---|---|---:|---:|---|
| 0 | Engine 1 `vector_mem_reg_0/CLKARDCLK` → row 35 `prod_s0_reg[2]/DSP_OUTPUT_INST/ALU_OUT[10]` | 2.231 + 2.713 | 5 | 10/10 vector BRAM through product DSP |
| 1 | Engine 0 `vector_mem_reg_0/CLKARDCLK` → row 59 `sum_s2_reg[1]/DSP_A_B_DATA_INST/A[15]` | 0.837 + 3.456 | 0 | 10/10 vector BRAM to DSP operand input |

The generator registers vector and weight operands before the multiply and grows the aligned valid pipeline from five to six slots. The new worst path ends at the operand stage. The broadcast itself remains long. The worst reported vector net has **1,920 sinks** and consumes **3.456 ns** with zero intervening combinational levels. TNS improves **−58,831.977 → −100.309 ns**, and failing endpoints fall **218,526 → 2,435**. A later locality change would have to divide the physical vector feed among row groups and preserve word/valid alignment. The gain in coverage makes this a case of residual timing risk after a successful structural cut. [Exact plan, RTL and both builds](../../data/evidence/b0001-09-two-tower.zip)

## 10. Batch‑1 attention · response control improved and load control took over

This is four concurrent systolic score generators. A shared request interface routes one request to its selected engine. Separate bank-loading control distributes accepted commands into operand memories.

| Iteration | Worst path | Logic + route | Levels | Sampled family |
|---|---|---:|---:|---|
| 0 | Engine 0 `rsp_timer_reg[1]/C` → engine 1 `req_data_latched_reg[38]/CE` | 0.376 + 3.837 | 4 | 10/10 cross-engine response state to another engine's request capture enable |
| 1 | Engine 2 busy-register replica → engine 2 B-column-9 BRAM `ENBWREN` | 0.305 + 3.161 | 3 | Seven busy to bank write enable, three busy to PE DSP state |

In the baseline, the selected ready mux helps generate the common request-accept signal. That signal feeds engine-local valid, creating a physical path between unrelated engines. The optimizer requested one-hot dispatch and local handshake qualification. The candidate gives each engine selected request valid, uses the engine's slot state to qualify its own accept and tracks pending response identity. The old family disappears from the sampled paths. Shared load acceptance still depends on the selected engine's busy/ready and feeds write enables through the common load branch. The path spends **91.2%** of its data delay on wires and crosses SLRs. TNS improves **−32,974.965 → −5,592.240 ns**. Stage-local accepted load commands would address the remaining control cone, with address and data carried together. [Exact plan, RTL and both builds](../../data/evidence/b0001-02-attention.zip)

## What this says about the proposed streaming architecture

**Source hierarchy by itself is weak evidence of a physical cut.** GRU gives an exact no-op after mapping. Argmax aliases the same stall. QKV and compaction split combinational selection but retain its full span before a register. A reusable component should specify the real register boundaries, the bounded fan-in or fanout at each boundary, and the contract for data and valid there.

**The next worst family can dominate WNS after a successful local change.** Attention improves request dispatch and reveals shared load gating. LSTM improves readout and reveals vector delivery. CSR moves the result write out of the arithmetic cycle and reveals the dependent gather. Two-tower splits the multiply off its feed and exposes the broadcast by itself. These four suggest measuring compute, address/data delivery, result exchange, and control as separate stages, with TNS and failing endpoints beside WNS. [Streaming architecture audit](../stream-graph-fit-20261215/README.md) · [Reusable-component comparison plan](../component-pilot-20261214/README.md)

## Reopening the exact two iterations

Each row identifies the directory within its linked evidence ZIP. Original-case directories start with `synthesis/`, as do the four mixed cases. Each directory contains the implemented RTL and the routed path and timing-summary reports. Each ZIP has the matching `optimization/plan-p0.json`.

| Case | Evidence archive | Iteration 0 | Iteration 1 |
|---|---|---|---|
| Stable compaction | [ZIP](../novel-metadata-recovery-20261210/meta-r1-n12-04-compact32.zip) | `av1-r0-p0-v0-attempt5` | `av1-r0-p1-v0-attempt10` |
| Argmax64 | [ZIP](../../data/evidence/toy1-d04-argmax64.zip) | `av2-r0-p0-v0-attempt6` | `av2-r0-p1-v0-attempt10` |
| Byte RLE | [ZIP](../novel-metadata-recovery-20261210/meta-r1-n12-10-byte-rle8.zip) | `av2-r0-p0-v0-attempt7` | `av2-r0-p1-v0-attempt12` |
| Image window | [ZIP](../novel-metadata-recovery-20261210/meta-r1-n12-02-image-window3x3.zip) | `av1-r0-p0-v0-attempt5` | `av1-r0-p1-v0-attempt10` |
| Batch‑1 GRU | [ZIP](../../data/evidence/inspector-b0001-06-gru.zip) | `av3-r1-p0-v0-attempt5` | `av3-r1-p1-v0-attempt10` |
| Batch‑1 QKV | [ZIP](../../data/evidence/b0001-01-qkv.zip) | `av2-r1-p0-v0-attempt10` | `av2-r1-p1-v0-attempt15` |
| CSR SpMV | [ZIP](../novel-discovery-20261210/n12-11-csr-spmv32x256.zip) | `av1-r1-p0-v0-attempt10` | `av1-r1-p1-v0-attempt15` |
| Batch‑2 LSTM | [ZIP](../../data/evidence/b0002-07-lstm.zip) | `av2-r0-p0-v0-attempt8` | `av2-r0-p1-v0-attempt12` |
| Batch‑1 two-tower | [ZIP](../../data/evidence/b0001-09-two-tower.zip) | `av2-r0-p0-v0-attempt9` | `av2-r0-p1-v0-attempt13` |
| Batch‑1 attention | [ZIP](../../data/evidence/b0001-02-attention.zip) | `av4-r0-p0-v0-attempt10` | `av4-r0-p1-v0-attempt15` |
