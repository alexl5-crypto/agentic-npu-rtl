# Consumer-local controls and automatic placement

Trace worst paths through the original RTL. Select matching compute pipelines or registered transport. Keep admission separate from local commits. Send operands and tags to local receivers, keep reductions pipelined and propagate valid alongside them. Preserve the public ports, arithmetic, legal startup and drain, ordered response and rate. Reserve output space on acceptance or use elastic boundaries. Use automatic placement without engine regions or site constraints. Match the archive clock and resource checks. Test the exact candidate against an independent arithmetic and protocol check before implementation.

## Workload instructions

Stereo batch 1, two independent 40×56 arrays, K=64 at 250 MHz

The baseline’s −1.563 ns path starts at engine 1’s compute state, crosses SLR1 to SLR0 through the mask-wide start check, and terminates at engine 0 PE (28,27) DSP result reset. The path spends 5.042 of 5.331 ns on wires. Only 29 pins share the final wire, yet that branch costs 2.833 ns. Ordinary round one reached +0.022 ns. This trial tests an independent implementation of consumer-local launch and a pipelined dot product.

Accept the start mask atomically as before. Seed one clear token per selected engine only when its clear flag is set. At clock L+1+r+c, the appropriate stage clears each processing element on diagonal r+c during zero fill. No cross-engine decision drives the DSP result reset in the same cycle. The array uses one engine-wide step and no locked tile replicas. A registered 16×16 product feeds the signed 48-bit accumulator. A and B move by nearest-neighbor forwarding. One synchronous RAM per A row or B column supplies the wavefront, with a registered read-valid token and cp_systolic_skew for lane alignment. The archived feed used the request valid on a synchronous-read output. That could include a stale first value and drop the last. This trial corrects that alignment and checks first/last contributions.

At launch L, each selected head becomes busy. Reads issue at L+1+k and feed PE (r,c) at L+2+k+r+c. Accumulation occurs at L+3+k+r+c. The final product reaches the far corner at L+160. Done rises at L+163 as in the archived compute schedule. Each of the 4,480 PEs has its own product and retained sum. The interface still carries one 512-bit load per clock, with 32 lanes and groups 0 and 1. Partial final groups use only their low lanes.

Read index = 56×row+column. One reserved public response slot covers both engines. On acceptance each selected engine captures its own index. Its first selection level reads before any same-edge restart can update a sum. Three registered radix-16 selection levels return the sign-extended word three rising edges after acceptance. A stall holds the final register until retirement. This uses one additional readout edge versus the archived two-edge request, as permitted in the physical manifest. No delay exceptions, location constraints, explicit placement regions or register locks.

Use the independent full-size testbench to compare both complete tiles against a signed software dot-product model, including sign extremes, last-depth contributions, partial groups, arbitrary response stalls, no-clear accumulation, fresh job snapshots and reset. This new local trial records functional evidence separately from the original static-only controls.
