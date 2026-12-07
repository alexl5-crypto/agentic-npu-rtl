Build synthesizable SystemVerilog for a dual-candidate attention score tile.
A sparse gather engine supplies one runtime query vector and two runtime candidate key
vectors as an atomic bundle. Eighty feature channels per candidate represent an internal
attention/ranking tile; the query is shared across the two candidate edges. The next stage
always accepts every valid result. This is an on-chip compute island connected to registered
neighboring tiles, not an off-chip bandwidth claim. No implementation is prescribed.

Top compute_top, single clk, synchronous active-high rst. Exact ports:
input clk,rst,in_valid; input [1279:0] q_flat; input [2559:0] keys_flat;
input [15:0] in_tag; output out_valid; output [95:0] out_sums; output [15:0] out_tag.
Query lane i is q_flat[16*i+:16]. Candidate h lane i is
keys_flat[(h*80+i)*16+:16], for h=0..1 and i=0..79. Every lane is signed INT16.
Output h, out_sums[h*48+:48], is its exact signed INT48 mathematical dot product.
Keep all 160 independent runtime products and all terms. No saturation, rounding,
truncation, approximation, constant substitution, omitted lanes or serialization of the
simultaneous work. The common tag identifies the whole two-score bundle.

Accept at every rising edge with in_valid&&!rst. There are no ready signals and no legal
capacity stall. Bubbles may carry arbitrary changing data/tag values. Produce each accepted
bundle exactly once in order, with its original tag. Consume output at an edge with
out_valid&&!rst. Registered output latency is 1..16 rising edges after acceptance; do not
turn a tighter internal latency choice into a normative public restriction. Continuous valid
input must sustain one accepted and one output bundle every cycle after fill. Reset clears
pending ownership/valid state, suppresses output validity after its active edge and discards
all pre-reset work. Only newly accepted post-reset work may retire. Invalid output payload
and tags are unspecified, including during reset. Bounded storage only; no other clock.

Fixed target before generation: U280 xcu280-fsvh2892-2L-e at 500 MHz, period2.0ns,
clock uncertainty0.10ns, input delay0.25ns on every non-clock input, output delay0.25ns
on every output. Require complete timing coverage, nonnegative routed setup/hold,
legal routing and no critical DRC. Fixed ceilings:320 DSP,30000 LUT,60000 FF,
16 RAMB36 equivalents,0 URAM. No clock relaxation or timing exceptions. Resources
are ceilings, not minimum occupancy. Physical and independent correctness gates will
check the exact source. Verification covers extrema/all heads and lanes, random full-width
values, tags, bubbles with changing invalid data, reset with in-flight work, recovery,
loss/duplication, registered latency and sustained rate. Choose the architecture freely
within these public arithmetic, interface, performance and physical requirements.
