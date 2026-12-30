Build synthesizable SystemVerilog for an on-chip attention candidate-score pipeline.
An upstream sparse gather engine supplies one query vector and four candidate key vectors
as an atomic bundle under a common valid bit and tag. A downstream stage accepts every
score bundle when offered. This is an internal fixed-rate compute boundary, not an off-chip
bandwidth or board-throughput claim. All operands arrive at runtime.

Top module compute_top, single clk, synchronous active-high rst. Exact ports:
input clk, rst, in_valid; input [1535:0] q_flat; input [6143:0] keys_flat;
input [15:0] in_tag; output out_valid; output [191:0] out_sums; output [15:0] out_tag.
There are four independent dot products, each with96 signed INT16 multiplications.
Query lane i occupies q_flat[16*i+:16]. Key head h lane i occupies
keys_flat[(h*96+i)*16+:16]. Output h is the exact signed INT48 mathematical sum
of query[i]*key[h][i] over i=0..95, packed out_sums[h*48+:48]. No truncation,
saturation, rounding, omitted terms or approximate arithmetic. One tag describes all heads.

Every rising edge with in_valid&&!rst accepts a complete bundle. There is no input-ready
or output-ready signal and no permitted internal capacity stall. Bubbles are legal.
Return every accepted bundle exactly once, in order, with all four sums and the original
tag. The output is consumed at a rising edge with out_valid&&!rst. Outputs must be registered:
each acceptance produces its output1..16 rising edges later unless reset discards it.
Continuous valid input must sustain one complete accepted/output bundle each cycle after
fill. Reset clears pending ownership/valid state, suppresses output valid after its active
edge, and discards all pre-reset work. After release, only newly accepted inputs may retire.
All payload/tag bits on invalid cycles are unspecified and can change arbitrarily.
Choose the implementation. Do not reduce heads, lanes, precision or throughput, serialize
the requested simultaneous work, generate another clock or use timing exceptions.

Target AMD Alveo U280 xcu280-fsvh2892-2L-e at500MHz (2.000000000ns), with0.10ns clock
uncertainty and0.25ns delay on every non-clock input and every output. Require routed
setup/hold closure and legal routing/DRC. Fixed area ceilings:768DSP,40000LUT,80000FF,
16RAMB36 equivalents and0URAM. These are ceilings, not minimum occupancy requirements.
The clock and public arithmetic/transport/deadline contract cannot relax to obtain a pass.
Independent full verification will check exact extrema/random data, every head/lane,
bubbles with changing invalid payload, tags, throughput/deadlines and reset/recovery.
