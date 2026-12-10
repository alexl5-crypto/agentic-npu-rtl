# Why the latest FFN and hybrid readout repairs still fail routing

December 9, 2026, America/Chicago. Both implementations abort initial routing at **global congestion level 7**. The requested accumulator pipeline exists in their RTL, and hybrid's placed netlist retains its data registers. The remaining problem is that reducing selector fan-in did not ensure short physical connections or local request distribution. Hybrid also has a separately demonstrated memory-mapping problem.

**FFN status: DEFERRED — DESIGN-SPECIFIC FOLLOW-UP.** At the user's request, return to FFN after the broader family work. Its particular hard-mux mapping, command broadcast and packing regression merit a separate investigation; do not promote that combined diagnosis into a universal accumulator-readout rule. No new FFN run is launched in the hybrid follow-up.

**FFN is known to be routable:** an earlier version legally routed at −0.520 ns. Its new readout increases hard-mux usage, register count and control diversity, while leaving request-index bits as enormous broadcasts. **Hybrid has two independent physical concerns:** its worst reported placed congestion window lies inside GEMM engine 0, and its GEMV weight/vector memories became LUTRAM rather than BRAM. A small native synthesis experiment now demonstrates a possible repair for that mapping. Neither latest failed implementation has an accepted routed WNS.

## What was inspected and tested

The latest trials are `b0001-03-gated-ffn/r1` and `b0002-10-hybrid/r4` in the [readout refinement experiment](../accum-readout-refinement-20261208/README.md). All comparisons here use Vivado 2023.2, U280 `xcu280-fsvh2892-2L-e`, out-of-context implementation. FFN targets 275 MHz; hybrid targets 250 MHz. These are not U55C/HBM-shell measurements. External input/output arrival constraints and physical pad placement are absent; top-level port fanout diagnoses internal connectivity, not a measured shell-to-register timing path. The 9,024-DSP device capacity is not exhausted: both designs retain 4,096 DSPs, 45.4% of the total.

This analysis ran **nine native diagnostic jobs, all successfully completed**: an exact-source FFN synthesis replay; a read-only query of hybrid's saved placed checkpoint; and seven small synthesis probes. It made **no model/API calls**, changed no production candidate, and ran no new full implementation. Probe RTL is investigator-authored diagnostic material, not GPT-5.3-generated experiment output. A successful synthesis probe is not a routing or functional acceptance.

The latest failed FFN directory has utilization/timing reports but no placed checkpoint. Its new fanout and mux-provenance evidence therefore comes from a **synthesis replay**, not a reconstructed failed placement. Hybrid has `pre_route.dcp`, allowing direct inspection of placed cells, congestion estimates and surviving registers. The [evidence archive](evidence.zip) contains source copies, Tcl, manifests, logs, reports and compact JSON summaries; large checkpoints are retained only in the lab.

## FFN: the collection became staged, but the selection command remains global

### Players and architectural change

The implemented FFN contains **two 32×64 GEMM engines**, each with 2,048 processing elements (PEs). Each PE holds one 48-bit accumulated result. A read request supplies an engine, row and column. The readout must return the selected 48-bit value through a scalar response interface; it does not need to export the entire array each cycle.

The original `result_selector.sv` collected any of 2,048 accumulators into one register. The first inspector repair still collected 512 raw values per initial stripe register and worsened routing. A later ordinary repair selected one of 32 rows independently in each column, captured 64 selected words, then selected the requested column. That version **routed legally**, although its full-height accumulator-to-column-register path missed timing.

The latest repair instead builds **128 logical 4×4 tiles per engine**. Each first-stage register selects among 16 accumulator words, followed by registered two-input merges. This removes the original single huge data selector. However, each tile's first selector still directly uses the same low row/column bits from the top-level command. No initial per-tile registered command delivery was added.

```mermaid
flowchart LR
  Q[Shared row and column request] --> L0[Tile 0: choose one of 16 accumulators]
  Q --> L1[Tile 1: choose one of 16 accumulators]
  Q --> LN[Repeat across 256 tiles in two engines]
  L0 --> P0[48-bit leaf register]
  L1 --> P1[48-bit leaf register]
  P0 --> M[Registered pairwise merges]
  P1 --> M
  M --> R[Held scalar response]
```

The producer-to-consumer **data** path is pipelined. The **selection command** still fans out broadly before the first stage. Splitting a data mux does not automatically split the wires controlling it.

### What the tools show

The exact-source synthesis replay reports these fanouts, meaning the number of connected sink pins:

| Signal | Synthesis sink pins | Concrete use |
|---|---:|---|
| `cmd_col[0]` | 49,152 | Low column-offset selection across the leaf muxes |
| `cmd_col[1]` | 49,152 | Another shared selector bit |
| `cmd_row[0]` | 24,576 | Low row-offset selection |
| `cmd_row[1]` | 12,288 | Low row-offset selection |
| `rst` | 71,042 | Whole-design reset/control distribution; not solely readout |

These counts are synthesis evidence, not measured failed-placement wire lengths. They do establish that the intended locality of a small leaf did not extend to its command inputs.

The placed utilization reports also show a substantial mapping change relative to the earlier legal version:

| Metric | Earlier legal version | Latest failed version |
|---|---:|---:|
| DSPs | 4,096 | 4,096 |
| BRAM tiles | 96 | 96 |
| LUTs | 61,486 | 65,828 |
| Flip-flops | 74,240 | 91,345 |
| MUXF8 primitives | 384 | 12,288 |
| Unique control sets, whole design | 98 | 273 |
| Busiest SLR boundary crossing count | 603 | 3,050 |

The new synthesis replay identifies **all 12,288 MUXF8 cells as `leaf_d_reg` selection logic**, 6,144 per engine. This equals `2 engines × 128 leaves × 48 bits`. A MUXF8 is a dedicated mux tied to nearby FPGA logic resources. Mapping every 16-input leaf bit into this structure creates a repeated packing requirement; the count is not evidence that the device has run out of muxes.

The new version adds **17,105 flip-flops, about 23%**, and almost triples the number of distinct clock/reset/enable combinations, called control sets. Registers sharing physical logic resources have restrictions on these controls; more distinct combinations can make packing less flexible. In the source, `leaf_d` captures only on `req_valid && leaf_hit`, and later temporary data assignments sit inside `else` branches of `if (rst)`. Even where the payload has no reset value, that coding makes reset inhibit its update. Thus the repair still carries reset/enable obligations through temporary transport storage.

Neither total resource capacity nor boundary capacity alone explains the failure. The busiest boundary uses only 13.24% of its reported connection budget. Each occupied region has 2,048 DSPs, 66.67% of its DSP sites. The earlier legal version had different region placement, so this is a practical comparison of complete candidates, not an isolated proof that MUXF8 count alone caused the regression.

### Diagnosis and repair direction

**Confirmed:** the large original data selector was replaced, but a very large command broadcast remains; mapping and packing demand increased. **Likely contributing mechanisms:** repeated hard-mux packing, leaf enables/reset gating, and long command wires. Without the failed FFN placed checkpoint, the exact congested locations and each mechanism's contribution remain unknown. Hybrid's measured physical scatter below must not be presented as a measurement of FFN.

The strongest starting point is the **earlier legally routed FFN**, rather than accepting this failed tree as the new baseline. Refine its column-oriented gather in smaller steps: introduce registered row stripes or column-local collection while preserving the systolic operand connections; deliver request metadata through preserved local registers; and let temporary payload advance independently of valid/reset where its contents are unobservable. Keep accumulator initialization and the held final response correct. Compare mapped muxes, fanout and control sets before paying for another full route. Any hierarchy or placement guidance must be checked in the placed netlist, not assumed from RTL names.

The new placed worst setup path is a **different family**: operand A BRAM → first-column PE MAC, with −0.109 ns estimated slack and 3.692 ns data delay. Its ten reported worst paths belong to that family. This may need operand staging after routability is restored; it does not explain the level-7 routing abort by itself. FFN also retains a separately documented operand-wavefront correctness defect, so a legal route would not establish correct FFN arithmetic.

## Hybrid: logical tiles are not physical tiles, and GEMV memories are mapped incorrectly

### Players and architecture

Hybrid contains **two 32×48 GEMM engines**, 1,536 DSPs each, plus a **128-row GEMV engine**. Each GEMV row computes eight products per cycle over K=1024, using 1,024 DSPs across its 128 rows. Total DSP use is again 4,096. The GEMM consumers select scalar accumulated results; the GEMV consumer selects one of 128 row accumulators. The latest repair pipelines both branches. The old unmodified GEMV accumulator selector is no longer the explanation for this candidate's failure.

There are two distinct networks to inspect: result collection, and operand-memory loading/reading. Improving the first leaves the second intact.

### 1. Actual placed GEMM locality violates the assumption behind the tile tree

The placed netlist **retains the readout data pipeline**. Engine 0 has 4,608 first-stage leaf flip-flops, followed by 2,304, 1,152, 768 and 384 column-stage bits, then 192, 96 and 48 row-stage bits. Thus synthesis did not simply delete all intermediate payload registers.

However, a contiguous 4×4 group in RTL is often spread across a large portion of the placed DSP array:

| Placed source geometry | GEMM engine 0 | GEMM engine 1 |
|---|---:|---:|
| DSPs / logical tiles | 1,536 / 96 | 1,536 / 96 |
| Entire engine DSP Y span | 88 site indices | 96 site indices |
| Median 4×4 tile's source DSP Y span | **39 site indices** | **23 site indices** |
| Tiles spanning at least half the engine's DSP height | **41 / 96** | **13 / 96** |

For example, engine 0's logical tile `(0,0)` draws its 16 accumulator sources from DSP sites spanning **X16–21, Y31–79**. Its first 48-bit register bank occupies SLICE sites **X120–128, Y97–179**. DSP and SLICE coordinates are separate grids; these are site-index extents, not wire lengths. The source DSP span alone demonstrates that this logical tile is not a compact physical group. The medians are computed from all tiles, not a selected example.

This matters because a register only breaks a path where it is placed. Sixteen inputs gathered from half an engine's height can still require many long wires. Small logical fan-in is helpful but insufficient for physical locality.

The congestion map supports a GEMM-local problem independently of GEMV:

| Placed congestion window | Reported condition |
|---|---|
| South long-wire level 7, `(CLEL_R_X4Y96,CLEM_X66Y223)` | 99% of resident cells attributed to **GEMM engine 0**; zero LUTRAM occupancy |
| South global level 6 | 99% GEMM engine 0; **98% DSP occupancy** |
| West global level 5 | 99% GEMM engine 0; **100% DSP occupancy** |

These percentages describe cells and resource occupancy in the windows. They do **not** prove that 99% of congesting nets are readout nets: operand forwarding and controls share the same engine. They do rule out explaining all observed congestion solely through GEMV's distributed memories in another region.

Request metadata also loses intended physical locality. Engine 0's tile-index pipeline includes 119 flip-flops and three SRL16E shift-register primitives in SLR1, while its DSP producers occupy SLR0. Only 92 of its 4,608 first-stage payload bits lie outside SLR0; most payload stages remain in the correct region. The issue is therefore not wholesale payload migration. Some metadata delay stages coalesced into shift-register resources across the boundary, rather than forming a guaranteed chain of local relays.

### 2. GEMV operand memories use LUTRAM despite `ram_style="block"`

Each GEMV row has a 128-word × 128-bit weight memory; all rows share an equally sized input-vector memory. RTL requests synchronous block RAM, but Vivado emits `Synth 8-6849`, rejects that mapping and uses distributed RAM built from LUTs. The actual placed GEMV hierarchy has **38,184 LUTRAM LUTs, 85,616 total LUTs, zero BRAM tiles and 1,024 DSPs**. GEMV consumes about 61% of the whole design's LUTs.

This leaves address and data distribution in ordinary logic routing. In the latest placed high-fanout report, six load-address bits, `load_cmd_payload[12]` through `[17]`, each drive approximately **43,000 sink pins**. Primitive pin inspection confirms the load address reaches LUTRAM address inputs. The read address already has tool-created replicas, some still driving 660–668 pins; simply asking for generic replication repeats an optimization Vivado has partly attempted.

Physical density compounds the problem: SLR0 contains one GEMM's 1,536 DSPs; SLR1 contains the other GEMM plus GEMV, **2,560 DSPs and 83.33% regional DSP occupancy**; SLR2 is empty. SLR1 also holds all 38,184 LUTRAM LUTs. The occupied SLR0↔SLR1 boundary has only 2,358 of 23,040 connections, 10.23%, so the report does not indicate boundary-capacity exhaustion.

### Native synthesis experiments narrow the memory fix

Seven diagnostic variants isolate whether a small change can obtain the intended mapping. All GEMV probes retain K=1024 but instantiate **one row**, so they include two memories: one row's weights and the shared vector. They run synthesis only.

| Diagnostic | LUTs | Distributed-RAM LUTs | BRAM tiles | DSPs |
|---|---:|---:|---:|---:|
| Original one-row GEMV | 1,021 | 592 | 0 | 8 |
| Original, DSP use disabled | 3,254 | 592 | 0 | 0 |
| Keep memory-output nets | 1,022 | 592 | 0 | 8 |
| Trim memory address indexes | 1,021 | 592 | 0 | 8 |
| Make row output variable local to its generate scope | 1,021 | 592 | 0 | 8 |
| **Preserved synchronous RAM module per memory** | **298** | **0** | **4** | **8** |
| Standalone canonical single memory, separate control | 0 | 0 | 2 | 0 |

The successful wrapper contains a memory array, a synchronous write and a synchronous enabled read. Original bounds/row/operand qualification stays on its enable inputs. `keep_hierarchy="yes"` preserves each bank boundary. This changes the synthesis context without adding a requested read cycle or reducing arithmetic parallelism. The one-row reduction is **723 LUTs, about 71%**, retaining all eight DSPs. The standalone memory confirms that the requested depth/width is itself implementable as BRAM.

The negative controls matter: disabling DSPs did not recover BRAM, so blaming DSP input-register absorption alone is unsupported. Keeping output nets, narrowing addresses or changing the output variable's scope alone also failed. The successful intervention combines a canonical memory module with preserved hierarchy; it does not isolate the exact internal synthesis decision. The completed standalone probe's historical manifest uses the generic one-row scope label; its `run.tcl` actually synthesizes `diagnostic_bank`, as distinguished in this table. The replay script now labels that case precisely.

Scaling two BRAM tiles per bank to the full 129-bank GEMV would require about **258 BRAM tiles**, plus the GEMMs' existing 80: **338 / 2,016**, an estimate within whole-device capacity. Full-design mapping, placement, functional behavior and routing remain untested. BRAM has fixed physical locations, so this is a strong mapping lead, not proof that it alone will close routing.

### Diagnosis and repair order

**Confirmed:** both result trees were rewritten; data stages survive; logical tile sources are physically scattered; severe placed hotspots occur inside GEMM engine 0; GEMV memories map to LUTRAM and create very large address fanout. **Unresolved:** how much routing improvement each isolated intervention produces. No controlled full-route ablation has separated readout, systolic operand wiring, metadata placement and GEMV memory effects.

The next controlled candidates should therefore be separate:

1. **Memory mapping:** apply the successful preserved-bank pattern to the full GEMV, check actual RAM primitives and fanout, verify enabled read/write behavior, then implement with compute/readout unchanged.
2. **GEMM locality:** keep or restore a physically coherent systolic layout; group readout producers by that layout, preferably preserving column-oriented forwarding relationships. Bound each gather physically, preserve request registers where local relays are required, and inspect source-to-leaf placement. Do not assume a forced compact square tile is compatible with the operand-forwarding graph.
3. **Regional density:** test GEMV in the unused region as a separate placement experiment, with appropriate operand/command transport. It may reduce SLR1 pressure but cannot by itself explain or fix the independent GEMM0 hotspot in SLR0.

The worst placed setup path is GEMV DSP operand-register → first pairwise reduction register, **multiply plus first addition in one cycle**, at −0.051 ns estimated slack. Its 4.002 ns delay includes 2.040 ns estimated wiring. Once a route is legal, an additional arithmetic register boundary may be needed, carrying validity with it. This is a timing follow-up, not proof of the congestion cause.

## Implication for the inspector

The existing source check catches large unregistered result selection. These failures show why it needs later checks against **what synthesis and placement actually produced**. Useful additional triggers are a BRAM request falling back to LUTRAM; request bits with huge sink counts across leaves; temporary data burdened by broad reset/enable distribution; and logically small leaves whose placed producers span a large engine region. The corresponding fixes are candidates requiring matched implementation evidence, not universal rewrites.

For FFN, success would mean recovering the earlier legal route and improving it without losing correctness or arithmetic. For hybrid, success first means legal routing with all engines and interfaces retained. Neither lowering LUT count nor obtaining a near-zero placed WNS alone meets that criterion. No power measurement was performed.

## Evidence and reproduction

- [Diagnostic jobs, mapping results and file hashes](summary.json).
- [Original tool reports, input RTL/Tcl, manifests, logs, placed-cell export and derived geometry](evidence.zip).
- [Native probe driver](../../scripts/probe_ffn_hybrid_mapping.py): fresh lab directories only, shared two-slot Vivado queue, no model calls. The retained job inputs are authoritative for this analysis.
- [Placed geometry extractor](../../scripts/extract_readout_locality.py): unpack `evidence.zip`, then run `python3 extract_readout_locality.py <unpacked>/diagnostics/hybrid-placed`.

Lab diagnostics: `/mnt/storage/alex/ppa-guidance-study-20261201/ffn-hybrid-analysis-20261209`. Latest implementation roots: `/mnt/storage/alex/ppa-guidance-study-20261201/accum-readout-refinement-20261208/runs/{b0001-03-gated-ffn/r1,b0002-10-hybrid/r4}/physical`. Earlier legal FFN: `/mnt/storage/alex/ppa-guidance-study-20261201/accum-readout-patchup-20261203/runs/b0001-03-gated-ffn/synthesis/av2-r2-p0-v0-attempt10`.
