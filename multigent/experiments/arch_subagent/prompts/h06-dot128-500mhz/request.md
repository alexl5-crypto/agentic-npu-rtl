Build a synthesizable SystemVerilog streaming signed dot-product block for a 128-lane embedding dot-product tile in a fixed 128-DSP internal compute slot.
Use top module compute_top with clk and synchronous active-high rst. Ports: in_valid, in_ready,
a_flat and b_flat (each 2048 bits, lane i in bits 16*i +:16), in_tag (16 bits),
out_valid, out_ready, out_sum (signed 48 bits), out_tag (16 bits). All ports are scalar
or packed vectors. There are 128 independent signed INT16 products per accepted input.
An input is accepted only at a rising edge with in_valid && in_ready && !rst.
Return the exact mathematical sum of all 128 signed products in signed INT48, without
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

This is an on-chip compute island; operand ports connect to registered neighboring tiles, not board pins. The 500 MHz target and area slot are fixed before generation. One DSP per signed INT16 product lane is a normal tile allocation; addition mapping and other internal implementation choices are yours. Only public arithmetic, ports, ordering, backpressure, throughput, latency and physical limits are mandatory; do not make internal register placement a normative architectural restriction.
