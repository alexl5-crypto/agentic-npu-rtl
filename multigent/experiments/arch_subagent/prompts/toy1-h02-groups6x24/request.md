Build a synthesizable SystemVerilog grouped INT16 dot-product front end for six independent recurrent-projection score streams.
Use top module compute_top with clk and synchronous active-high rst. There are 6
independent row groups. Ports: in_valid and in_ready (6 bits), a_flat and b_flat
(each 2304 bits), in_tags (72 bits), out_valid and out_ready (6 bits),
out_sums (288 bits), out_tags (72 bits). Group g lane i occupies
((g*24+i)*16)+:16. Tag g occupies g*12+:12 and sum g occupies g*48+:48.
For each group independently, accept at an edge only if in_valid[g] && in_ready[g] && !rst.
Produce the exact signed INT48 sum of its 24 signed INT16 products with its original tag,
in per-group acceptance order. No rounding, saturation or intermediate truncation is allowed.
Output consumption is out_valid[g] && out_ready[g] && !rst. When valid but stalled, each
group's output sum and tag remain stable. Inputs obey the same stable-while-stalled rule.
Groups have independent bubbles and downstream stalls. One stalled group must not prevent
any ready group from sustaining one accepted input and one output per cycle after fill.
With all sinks ready each input completes within 16 rising edges. Bounded storage is required.
Reset discards every in-flight transaction, deasserts all output valids, and prevents stale
outputs after recovery. Payload bits when invalid are unspecified. No valid output in reset.
This front end scores independent attention rows or recurrent projections. All arithmetic
lanes and group tags are observable; choose the implementation without reducing throughput.
Target U280 xcu280-fsvh2892-2L-e, 300 MHz (3.333333333333333 ns), 0.10 ns clock uncertainty,
0.25 ns input/output delays. Require complete routed setup and hold closure. Fixed ceilings:
288 DSPs, 40000 LUTs, 80000 FFs, 32 RAMB36 equivalents. These are ceilings.
Independent full verification must exercise exact signed extrema and random full-width data,
independent stalls and bubbles, all groups busy, tag alignment, in-flight reset and recovery,
loss/duplication, latency bounds and per-group sustained throughput. No timing exceptions,
clock relaxation, cross-group coupling or arithmetic weakening may be used to obtain a pass.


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
