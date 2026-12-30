Design n12-08-trellis-acs64

Build a 64-state add/compare/select trellis-metric engine.
Ports: start_valid/start_ready, start_metrics[1535:0], job_tag[15:0], busy;
in_valid/in_ready, in_costs[1023:0]; out_valid/out_ready,
out_metrics[1535:0], out_decisions[63:0], out_step[5:0], out_job_tag[15:0].
An accepted start sets metric[s] to unsigned24-bit start_metrics[24*s+:24].
Each job accepts exactly64 steps. At each accepted step and for each s=0..63,
p0=s>>1, p1=(s>>1)|32; a=min(24'hffffff, metric[p0]+cost[2*s]);
b=min(24'hffffff, metric[p1]+cost[2*s+1]); additions use enough bits before clamp.
Costs are unsigned8-bit at8*i+:8. new_metric[s]=min(a,b). decision[s]=0 if a<=b,
otherwise1. Every state's update uses the PREVIOUS accepted step's metric array.
For each step emit the entire updated metric vector and its64 decisions, step
index0..63 and tag. No traceback, normalization or coding-standard polynomial is
implied; the recurrence above is the complete operation. At ties choose predecessor0.
Sustain one accepted step and one output per clock with ready sink, output latency
<=16 clocks, and preserve recurrence/order under arbitrary bubbles/stalls. busy
lasts until step63 output retires. No concurrent jobs; reset aborts pending state.

Fixed physical target: 350 MHz (2.857142857143 ns), 0.10 ns clock uncertainty, 0.25 ns input/output delays. Ceilings: 200000 LUTs, 400000 FFs, 128 DSPs, 128 BRAM36-equivalent tiles.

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
