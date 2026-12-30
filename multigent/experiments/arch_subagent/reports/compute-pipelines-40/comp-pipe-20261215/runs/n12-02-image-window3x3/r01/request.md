Design n12-02-image-window3x3

Build a streaming 3x3 box-sum image feature stage for 32x32 grayscale frames.
Ports: start_valid/start_ready, frame_tag[15:0], busy; in_valid/in_ready,
in_pixel[7:0]; out_valid/out_ready, out_sum[11:0], out_row[4:0],
out_col[4:0], out_frame_tag[15:0].
After an accepted start, accept exactly 1024 unsigned pixels in row-major order.
For every center (r,c) with 1<=r<31 and 1<=c<31, emit the exact unsigned sum of
its nine pixels, in row-major center order. There are exactly 900 outputs, no
padding/border outputs; maximum sum is 2295. Coordinates name the CENTER.
Reuse overlapping windows; the application does not supply preformed windows.
No overlapping frames; busy lasts through the final output transfer. Reset aborts
the frame. Uninitialized line-buffer contents must never affect valid outputs.
With a continuously offered input and ready sink, accept one pixel per clock
after start and retire the final output within 1100 clocks of start. Legal stalls
may pause the stream; coordinates and windows must follow accepted pixels.

Fixed physical target: 400 MHz (2.500000000000 ns), 0.10 ns clock uncertainty, 0.25 ns input/output delays. Ceilings: 100000 LUTs, 200000 FFs, 64 DSPs, 128 BRAM36-equivalent tiles.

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
