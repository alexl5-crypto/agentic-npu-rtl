# Why Batch 2 tracking lost slack

Two 48×48 arrays run independent 96-term dot products at 225 MHz. All 4,608 accumulators retain signed 48-bit results. Software reads one coordinate in one array at a time. The scalar port is small, but every possible source needs a way to send its word to that port.

## What the measured paths do

| Build | Worst setup, ns | Data delay, ns | Wiring, ns | Main path |
|---|---:|---:|---:|---|
| [Archived inspector](../../controls/b0002-05-tracking/critical_paths.rpt) | −0.195 | 4.622 | 4.012 | Engine 1, low row bit into the local 4×4 result mux |
| [First Lego build](lego-r01/physical/critical_paths.rpt) | −1.316 | 5.740 | 5.510 | Engine 0, low row bit into a 2×2 result mux |
| [Batch 1 Lego, K=64](../b0001-05-tracking/lego-r01/physical/critical_paths.rpt) | +0.061 | 4.364 | 4.187 | Engine 0, replicated low column bit into a 2×2 result mux |

The archive's value is a historical threshold. Its [operand and read bugs](../../diagnostics/b0002-05-tracking/README.md) make the [corrected control](control-fixed) the appropriate functional comparison.

The first version cut the logic in the first register-to-register path from 0.610 ns to 0.230 ns by selecting among four inputs instead of sixteen. It added 1.498 ns of wiring. Each of the 24×24 leaves needs the low bit of the row and the low bit of the column for each of 48 output bits. One address register in engine 0 drove all **27,648** inputs. The worst net took 5.451 ns crossing SLR1 to SLR2, already longer than the entire 4.444 ns period. One LUT chose bit 46 of a result from rows 32–33 and columns 28–29. All ten sampled paths are variants of this readout selection. The [summary](lego-r01/physical/timing_summary.rpt) reports 15,428 failing setup endpoints and −3,839.581 ns total negative slack. The ten examples do not establish the family of every failure.

The shorter Batch 1 job also has this hazard. Its worst selector was physically replicated and drove 13,304 inputs. The successful placement of that build is weak evidence for the robustness of the original addressing scheme.

## Repair applied by the copied flow

[The selector](lego-r02/selection.json) requires a missed comparison target, a majority of the sampled paths to be route-dominated direct row/column selectors driving first-stage leaves, and fanout of at least 4,096. The source guard checks the known direct-coordinate adapter. A single unrelated control path or an already improved design leaves the block unchanged. [Regression tests](../../repair-tests.log) cover these conditions.

* At the acceptance edge T, the high four bits of each coordinate identify one of 12×12 tiles. Only that tile updates its local low two bits of row and column. This keeps the registers logically independent. No placement attribute is needed.
* At T+1 each of the tile's four 2×2 leaves samples the old accumulators. A local low bit drives at most 4×48 = 192 bit selections in the RTL. On this same edge, a new job may clear the first accumulator. Delaying the read by one cycle without compensating for that clear would corrupt an accepted read.
* At T+2, one word remains per tile. T+3 through T+6 select the addressed tile using the delayed upper bits. Unselected tile data cannot qualify a response. T+7 holds one result per engine, and the original wrapper returns the chosen word at T+12. Computation still takes 196 clocks.

See [the replacement readout](lego-r02/rtl/cp_p4_tiled_readout.sv), [simulation](lego-r02/functional/run.log) and [routed evidence](lego-r02/physical/critical_paths.rpt). The 192 figure counts first-stage RTL loads. The measured critical path of the repaired implementation determines whether that structural change helped.

## Measured outcome

The [corrected no-block run](control-fixed/physical/critical_paths.rpt) routed at −0.242 ns with 715 failing setup endpoints. Column bit 4 drove five logic levels into bit 37 of a 4×4 result group. The 4.667 ns data path included 4.121 ns of wiring.

The [repaired block](lego-r02/physical/timing_summary.rpt) passed at **+0.069 ns setup and +0.019 ns hold**. All 491,563 routable nets completed. There were zero failing setup endpoints. The improvement was +1.385 ns over the first block and +0.311 ns over the corrected control. The retry retained all 4,608 DSPs and 96 BRAM tiles. It used 79,987 LUTs and 151,190 flip-flops, a change of −1,157 LUTs and +780 flip-flops from the first attempt.

The [new worst path](lego-r02/physical/critical_paths.rpt) selects a second-stage result in tile (2,11). A row-select register named under engine 1 now feeds a merge under engine 0. Both grids see identical request coordinates, so the tool can share some select logic across them. The critical net has 96 loads and takes 4.084 ns. This is a different stage from the former 27,648-load critical net. The 69 ps setup margin leaves little room for placement variation.
