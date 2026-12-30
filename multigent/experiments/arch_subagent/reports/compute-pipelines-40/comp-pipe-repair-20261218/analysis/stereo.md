# Batch 1 stereo | Why the registered readout routed and the accumulator clear missed timing

**Update.** [Repair 01](#repair-01-and-the-corrected-no-block-control) removed all 110 setup violations. It beat the archived target by 24 ps and the corrected no-block implementation by 9 ps. The earlier comparisons below explain what prompted the change.

**The earlier Lego r03 implementation lost 0.275 ns to the best earlier no-block build.** Their slowest paths end at different control pins on the multiply-accumulators. In the earlier build a local engine tells its accumulators whether to advance. In the Lego build one register tells part of the same engine whether to clear, across a physical die boundary. The slowest 39-sink wire takes 3.738 ns by itself. The target clock period is 4.000 ns.

The earlier +0.022 ns design also [failed an independent test of the last product](stereo-control-check/README.md). The timing loss is real, but the faster result does not establish an advantage at equal correctness.

The readout change did solve a separate problem. It let the full array route. All ten worst post-route paths in the resulting build end on accumulator reset pins, and the arithmetic is outside those paths. A useful repair keeps the working result tree and makes the job-clear decision local to the multiply-accumulators.

## Which comparison is valid?

All measurements are from Vivado 2023.2 on the standalone U280 core at 250 MHz. WNS is the smallest setup margin over timed paths. A signal that arrives 0.253 ns after its deadline gives −0.253 ns. TNS adds the negative margins at failing endpoints, taking the worst setup path per endpoint. Hold slack checks that an update does not arrive too *early*. A legal route and nonnegative setup and hold margins are required for a pass.

| Implementation | Route | WNS (ns) | TNS (ns) | Failing setup endpoints | Worst hold (ns) |
|---|---|---:|---:|---:|---:|
| [Original unaided agent, attempt 21](stereo/original/route_status.rpt) | 21,470 nets in conflict | — | — | — | — |
| [No blocks, first inspector replay, attempt 5](stereo/replay0/timing_summary.rpt) | Legal | −1.563 | −2,757.584 | 7,614 of 569,971 | +0.028 |
| [No blocks, ordinary optimization of that replay, attempt 10](stereo/replay1/timing_summary.rpt) | Legal | **+0.022** | 0 | 0 of 601,889 | +0.028 |
| [Lego r01](../../comp-pipe-20261218/runs/b0001-04-stereo/consumer-local-codex-r01/physical/pre_route_utilization.rpt) | Implementation aborted | — | — | — | — |
| [Lego r02](../../comp-pipe-20261218/runs/b0001-04-stereo/consumer-local-codex-r02/physical/route_status.rpt) | 143,046 nets in conflict | — | — | — | — |
| [Lego r03](../../comp-pipe-20261218/runs/b0001-04-stereo/consumer-local-codex-r03/physical/timing_summary.rpt) | Legal | **−0.253** | −6.245 | 110 of 679,593 | +0.019 |

The original unaided run has no usable slack. Its [timing file](stereo/original/timing.tsv) prints −3.080 ns alongside `routed_fully=0` and `routing_errors=1`. A later inspector-guided RTL rewrite made routing possible without compute blocks. Its first version is the −1.563 ns reference. The normal optimization of that revised RTL is the +0.022 ns target to beat. Lego r03 gains 1.310 ns against the first legal replay and loses 0.275 ns against its optimization. Both statements describe the same measurements.

The worst hold paths are short hand-offs between neighboring cells. In the optimized no-block design they transfer bit 7 of operand A from (22,46) to (22,47) in engine 0. In r03 they transfer bit 11 of B from (4,46) to (5,46) in engine 0. Neither design has a failing hold endpoint. Both are out-of-context builds. The scripts specify the internal clock and omit external input and output delays, so these numbers do not establish board timing.

## What the circuit computes

Each camera has its own engine. The two engines can start together. Each multiplies a 40 × 64 activation panel by a 64 × 56 weight panel. Row and column numbers below start at zero. A processing element (PE) at (r,c) keeps one 48-bit sum and performs 64 signed 16-bit multiply-adds. The DSP48E2 is the FPGA arithmetic unit that implements the multiply and the accumulated result, called P. There are 2,240 physical PEs per camera and 4,480 in the design.

A 512-bit load beat writes up to 32 separate 16-bit banks at one depth index k. During compute the 40 A banks and 56 B banks of each engine read one word per clock. A travels to the right and B travels down. The entry delays compensate for the distance each word travels, so matching values of k meet at each PE. The time at which PE (r,c) first sees data increases by r+c clocks. A start can request a new sum or accumulation into the retained sum from a prior job. After the final data drains, one addressed sum at a time can be read back as a 64-bit sign-extended word.

Three DSP controls distinguish these builds. `RSTP` synchronously zeros the P register. `CEP` enables a P update. `OPMODE` selects the arithmetic inputs, including whether the old sum participates. A separate `RSTA` clears an input register. Each has its own setup requirement. An SLR is one of the physical silicon regions in the FPGA package. Wires crossing between them use dedicated inter-die links. Two components in the same logical engine can lie in different SLRs.

[Design request](../../comp-pipe-20261218/controls/b0001-04-stereo/request.md) · [Lego engine](../../comp-pipe-20261218/runs/b0001-04-stereo/consumer-local-codex-r03/rtl/cp_p3_stereo_engine.sv) · [Skew pipeline](../../comp-pipe-20261218/runs/b0001-04-stereo/consumer-local-codex-r03/rtl/cp_systolic_skew.sv)

## No-block build before optimization

The [original selector](stereo/original/rtl/stereo_gemm_engine.sv#L264) chooses a single 48-bit word from any of 2,240 live accumulators in one combinational operation per engine. The inspector replay [collects one registered word and a matching flag per 8 × 8 tile](stereo/replay0/rtl/stereo_gemm_engine.sv#L294). There are five tile rows and seven tile columns. A second selector uses those 35 flags and words. That first registered boundary limits how far the many independent accumulator wires need to travel in one cycle.

Once this version routed, its critical path concerned the **start of a job**. A multi-camera request can be accepted only if every selected engine is idle. If camera 1 is still working and both cameras are selected, camera 0 cannot clear its old result. The top checks this rule combinationally and sends a start pulse to each selected camera. At the same clock edge, engine 0 combines the pulse with its own idle state and the requested clear bit. Every selected PE must receive the resulting decision before the edge.

```text
engine 1 controller state
    → busy[1] → all selected engines idle? → start accepted?
    → start_pulse[0] → start_fire[0] AND sum_clear[0]
    → engine 0 PE (28,27) DSP reset of P
```

The source `FSM_sequential_state_q_reg[1]` is one synthesized state bit of engine 1's controller. Its index is not a camera number or an operand index. Vivado can re-encode the four controller states. The relevant RTL operation is the decode of compute or drain as busy. The [top, lines 80–102](stereo/replay0/rtl/b0001_04_stereo_top.sv#L80), [engine, lines 104–118](stereo/replay0/rtl/stereo_gemm_engine.sv#L104) and [PE, lines 26–39](stereo/replay0/rtl/stereo_gemm_pe.sv#L26) show the dependency.

All ten [worst paths](stereo/replay0/critical_paths.rpt) have this source and end on engine 0's `RSTP`, from −1.563 to −1.476 ns. They cross SLR1 to SLR0. The worst has three lookup tables (LUTs), totaling 0.289 ns of logic including the launching register. Routing takes 5.042 ns, 94.6% of the 5.331 ns data delay. The crossing after the busy decode takes 1.990 ns. The final 29-sink reset wire takes another 2.833 ns. Arrival is 5.359 ns and the destination requires 3.796 ns, giving −1.563 ns. These ten paths sample one repeated failure mechanism. The archive does not identify the family of every one of the 7,614 failing endpoints.

## No-block build after one ordinary optimization

The agent retained the 8 × 8 readout. It added a [pending clear flip-flop followed by row clear registers](stereo/replay1/rtl/stereo_gemm_engine.sv#L118). It then changed the [PE update](stereo/replay1/rtl/stereo_gemm_pe.sv#L36) from a job reset of P to `(acc_clear ? 0 : acc_reg) + prod_ext` when valid. Global reset still clears P. The registered job decision now has time to travel before the accumulator uses it, and the previous sum can be excluded through the DSP mode input. The joint launch decision ends at registers before this distribution.

| Family in the [routed top ten](stereo/replay1/critical_paths.rpt) | Entries | Setup slack (ns) | What is on the path |
|---|---:|---:|---|
| Engine 0 state → engine 0 `CEP` | 7 | +0.022 to +0.088 | Decode compute or drain, allow one more sum update. The worst reaches (39,49). |
| Clear pending → same engine `OPMODE[4]` | 2 | +0.065 and +0.089 | Exclude prior P for a fresh sum. Engine 0 (9,16) and engine 1 (35,48) are separate endpoints. |
| Engine 0 state → engine 1 `RSTA` | 1 | +0.078 | The shared start still clears operand skew state. The path ends on the DSP A input at (38,0) and crosses SLR0 to SLR1. |

The worst enable starts at `SLICE_X126Y210` in engine 0. A 0.208 ns net reaches a single LUT2 computing busy, then a 267-sink net takes 3.403 ns to `DSP48E2_X6Y0`. There is no die crossing on this path. The logic and routing delays are 0.127 and 3.611 ns. The data arrives at 3.768 ns for a 3.790 ns deadline. **Only 22 ps remain.** A synthesis copy of a register can drive many sinks. The two clear paths have fanouts 162 and 1,344. Writing 40 identical row assignments in RTL did not ensure 40 physically independent drivers. Both clear paths nevertheless passed on this placement.

The +0.065 ns clear path has a 3.750 ns data delay, longer than the 3.738 ns worst enable path. Its destination and clock relationship give it more usable time. Ranking by slack accounts for these differences.

### A correctness issue affects how to use this reference

Both earlier routed versions went through static checks. In the optimized [BRAM read](stereo/replay1/rtl/stereo_gemm_engine.sv#L160), a rising edge issues a read and updates `a_row_rd` and `b_col_rd` after that edge. The [skew registers](stereo/replay1/rtl/stereo_gemm_engine.sv#L191) use the current `issue_read` at the same edge and therefore sample the *previous* outputs. On the last issue they sample k=62. On the next edge the k=63 outputs exist, but the controller is draining and pushes zeros. The first issue can instead sample a stale word. A [controlled simulation](stereo-control-check/README.md) confirmed this behavior in the exact optimized archive. On three successive jobs, the output that depends only on k=63 should read 35, 77 and 0. It returned 0, 35 and 77 in **both cameras**. All six k=62 controls passed. [Lego r03 returned all 12 expected values](stereo-control-check/run-lego03.log). A [diagnostic copy of the no-block replay](stereo-control-check/issue_to_reply.diff) that delayed the request bit to accompany the data [also returned all 12 values](stereo-control-check/run-delayed.log). No physical timing number follows from that simulation.

Lego r03 carries `read_valid <= reading` to qualify the matching BRAM output. Its [full-size simulation](../../comp-pipe-20261218/runs/b0001-04-stereo/consumer-local-codex-r03/functional/run.log) checked 4,491 replies, including stalls, retained sums, reset and overlap. The +0.022 ns build remains the historical physical target. It fails the arithmetic check, so matching its latency or timing by restoring its operand schedule would give the wrong sum.

## Lego implementation and its failure mechanism

The [first Lego trial](../../comp-pipe-20261218/FOLLOWUPS.md) mapped each multiply and feedback addition to two different DSPs. That used 8,960 of the device's 9,024 DSPs. The router aborted at congestion level 7. Fusing the multiply and accumulate in r02 returned the design to 4,480 DSPs, but a 16-way readout step still brought many accumulator bits to a small set of slices. Of 143,031 [identified conflicting nets](../../comp-pipe-20261218/mapping-diagnostics/b0001-04-stereo.conflicts.json), 106,657 were DSP accumulator outputs, or 74.6%.

The [r03 readout](../../comp-pipe-20261218/runs/b0001-04-stereo/consumer-local-codex-r03/rtl/cp_p3_stereo_spatial_readout.sv) takes a registered address and groups the array into 2 × 2 neighborhoods. Each stage chooses one word per group of four. The grid shrinks through 560, 140, 35, 12, 4 and 1 registered words per engine. The new arrangement [routes all 469,666 routable nets](../../comp-pipe-20261218/runs/b0001-04-stereo/consumer-local-codex-r03/physical/route_status.rpt). The cost is an increase from three to seven clocks before response valid and from five to nine clocks between scalar requests relative to r02. Both engines still complete compute in 163 clocks.

The [Lego top](../../comp-pipe-20261218/runs/b0001-04-stereo/consumer-local-codex-r03/rtl/b0001_04_stereo_top.sv#L45) retains joint launch admission. Each engine registers a one-bit pulse when a start requests a fresh sum. Its [95-bit shift register](../../comp-pipe-20261218/runs/b0001-04-stereo/consumer-local-codex-r03/rtl/cp_p3_stereo_engine.sv#L26) moves this pulse one diagonal per cycle. The [PE hookup](../../comp-pipe-20261218/runs/b0001-04-stereo/consumer-local-codex-r03/rtl/cp_p3_stereo_engine.sv#L95) connects `en` to `busy` and `clear_acc` to `clear_wave[r+c]`. In the [PE](../../comp-pipe-20261218/runs/b0001-04-stereo/consumer-local-codex-r03/rtl/cp_p3_stereo_pe.sv#L19) accumulator clear is **nested inside the busy enable**. The function that forces P to zero is consequently equivalent to `rst_ctrl || (busy && clear_wave[r+c])`.

```text
Same engine 0, two physically separated regions of the FPGA

SLR0    busy_reg_replica ─────┐
        clear_wave[56] ───────┼─ LUT3 ────────────┐
        synchronous reset ────┘                   │  3.738 ns to this sink
                                                  │  39 sinks on the net
SLR1                                              └─ PE (37,19) RSTP
```

The [worst path](../../comp-pipe-20261218/runs/b0001-04-stereo/consumer-local-codex-r03/physical/critical_paths.rpt#L16) starts at a physically replicated engine 0 busy register in `SLICE_X110Y234`. Its output drives a four-sink net taking 0.103 ns to a LUT3 in that same slice. The LUT result crosses SLR0 to SLR1 on the way to `DSP48E2_X25Y170`. Here 37+19=56. Diagonal 56 contains the 39 legal coordinates from (1,55) through (39,17). The timing report's 39 is the number of physical loads on this final wire, independent of how many copies of busy exist. The next path starts at the bit for diagonal 53 and ends at (34,19), also in engine 0. Replicating only busy would leave that second source.

| Source within engine 0 | Top-ten entries | Worst sink | Slack range (ns) | Final route to worst sink |
|---|---:|---|---:|---|
| Copies of busy | 6 | (37,19) `RSTP` | −0.253 to −0.131 | 3.738 ns, 39 sinks |
| Diagonal clear registers | 4 | (34,19) `RSTP` | −0.206 to −0.130 | 3.679 ns, 40 sinks |

Every one of these ten final wires crosses SLR0 to SLR1. Even the single-sink wire to (39,19) takes 3.560 ns. Logical fanout alone is a poor predictor here. The same control family already appears [after placement](../../comp-pipe-20261218/runs/b0001-04-stereo/consumer-local-codex-r03/physical/pre_route_critical_paths.rpt) at an estimated worst −0.031 ns. The path to (37,19) was estimated at +0.003 ns, then measured at −0.253 ns after routing.

### Where the 275 ps of lost setup margin went

| Worst setup path | Data logic (ns) | Data routing (ns) | Total data (ns) | Available after clock and pin costs (ns) | Slack (ns) |
|---|---:|---:|---:|---:|---:|
| First no-block replay, `RSTP` | 0.289 | 5.042 | 5.331 | 3.768 | −1.563 |
| Optimized no-block replay, `CEP` | 0.127 | 3.611 | 3.738 | 3.760 | +0.022 |
| Lego r03, `RSTP` | 0.180 | 3.841 | 4.021 | 3.768 | −0.253 |

The r03 control path uses 0.053 ns more logic and 0.230 ns more wire delay than the optimized no-block critical path. It has 0.008 ns more available time. Hence 0.053 + 0.230 − 0.008 = **0.275 ns** lost. The available time includes skew, uncertainty, the receiving pin's setup requirement and any inter-SLR adjustment. For r03 Vivado reports 4.049 ns of arrival time including the launch clock and 3.796 ns of required time. Subtracting data delay from 4.000 ns directly would understate the violation.

This is a comparison of two different critical paths. The precise cause of the observed miss is clear. The choice of logic, mapping and automatic placement all changed between builds, so a single pair cannot establish how much each change contributed. The [optimized no-block implementation](stereo/replay1/utilization.rpt) used 121,393 LUTs, 147,445 CLB registers and 606 inter-region links. [Lego r03](../../comp-pipe-20261218/runs/b0001-04-stereo/consumer-local-codex-r03/physical/utilization.rpt) used 80,617 LUTs, 149,596 CLB registers and 956 links. Both put 2,240 DSPs in each of SLR0 and SLR1 and used 96 block RAM tiles. Matching resource counts by region alone do not show where an engine's control registers are relative to its DSPs.

## What remains if the reset paths improve?

A [read-only Vivado query](stereo/query.tcl) of the routed r03 checkpoint ([timing report](../../comp-pipe-20261218/runs/b0001-04-stereo/consumer-local-codex-r03/physical/timing_summary.rpt), checkpoint retained locally) returned the worst setup path for each of [10,000 distinct endpoints](stereo/paths.tsv). The first path reproduces the archived −0.253 ns WNS. A separate [negative-slack report](stereo/setup_misses.rpt) contains exactly 110 distinct failing endpoints, matching the timing summary. The [classified CSV](stereo/violations.csv) lists the launching register, destination pin, delay components, fanout and crossing of each failure. The full paths show two other mechanisms missing from the standard first ten.

| Worst source for each failing endpoint | Endpoints | WNS (ns) | Physical location |
|---|---:|---:|---|
| Busy to accumulator `RSTP` | 79 | −0.253 | 65 engine 0 paths cross SLR0 to SLR1. The other 14 are within a region in engine 1. |
| Diagonal pulse to accumulator `RSTP` | 29 | −0.206 | All 29 cross SLR0 to SLR1 within engine 0. |
| Operand gate to DSP `B[15]` | 1 | −0.035 | Engine 1, PE (13,8), within one region. |
| Busy to its own next-state input | 1 | −0.027 | Engine 0, SLR1 → SLR0 → SLR1. |

Thus **108 of 110** setup misses are at accumulator reset pins. Of all 110 endpoints, 2 miss by more than 200 ps, another 16 by more than 100 through 200 ps, 30 by more than 50 through 100 ps, and 62 by up to 50 ps. Summing the printed per-endpoint values gives −6.248 ns. Vivado's summary uses internal precision and reports −6.245 ns.

The two additional failures are worth addressing in the same design review.

1. **[Operand path, −0.035 ns](stereo/setup_misses.rpt#L3451).** A synthesized flip-flop called `GEN_ENGINE_r_37` drives a 129-load wire to a LUT2 that gates the sign bit of a DSP B input. This first wire takes 2.997 ns. The LUT output takes 0.599 ns to the DSP in row 13, column 8. Total data delay is 3.765 ns, of which 3.597 ns is routing. The generic name is not proof that this is RTL row 37 or a specific RTL control bit. The destination and gate are observable. Recheck operand gating and delay alignment after the clear changes.
2. **[Busy feedback, −0.027 ns](stereo/setup_misses.rpt#L4041).** The `busy_reg_lopt_replica` output leaves SLR1, traverses the busy next-state LUT in SLR0, then returns to the same register in SLR1. [Vivado added a global buffer for the high-fanout control](../../comp-pipe-20261218/runs/b0001-04-stereo/consumer-local-codex-r03/physical/vivado.log#L33352). Its output net has 45,463 loads and takes 1.604 ns on this branch. The return wire has 16 loads and takes 1.790 ns. Total logic and wire delays are 0.257 and 3.749 ns. This is a register-to-register feedback path with one clock to finish. It is not a combinational loop. Even after clearing the accumulator reset paths, a central busy signal driving thousands of datapath controls can still limit its own update.

**Holding the route fixed**, ignoring all `RSTP` endpoints leaves −0.035 ns. Ignoring both additional failing endpoints as well leaves **+0.014 ns** on the [readout row-select path](stereo/group_readout.rpt#L16). This is still 8 ps below the historical +0.022 ns target. A registered row-address bit at level 2 selects the next word at level 3. It feeds 576 sinks, which is consistent with 12 destination words × 48 bits. Its worst branch crosses SLR0 to SLR1 in 3.741 ns. The endpoint is bit 19 of the word at (1,0) *of that tree level*, not an accumulator coordinate. The next branch reaches bit 2 at +0.023 ns. The next address path, from bit 0 of k to the B memory for column 20, has +0.030 ns. The done-to-read-address enable has +0.033 ns.

The positive margins are close enough to matter. There are 46 more `RSTP` endpoints with slack between zero and +0.022 ns, in addition to the +0.014 ns readout endpoint. By contrast the queried [DSP P enable](stereo/group_cep.rpt) and [DSP A/B enables](stereo/group_operand_ce.rpt) had worst margins of +1.025 and +1.075 ns. The `busy` signal is problematic in the clear logic and its own feedback even though these enable pins pass comfortably. These rankings describe the existing physical solution. Changing the RTL can move the other paths, and another path to the same pin can emerge after its worst source changes.

## What the agent should change

**Trigger.** On a routed systolic array, group the worst paths by destination pin and trace what controls that pin. When many paths run through a LUT combining a job clear with a shared run enable and the last branch crosses regions, inspect the data schedule before adding registers. Check all failing endpoints to catch secondary paths. Check the best earlier *optimized* score as well as the first legal score.

**Repair the schedule and the control together.**

- For this implementation a fresh launch at clock T injects a one-cycle pulse. A PE at diagonal d = r+c sees the clear at T+1+d. Its first product arrives at T+2+d and its final one at T+65+d. The furthest diagonal is 94, so the last product arrives at T+159, before completion at T+163. Every job-clear pulse occurs while busy. Reset separately cancels outstanding pulses. One safe simplification under those conditions is to give accumulator clear priority over the run enable so that busy disappears from the reset decision.
- The skew pipeline already outputs zeros outside the valid window. After proving reset flushes all in-flight operands, the agent can advance the forwarding registers continuously and use zero products for padding. This removes the central run enable from a large fraction of the datapath. Keep the controller's busy state for public scheduling. Keep the old sum on a retain request. If using a mode-select update of the form `(fresh_here ? 0 : P) + A*B`, align it with the first product or a *proven* zero immediately before it. A late pulse drops a product. Clearing too early can destroy a previous result that was read on the same edge as a new start.
- If a shared diagonal wire remains critical, pipeline the clear event along spatial neighbors using their existing one-cycle separation. Distinguish independent local driver registers from identical assignments that synthesis may merge. If the row selector becomes limiting, distribute the registered select with the child words at the same logical tree level and check the placed copies. Preserve the working 2 × 2 gather and the one-response reservation.

**Acceptance.** Recheck 4,480 fused DSPs and both engines at full size, k=63, fresh and retained sums, mid-job reset, backpressure and same-edge previous-result read plus restart. Require a legal route, hold at least zero and setup **above +0.022 ns** at the same 4.000 ns clock to beat the archived physical score. A nonnegative setup below that mark closes timing but does not win this comparison. A pass on the archived arithmetic test remains a separate requirement.

### Reproducible evidence

The no-block extracts are from [the unaided archive](../../../../data/evidence/b0001-04-stereo.zip) under `synthesis/av2-r3-p0-v0-attempt21` and [the inspector archive](../../../../data/evidence/inspector-b0001-04-stereo.zip) under `synthesis/av2-r1-p0-v0-attempt5` and `synthesis/av2-r1-p1-v0-attempt10`. The [checkpoint query log](stereo/query.log), [classifier](stereo/classify.py) and [raw timing paths](stereo/paths.tsv) preserve the extra analysis. The query reopened the routed checkpoint without rerunning placement or routing.


## Repair 01 and the corrected no-block control

**Stereo now meets timing with 46 ps of setup margin.** The corrected no-block implementation meets timing with 37 ps. The difference is a 9 ps win for the repaired Lego version on these two placements. This is a much smaller effect than the 299 ps gain over Lego r03. The strongest evidence here is that the repaired grid eliminates the earlier setup violations while preserving the tested computation.

| Implementation | Setup (ns) | Hold (ns) | Setup violations | Worst family | Scalar response |
|---|---:|---:|---:|---|---:|
| [No-block optimized archive](stereo/replay1/timing_summary.rpt) | +0.022 | +0.028 | 0 of 601,889 | Enable accumulation | 2 cycles, wrong final term |
| [No-block with read-valid correction](../control-checks/b0001-04-stereo/delayed/physical/timing_summary.rpt) | +0.037 | +0.027 | 0 of 602,466 | Accumulator mode | 2 cycles |
| [Lego r03](../../comp-pipe-20261218/runs/b0001-04-stereo/consumer-local-codex-r03/physical/timing_summary.rpt) | −0.253 | +0.019 | 110 of 679,593 | Accumulator reset | 7 cycles |
| [Lego repair 01](../runs/b0001-04-stereo/repair-01/physical/timing_summary.rpt) | **+0.046** | +0.011 | 0 of 588,657 | Registered read address | 7 cycles |

### What changed in the no-block control

The [one-bit correction](stereo-control-check/issue_to_reply.diff) makes the data-valid signal follow the request by one edge. The physical RTL matches the diagnostic RTL byte for byte. The [full-array checker](../control-checks/b0001-04-stereo/delayed/functional/run.log) checked 4,491 replies, including stalls, overlap, reset and accumulation. The correction moved timing by 15 ps relative to the archive. It does not follow that inserting this register directly accelerated the original enable path. Vivado placed and routed the design again.

Eight entries in the [new top ten](../control-checks/b0001-04-stereo/delayed/physical/critical_paths.rpt) run from a pending clear bit to the DSP operation selector, with slacks from +0.037 to +0.079 ns. The remaining two are engine 0 compute-state decodes driving accumulator enables at +0.074 ns. On the worst path, engine 1's pending clear bit decides whether PE (2,1) adds the previous sum or starts with zero. That decision ends at bit 4 of the DSP's mode selector, called OPMODE. Vivado has absorbed the row-level control into the DSP path. The mapped wire drives 1,536 loads. There is no intervening lookup table. A 0.079 ns register delay and 3.698 ns wire delay give 3.777 ns total. After launch clock delay, data arrives at 3.807 ns, against a 3.844 ns deadline.

### What changed in the Lego implementation

[The new engine](../runs/b0001-04-stereo/repair-01/rtl/cp_wave_stereo_engine.sv) still checks busy before accepting commands. The important change is where that signal stops. The [PE](../runs/b0001-04-stereo/repair-01/rtl/cp_wave_mac.sv) has no busy or global reset input. It advances A and B and accumulates a product every clock unless its one local, registered clear bit is high. The skew network already injects zeros when inactive. At a normal launch the previous grid has fully drained, so the old sum survives a request to accumulate. On reset, the reference to the old result is invalidated and the next launch forces a clear wave, regardless of the incoming mode. Old products still in flight cannot corrupt that first valid sum because the clear reaches each cell one edge ahead of its first new product. The diagonal register allows synthesis to duplicate control drivers with a requested fanout limit of six. This hint is not evidence of the actual fanout.

The [repaired grid](../runs/b0001-04-stereo/repair-01/functional/run.log) passed the same full-size test. The [last-term test](stereo-tail-repair01/run-repair.log) passed all 12 checks. The two arrays retain 4,480 DSPs, 96 block RAM tiles and 163 compute cycles. The physical scripts differ only in the RTL list. Both issue the same synthesis, placement, physical optimization and routing commands, including the same post-synthesis DSP count check. There are no timing exceptions or fixed placement regions.

| New Lego family in the [ten slowest paths](../runs/b0001-04-stereo/repair-01/physical/critical_paths.rpt) | Count | Slack (ns) | Meaning |
|---|---:|---:|---|
| Engine 1 column address to next address register | 1 | +0.046 | Pass the next column selection bit along with the selected data |
| Engine 1 row or column address to first-level word | 7 | +0.083 to +0.091 | Select one of the four neighboring PE outputs before capturing a 48-bit word |
| Engine 0 column address to second-level word | 2 | +0.087 to +0.090 | Choose between four already registered words |

The address path now sets the limit. For example, a request for column 19 first uses bit 0 to choose the right half of a two-column pair. The next level needs the old bit 1 to select one of two such pairs. The hardware passes the remaining address bits down the tree with the result. That is why the critical path goes from `linear.col_q_reg[1]` to a copy of `bits_left_reg[0]`. The receiver is a register carrying **part of the address**, not the chosen accumulator. The register-to-register path contains zero logic levels. Its 39-load net crosses SLR2 to SLR1 and takes 3.853 ns, or 98% of the 3.932 ns data path. Including the launch clock, data reaches the receiver at 3.961 ns for a 4.007 ns deadline.

The new worst path is actually 155 ps longer than the corrected no-block path. Its receiving flip-flop and clock relationship give it 164 ps more usable time than the DSP mode input. The balance is the observed 9 ps advantage. In the opposite direction, the worst hold margin shrank by 16 ps, to 11 ps. It now involves a forwarded B operand entering a five-position shift register. No hold endpoints fail. Both implementations have zero total negative setup and hold slack.

### Cost and interpretation

| Routed metric | Corrected no-block | Lego r03 | Repaired Lego |
|---|---:|---:|---:|
| LUTs | 120,305 | 80,617 | 78,682 |
| Registers | 147,734 | 149,596 | 147,990 |
| Inter-region links | 777 | 956 | 2,164 |
| Vivado default-activity power estimate | 11.769 W | 18.773 W | 19.547 W |

The repair uses 41,623 fewer LUTs, about 34.6% less than the corrected control. It adds 256 registers and five clocks of scalar latency. The single-request protocol means one result request every nine clocks at best versus four for the control. Both take 163 compute clocks. Neither timing closure nor the LUT benefit establishes faster readback. More wires now cross regions overall, even though the original DSP reset timing failure disappeared. The number of links by itself is a poor predictor of worst-path delay.

The [no-block power report](../control-checks/b0001-04-stereo/delayed/physical/power.rpt) and [Lego power report](../runs/b0001-04-stereo/repair-01/physical/power.rpt) assume default switching activity. The 7.778 W difference includes 4.076 W more estimated signal power and 2.313 W more estimated DSP power. Removing clock enables can change switching activity. These estimates do not measure power under an identical workload. Compare both designs with the same switching traces before claiming a power advantage or penalty.

[No-block utilization](../control-checks/b0001-04-stereo/delayed/physical/utilization.rpt) · [Lego utilization](../runs/b0001-04-stereo/repair-01/physical/utilization.rpt) · [No-block route](../control-checks/b0001-04-stereo/delayed/physical/route_status.rpt) · [Lego route](../runs/b0001-04-stereo/repair-01/physical/route_status.rpt)

### Checkpoint evidence that the repair addressed the intended circuit

The [final read-only timing query](../final_query.tcl) reopened both fresh checkpoints. The [corrected no-block list](stereo-delayed/paths.tsv) has 29 distinct endpoints with less than 0.100 ns setup slack. All 29 are DSP control pins, 15 on the arithmetic mode selector and 14 on the P register enable. The [Lego list](stereo-repair01/paths.tsv) has 20 such endpoints. Nineteen are in the readout and one is an address pin on a B operand memory. Each list uses the worst path to each endpoint, so a pin is counted once.

| Query on the repaired Lego checkpoint | Worst setup (ns) | Signal and physical meaning |
|---|---:|---|
| [Result selection](stereo-repair01/readout.rpt) | +0.046 | Transfer the column address to the next selection stage |
| [Operand memory inputs](stereo-repair01/to_memory.rpt) | +0.097 | Bit zero of the depth counter drives the B memory for column 45 in engine 0 |
| [Engine busy outputs](stereo-repair01/control.rpt) | +0.144 | Control the A memory for row 39 in engine 0 |
| [Accumulator reset](stereo-repair01/rstp.rpt) | +0.152 | A replicated diagonal-40 clear reaches engine 1, row 39, column 1 |
| [DSP operand inputs](stereo-repair01/data.rpt) | +0.240 | Forward a signed A operand in row 4 of engine 1 |

The worst reset wire now has four loads, down from 39 on the earlier worst reset wire. It still crosses a region boundary, from SLR1 to SLR2, and still takes 3.537 ns. The earlier lookup table and busy input on that path disappeared. Accumulator reset slack rose from −0.253 to +0.152 ns, a **405 ps improvement in that path family**. Vivado found no timed paths to the P enable or operation selector in the repaired grid. The grid no longer needs either dynamic input to qualify its usual per-clock accumulation. The [new timing query log](stereo-repair01/query.out) and [corrected control log](stereo-delayed/query.out) record the pin groups and their start and end points.

If a future build needs more margin, the next experiment should distribute local copies of the registered read coordinate with the child words. Preserve the snapshot time relative to a new launch. A further change to accumulator clear alone cannot improve the current limiting path.
