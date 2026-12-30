Design n12-04-compact32

Build a stable 32-lane sparse packet compactor.
Ports: in_valid/in_ready, in_data[1023:0], in_keep[31:0], in_tag[15:0];
out_valid/out_ready, out_data[1023:0], out_count[5:0], out_tag[15:0].
Lane i is 32 bits at 32*i+:32. For each atomic accepted input, copy the lanes with
keep[i]=1 into output lanes 0..count-1 in ascending original lane order. count is
popcount(keep), including count=0 for an empty input. Produce exactly one output
transaction even for keep=0. Every unused output lane must be zero. Preserve all
32-bit payloads, which are opaque and may duplicate. No compaction across inputs.
Sustain one complete input/output beat per clock with ready sink, for every mask,
and return each beat within 24 clocks. All fields/tags align and hold under stalls.

Fixed physical target: 400 MHz (2.500000000000 ns), 0.10 ns clock uncertainty, 0.25 ns input/output delays. Ceilings: 200000 LUTs, 300000 FFs, 64 DSPs, 64 BRAM36-equivalent tiles.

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
