Design n12-09-check-node16x12

Build sixteen parallel degree12 min-sum check-node updates for an iterative decoder.
Ports: in_valid/in_ready, in_llr[1535:0], in_tag[15:0];
out_valid/out_ready, out_llr[1535:0], out_tag[15:0].
Input message (check c,edge e) is signed8-bit at8*(12*c+e)+:8, with legal range
-127..127 (the encoding -128 is not supplied). Each check is independent.
For every output edge e, magnitude is min(abs(input[j])) over the eleven OTHER
edges j!=e; sign is XOR of (input[j]<0) over those same edges. Return the exact
signed8-bit sign/magnitude value (zero magnitude must encode zero). No scaling,
offset or saturation is needed. Repeated minimum magnitudes are legal, so excluding
one minimum must not discard the other equal minimum. Every check returns all12
edge results. No cross-check mixing. Sustain one1536-bit transaction per cycle,
return within24 clocks with ready sink, and preserve tag and all message identities.

Fixed physical target: 400 MHz (2.500000000000 ns), 0.10 ns clock uncertainty, 0.25 ns input/output delays. Ceilings: 250000 LUTs, 400000 FFs, 64 DSPs, 128 BRAM36-equivalent tiles.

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
