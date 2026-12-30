Design n12-10-byte-rle8

Build a packet run-length encoder accepting up to eight bytes per beat.
Ports: in_valid/in_ready, in_data[63:0], in_count[3:0], in_last, in_tag[15:0];
out_valid/out_ready, out_pairs[127:0], out_count[3:0], out_last, out_tag[15:0].
An input beat supplies1..8 bytes, byte0 first, at8*i+:8; high unused bytes ignored.
A packet has1..1024 bytes, last marks its final beat, and tags stay constant within
a packet. No interleaving. Encode each maximal run as (length,value) pairs, with
length1..255. Split longer runs into consecutive255-length pairs and a nonempty
remainder; do not emit a zero-length pair. Run matching crosses input-beat boundaries.
Each output beat holds1..8 pairs, in source order; pair i has length at16*i+:8 and
value at16*i+8+:8. Unused pairs are zero. out_last marks the final encoded pair's
beat. Packet boundaries always break runs even if adjacent packets repeat a byte.
Packing may choose any1..8 pairs per output transfer, but concatenated pairs must
be the unique canonical split representation above. Emit exactly one final last
per packet and its tag. One output beat can represent all8 alternating input bytes.
With ready sink and continuous full input beats, sustain one input beat per clock
within a packet for every byte pattern. Finish the packet within64 clocks after
its last input; a new packet may wait for the preceding final output. Arbitrary
stalls require bounded buffering and stable output fields, without loss or duplicate
bytes. Reset discards both partial runs and pending encoded pairs.

Fixed physical target: 350 MHz (2.857142857143 ns), 0.10 ns clock uncertainty, 0.25 ns input/output delays. Ceilings: 200000 LUTs, 350000 FFs, 32 DSPs, 128 BRAM36-equivalent tiles.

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
