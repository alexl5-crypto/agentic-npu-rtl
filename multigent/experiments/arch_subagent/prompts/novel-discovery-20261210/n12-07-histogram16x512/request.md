Design n12-07-histogram16x512

Build a 16-lane 512-bin event histogram job engine.
Ports: start_valid/start_ready, job_tag[15:0], busy;
in_valid/in_ready, in_bins[143:0], in_keep[15:0], in_last;
out_valid/out_ready, out_bin[8:0], out_count[31:0], out_job_tag[15:0].
Each accepted start initializes the mathematical 512-bin histogram to zero.
Each accepted input beat contains sixteen unsigned 9-bit bin indexes at 9*i+:9.
For every lane with keep[i]=1 increment that bin exactly once. Duplicate bins in
the SAME beat add their multiplicity; consecutive beats may target the same bin.
An empty keep still counts as an accepted beat and may be last. A job contains
1..4096 input beats, ending in_last, so every count is <=65536 and exact in32bits.
After last, emit ALL512 counts in increasing bin order, including zeros. No output
before final counts are committed. busy lasts until bin511 transfers. No overlap
between jobs. Reset aborts and the next start must produce a fresh zero histogram.
With continuous input and ready sink, accept one sixteen-lane beat EVERY clock
while accumulating, for arbitrary collisions. Finish all512 outputs within2048
clocks of the last input. Do not serialize updates by deasserting input ready for
collisions or quietly reduce the number of physical lanes.

Fixed physical target: 300 MHz (3.333333333333 ns), 0.10 ns clock uncertainty, 0.25 ns input/output delays. Ceilings: 400000 LUTs, 800000 FFs, 64 DSPs, 256 BRAM36-equivalent tiles.

Fixed experiment contract:
Target standalone OOC U280 xcu280-fsvh2892-2L-e, one clk, synchronous active-high rst.
Use top module compute_top. Every port is scalar or packed; clk/rst are one-bit inputs.
Unless individually overridden, all transfers occur only on valid && ready && !rst.
An upstream source holds every valid payload stable until accepted. A stalled output
holds valid and all payload fields stable. Arbitrary finite downstream stalls and
input bubbles are legal; reset aborts pending work and prevents stale valid outputs.
No output is valid in reset. Payload when invalid is unspecified. Storage is bounded.
Implement every specified lane, result and throughput; no serialized substitute,
constant input stand-in, dropped data, relaxed clock, false paths or multicycle paths.
Keep public latency bounds as bounds; internal stages are implementation decisions.
No PCIe/HBM shell, AXI/DMA wrapper or application software is requested.
Only the explicitly listed application ports plus clk/rst are public; internal
modules and architecture are yours to choose. This is one fixed build; do not add
runtime shape negotiation or invent extra independent handshakes for atomic fields.
If declaring zero-based index dimensions in architecture metadata, their maximum is
the EXCLUSIVE count (indexes 0 <= i < count), not the largest legal index. Separate
count values such as NNZ, which may equal capacity, from element indexes.

Collection profile: GPT-5.3 only, STATIC_ONLY. Do not generate or run a testbench,
Cocotb or heavy verification rounds. Preserve the full functional contract above;
record functional verification NOT_RUN, never PASS. Lint/elaboration still apply.
Collect the initial RTL and Vivado result, then at most ONE evidence-backed RTL
optimization and its Vivado result at unchanged constraints. Seek a useful timing
improvement even if baseline passes; retain passing controls and regressions.
For a failed baseline implementation, its one diagnostic-driven RTL repair occupies
the second study slot; no additional optimization or third implementation is allowed.
The existing cheap accumulator-readout inspector is enabled. Any added result
latency must stay within this prompt's bounds. Do not insert extra optimization
advice, invent a verification pass, or promise closure before measuring it.
