Design n12-11-csr-spmv32x256

Build a resident CSR sparse matrix-vector projection with32 rows and256 columns.
Ports: load_valid/load_ready, load_kind[1:0], load_addr[8:0], load_data[31:0];
start_valid/start_ready, job_tag[15:0], busy; out_valid/out_ready,
out_row[4:0], out_value[47:0], out_job_tag[15:0].
load_kind0 writes signed16-bit x[load_addr], legal addresses0..255, low16data bits.
kind1 writes row_ptr[load_addr], legal addresses0..32, unsigned low10data bits.
kind2 writes one nonzero record nz[load_addr], legal addresses0..511: signed16-bit
value in data[15:0], unsigned8-bit column in[23:16], high8ignored. kind3 unused.
Host supplies legal CSR: row_ptr[0]=0, nondecreasing pointers, row_ptr[32]=NNZ<=512;
all referenced records/vector elements loaded before start. Empty rows and repeated
column indexes within/across rows are legal. NNZ/count pointers may EQUAL512;
nonzero array indexes are strictly BELOW512. Weights, pointers and x persist across
jobs; loads accepted only idle, with priority over a simultaneous start.
Compute exact signed INT48 y[r]=sum over k=row_ptr[r]..row_ptr[r+1]-1 of
nz[k].value*x[nz[k].column]. Emit all32 rows in ascending order, including zeros.
Reset aborts; memory contents unspecified until host reloads before a new start.
Provide at least four physical signed16 product lanes and support arbitrary vector
index collisions correctly. With continuous ready sink, finish a complete512-NNZ
job within512 clocks of accepted start, including empty/skewed rows. No jobs overlap;
busy ends only after row31 output transfers. Do not densify or replace the runtime
CSR schedule with fixed dense weights; every runtime index/record is observable.

Fixed physical target: 300 MHz (3.333333333333 ns), 0.10 ns clock uncertainty, 0.25 ns input/output delays. Ceilings: 200000 LUTs, 400000 FFs, 256 DSPs, 512 BRAM36-equivalent tiles.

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
