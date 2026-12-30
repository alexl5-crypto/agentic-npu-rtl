Build a synthesizable SystemVerilog streaming argmax primitive for a 96-candidate beam-search/attention-row maximum.
Top compute_top with clk, synchronous active-high rst, in_valid, in_ready,
values_flat (1536 bits), in_tag (16 bits), out_valid, out_ready,
out_max (signed 16 bits), out_index (8 bits), out_tag (16 bits).
An input contains 96 signed INT16 values; lane i is values_flat[16*i+:16].
Accept on in_valid&&in_ready&&!rst. Produce the exact signed maximum and the smallest
lane index among all lanes tied for that maximum, with the original tag. Retire only
on out_valid&&out_ready&&!rst, in acceptance order, without loss/duplication.
The source holds valid input stable until acceptance. All valid output fields remain
stable during a stall. Arbitrary finite output stalls and input bubbles are legal.
Reset flushes all work, prevents valid output during reset and prevents ghost outputs
afterwards. Invalid payload is unspecified. Bounded storage only. With the sink ready,
sustain one accepted input and one output every cycle after fill; each accepted input
must retire within 16 rising edges. Do not lock implementation latency more tightly
than this public upper bound in the frozen architecture contract. This is the row-max
front end of a softmax/attention scorer and must compare every lane including signed
negative values. Choose the implementation without reducing lanes, width or throughput.
Target U280 xcu280-fsvh2892-2L-e at fixed 300 MHz (3.333333333333333 ns), 0.10 ns clock
uncertainty and 0.25 ns I/O delays. Ceilings: 0 DSPs, 20000 LUTs, 40000 FFs, 16 RAMB36
equivalents. No timing exceptions or clock relaxation. Full independent verification
must cover all-negative/all-positive inputs, signed extrema, ties at all lane positions,
unique winners at every lane, random full-width values, bubbles, prolonged backpressure,
tag/order accounting, reset during a stall with work in flight, recovery, throughput
and latency. No approximate comparisons, sign errors or truncation are allowed.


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
