Build a synthesizable SystemVerilog streaming signed dot-product block for an internal 500 MHz vector-similarity service.
Use top module compute_top with clk and synchronous active-high rst. Ports: in_valid, in_ready,
a_flat and b_flat (each 1024 bits, lane i in bits 16*i +:16), in_tag (16 bits),
out_valid, out_ready, out_sum (signed 48 bits), out_tag (16 bits). All ports are scalar
or packed vectors. There are 64 independent signed INT16 products per accepted input.
An input is accepted only at a rising edge with in_valid && in_ready && !rst.
Return the exact mathematical sum of all 64 signed products in signed INT48, without
rounding, saturation or intermediate truncation. Output in input order with the matching tag.
Transfer output only when out_valid && out_ready && !rst. While stalled, valid output and tag
must remain stable. Upstream holds valid payload stable until accepted. Bubbles are legal.
Reset discards every pending input/output transaction and prevents stale output after reset.
Payload bits with valid false are unspecified. No output may be valid during reset.
The block must accept one input each cycle continuously when the sink is ready after reset,
and deliver one result per cycle after filling. No unbounded input FIFO is allowed. With
out_ready continuously one, each accepted input must produce its output within 16 rising
edges, excluding a reset that discards it. Arbitrary finite output stalls must be safe.
This is a real vector-similarity/attention-score primitive; all lanes and tags are externally
observable. Choose the implementation. Do not reduce lane count, bit width or throughput.
Target U280 xcu280-fsvh2892-2L-e at 500 MHz (2.0 ns), with 0.10 ns clock uncertainty
and 0.25 ns input/output delays. Complete routed setup/hold closure is required. Area ceilings:
128 DSPs, 20000 LUTs, 40000 FFs, 16 RAMB36 equivalents. These are ceilings, not occupancy
requirements. The first candidate is evaluated at this fixed clock; the clock cannot relax.
Independent full verification must check exact arithmetic with signed extrema and random
full-width values, bubbles, prolonged backpressure, consecutive transfers, in-flight reset,
no duplicates or lost outputs, tag alignment, recovery, and the throughput/latency bounds.
Do not use timing exceptions or alter the public contract to obtain timing closure.

The 500 MHz target represents a fast internal compute island fed by registered on-chip operand tiles, not board pins. Keep the frozen latency contract at the public upper bound of 16; internal stage counts are implementation choices. This is a new discovery challenge at a higher service-rate target, not a rerun that changes a prior candidate's acceptance criteria.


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
