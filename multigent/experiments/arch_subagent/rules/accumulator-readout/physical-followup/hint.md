# Hybrid follow-up after a real registered readout still failed routing

Start from the latest reviewed hybrid r4, not the original selector. This is an
explicitly labeled combined physical repair, not a clean selector-only ablation.
The existing 4x4/4-row leaf and registered binary trees already exist and survive
placement. Do not repeat the previous patch or leave the GEMV memory unchanged.

Physical evidence: U280 xcu280-fsvh2892-2L-e, 4ns, Vivado2023.2, 4096DSP total.
GEMM0 owns 99% of resident cells in the worst placed level7 long-wire congestion
window. Other GEMM0 windows reach98-100%DSP occupancy. Its 96 logical4x4 tiles
have median source span39 DSP Y site indices across an88-index engine;41 tiles
span at least half the engine height. Logical squares did not become physical
locality. Metadata registers/SRLs also crossed out of the producing engine's SLR.
Do not claim GEMV explains all congestion; address GEMM locality as well.

Required memory change: GEMV has38184 LUTRAM LUTs and zero BRAM despite block
attributes. Six load-address bits drive~43246pins each. A native one-row probe
with the SAME K1024 and8products/row/cycle recovered 4BRAM tiles, zero LUTRAM,
298LUT versus1021LUT/592LUTRAM by wrapping the vector and row-weight memories in
a canonical synchronous RAM leaf with keep_hierarchy=yes on each instance.
The reference bank source and complete positive-probe engine are supplied below.
Generate the newly declared gemv_operand_bank module yourself in its own file.
Instantiate one per weight row and one for x; preserve all original bounds,
row/operand write qualification, enabled read behavior and read-during-write
semantics. No new external interface, memory read cycle, start delay, load beat
delay, address-generator behavior or arithmetic change. Preserve logical storage
contents/depth/width and one bank per concurrent row. Do not reset the RAM arrays.
Keep gemv_reduce8 byte-identical. A ram_style declaration alone is not a fix.

Required GEMM change: reorganize readout around column/row-stripe locality that
fits the existing systolic forwarding graph, with real registered small gathers
followed by bounded registered merges. A plausible option is per-column small
contiguous row stripes, merging stripes along the column in stages, then merging
neighbor columns. Avoid simultaneous collection across four physically separated
DSP columns at the first stage. Do not create a full-row/full-array snapshot or
a central all-candidates mux. Do not add an accumulator output copy per PE.
Preserve all MAC parallelism, compute scheduling, memories, forwarding and PE
reset/clear. gemm_pe must remain byte-identical. Preserve snapshot edge semantics
for accepted reads, including starts concurrent with a read. No added request
register may let a newer compute job overwrite the value before it is captured.
Register valid and selection metadata with the data; prevent intended local
relay registers from becoming one cross-engine SRL chain. Use temporary payload
without global stall/reset enables where its valid masks it. Final response must
still hold under backpressure. Physical hierarchy/replication hints are allowed
where justified, but do not invent fixed LOCs or RELATIVE grids.

Preserve top-level command encoding, one outstanding transaction, consecutive
GEMV pair snapshots, first-read done/error qualification, signed49-bit pair math,
64-bit response layout, invalid-request handling, restart and reset cancellation.
Keep the latest corrected top unchanged unless variable readout wait integration
requires a small proven change. Added result response cycles are already allowed;
initiation/compute cadence and external load semantics are not relaxed.

Emit complete changed files only. Explain exact old/new data and control stages,
why each first gather is narrower in physical producer scope, metadata alignment,
RAM mapping expectation, snapshot edges and module changes. All claims about
routing and equivalence remain hypotheses until tools check them. FULL regression
is required by the schema; the experiment performs only lint and focused checks
and will explicitly record that a full arithmetic regression was not run.
