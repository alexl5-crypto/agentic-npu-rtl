Design n12-05-packet-crc512

Build a 512-bit-per-clock packet checksum engine with an explicitly defined CRC.
Ports: in_valid/in_ready, in_data[511:0], in_last, in_tag[15:0];
out_valid/out_ready, out_crc[31:0], out_tag[15:0].
Packets have 1..16 full 512-bit beats, no byte masks; in_last marks their final beat.
Tags are identical on all beats in a packet. No packet interleaving. At each
packet's first beat initialize c=32'hffffffff. Process accepted beat bits i=0..511
in that exact order: b=c[0] XOR in_data[i]; c=(c>>1) XOR (b ? 32'hedb88320 : 0).
The right shift is logical over 32 bits. Carry c between beats of the same packet.
After its last beat emit bitwise-NOT c and its tag exactly once. Do not interpret
this recurrence as an integer addition or use a different byte/bit/reflection order.
Sustain one accepted 512-bit beat per clock when output is ready, including a
stream of single-beat packets. Return each packet result within 16 clocks of its
last accepted beat. Backpressure may block input but must not corrupt packet state.

Fixed physical target: 300 MHz (3.333333333333 ns), 0.10 ns clock uncertainty, 0.25 ns input/output delays. Ceilings: 160000 LUTs, 250000 FFs, 32 DSPs, 64 BRAM36-equivalent tiles.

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
