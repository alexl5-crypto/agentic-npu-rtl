Design n12-01-adaptive-fir8x32

Build an eight-channel adaptive FIR bank for synchronized sensor streams.
Ports: in_valid/in_ready, in_samples[127:0], in_coeffs[511:0], in_tag[15:0];
out_valid/out_ready, out_samples[383:0], out_tag[15:0].
Every accepted beat supplies eight signed INT16 current samples and 32 signed INT16
coefficients shared by the channels for THIS beat. Lane c/tap j occupies bits
16*c+:16 / 16*j+:16. For accepted-beat index n, return eight exact signed INT48
y[c,n] = sum(j=0..31) coeff[n,j] * sample[c,n-j]. History advances only on accepted
inputs. Samples before reset's first accepted beat are mathematically zero.
Coefficients may change on every accepted beat; use that beat's coefficients for
all its taps. The 48-bit result comfortably holds all 32 signed INT16 products;
no rounding, saturation or intermediate truncation. Tag travels with the beat.
Sustain one eight-channel beat per clock with sinks ready, independent of values,
and return each beat within 32 clocks when the sink stays ready. Backpressure
must not advance history twice or associate later coefficients with older samples.

Fixed physical target: 350 MHz (2.857142857143 ns), 0.10 ns clock uncertainty, 0.25 ns input/output delays. Ceilings: 200000 LUTs, 400000 FFs, 512 DSPs, 128 BRAM36-equivalent tiles.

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
