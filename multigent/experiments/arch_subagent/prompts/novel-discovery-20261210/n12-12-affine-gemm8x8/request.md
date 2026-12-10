Design n12-12-affine-gemm8x8

Build an asymmetric-quantized8x8 output projection with K=128.
Ports: load_valid/load_ready, load_kind[1:0], load_addr[10:0], load_data[31:0];
start_valid/start_ready, job_tag[15:0], busy; out_valid/out_ready,
out_row[2:0], out_col[2:0], out_value[47:0], out_job_tag[15:0].
kind0 writes unsigned8 A[row,k], address=row*128+k in0..1023, low8data bits.
kind1 writes unsigned8 B[k,col], address=k*8+col in0..1023, low8data bits.
kind2 writes unsigned8 zero points: address0..7 selects zA[row],8..15 selects
zB[col], low8data bits. kind3 writes signed32 bias[col], address0..7, all32data bits.
All operands/configuration are runtime-loaded before start and persist across jobs.
Loads only while idle, with priority over simultaneous start; illegal encodings
are not supplied. Reset aborts; host reloads all used storage before a later start.
Return exact signed INT48 C[row,col] = bias[col] + sum(k=0..127)
(signed(A[row,k])-signed(zA[row]))*(signed(B[k,col])-signed(zB[col])). Here each
unsigned8 operand is FIRST extended to a positive integer; each difference is
signed9-bit in[-255,255]. Do not reinterpret unsigned bytes as signed INT8 or
truncate differences/products. No requantization, scale, saturation or activation.
Return all64 outputs in row-major order with their tag. Provide64 physical product
lanes so all64 output accumulations can advance concurrently for each k. No engine
serialization. With ready sink finish within512 clocks of start. No overlapping
jobs, and busy ends only when the final output transfers. Preserve old-job results
while stalled; data values/zero points/bias may all change on the next loaded job.

Fixed physical target: 350 MHz (2.857142857143 ns), 0.10 ns clock uncertainty, 0.25 ns input/output delays. Ceilings: 200000 LUTs, 350000 FFs, 256 DSPs, 256 BRAM36-equivalent tiles.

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
