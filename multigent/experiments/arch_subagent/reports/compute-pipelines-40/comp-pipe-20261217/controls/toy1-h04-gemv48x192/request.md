Build synthesizable SystemVerilog for a 48-output value-projection service, a resident-weight signed GEMV block.
Top module compute_top, clk, synchronous active-high rst. Fixed M=48, K=192, LANES=8.
Packed loader ports: load_valid, load_ready, load_matrix (1=weight, 0=vector),
load_row (8 bits), load_block (8 bits), load_data (128 bits).
For matrix loads, row r/block b sets W[r,b*LANES+i] from load_data[i*16+:16].
For vector loads, load_row must be zero and block b sets x[b*LANES+i]. All values are
signed INT16. Legal rows are 0..M-1 and blocks 0..K/LANES-1. Software loads all required
locations before start. Only legal addresses are supplied; do not require hardware bounds
checking for out-of-contract addresses. No loader transfer occurs except valid&&ready&&!rst.
Separate control: start_valid, start_ready, job_tag (16 bits), busy.
Result stream: out_valid, out_ready, out_value (signed 48 bits), out_row (8 bits),
out_job_tag (16 bits). Accept start only at start_valid&&start_ready&&!rst. Compute
y[r]=sum(k=0..K-1) signed(W[r,k])*signed(x[k]) exactly, no truncation/rounding/saturation.
Return rows 0..M-1 in order once per start, carrying that start's job_tag. No missing,
duplicate or reordered result. Each stalled output and all its metadata remain stable.
busy is high whenever an accepted job has not retired its last output; no overlapping
jobs. Loader transfers only while idle; deassert load_ready while busy. start_ready
must not accept a start simultaneously with an accepted loader beat; loader has priority.
While valid&&!ready the source holds its payload stable. Arbitrary finite output stalls
are legal. Weights/vector persist across completed jobs. Synchronous reset aborts work,
deasserts output valid, clears control, and permits a new complete load followed by start;
memory contents after reset are unspecified and never used before software reloads them.
With out_ready constantly one and no reset, all M results must retire within
K/LANES+M+32 cycles of accepting start. Provide at least M*LANES signed products per
cycle during the main reduction phase; meet the stated latency without reducing M or K.
This accelerates recurrent projections or attention value projections; every row and
weight is externally observable. Choose the datapath, banking and schedule. Do not lock
implementation latency more tightly than the public upper bound in the frozen contract.
Fixed U280 xcu280-fsvh2892-2L-e target: 300 MHz (3.333333333333333 ns), 0.10 ns clock
uncertainty and 0.25 ns I/O delays. No timing exceptions or clock relaxation. Ceilings:
768 DSPs, 50000 LUTs, 80000 FFs, 256 RAMB36 equivalents. These are ceilings.
Independent full verification must check exact INT16 extrema/random full-width arithmetic,
loader packing/row/block mapping, changed vectors across consecutive jobs, matrix updates,
all output rows and tags, prolonged output stalls, in-flight reset then reload/recovery,
and the ready-sink job-latency bound. Tests/reference must be independent of generated RTL.


Evaluation instructions for this separate PPA trajectory collection:
Use STATIC_ONLY verification for this experiment: do not generate or run a testbench,
Cocotb regression, simulation, or heavy functional-verification rounds. Keep the full
arithmetic, protocol, reset, latency, throughput and physical requirements above as
the implementation contract. Static/lint/elaboration checks still apply; functional
verification will be recorded NOT_RUN, not PASS. Produce fresh architecture and RTL.
The native flow will measure baseline PPA and allow at most ONE PPA optimization
proposal using those reports, followed by a second PPA measurement. Seek a concrete
improvement at the unchanged clock and resource ceilings even if baseline timing
already passes. Never shrink the workload, add timing exceptions, relax constraints
or add dummy hardware. Retain failures and stop after the one allowed optimization.
