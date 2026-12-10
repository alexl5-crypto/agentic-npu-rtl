Design n12-06-ternary-classifier128

Build a 128-rule ternary packet classifier for a 64-bit parsed header key.
Ports: cfg_valid/cfg_ready, cfg_index[6:0], cfg_key[63:0], cfg_mask[63:0],
cfg_action[15:0], cfg_enable; in_valid/in_ready, in_key[63:0], in_tag[15:0];
out_valid/out_ready, out_hit, out_index[7:0], out_action[15:0], out_tag[15:0].
A config transfer overwrites one complete rule. A packet matches enabled rule i
iff (in_key & mask[i]) == (key[i] & mask[i]). Lowest numeric rule index wins.
On no match return hit=0,index=255,action=0; on match return hit=1 and that rule's
index/action. Rule mask=0 matches every key if enabled. Rule data persist until
overwritten; reset disables all rules (key/mask/action contents need not reset).
Software only offers config when lookup traffic is quiescent, but cfg_ready must
still wait for all earlier accepted lookups to finish. Give config priority over
a simultaneous new lookup and never accept both. Rules cannot change under an
in-flight lookup. With no config and ready sink, sustain one lookup per clock,
all rule values, and return it within 16 clocks. Input fields are atomic.

Fixed physical target: 350 MHz (2.857142857143 ns), 0.10 ns clock uncertainty, 0.25 ns input/output delays. Ceilings: 250000 LUTs, 300000 FFs, 32 DSPs, 128 BRAM36-equivalent tiles.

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
