# Trellis ACS64 · Why the block version lost 11 ps

**Update.** [Repair 01](#repair-01-measured-result) beat the best no-block result by 73 ps at the same clock. The analysis below first examines the loss that prompted the repair.

The original block design improved the first agent result by **156 ps** and trailed the ordinary optimization by **11 ps**. All three meet the 350 MHz clock. The losing path is a **write-address wire in a new 1,622-bit response queue**. It does no arithmetic. The ordinary implementation has one output register and stops accepting work when that register cannot advance. The block version reserves space for several results so that accepted steps can finish even when the receiver stalls. That extra capacity creates a new physical distribution problem.

## What the hardware computes

The [workload contract](../../comp-pipe-20261218/controls/n12-08-trellis-acs64/request.md) specifies one 64-step job at a time. Each state holds a 24-bit cost for getting to that state. On every accepted step all 64 states update in parallel. To compute the next cost for state 21, for example, the circuit takes the **previous** costs from states 10 and 42, adds the two incoming 8-bit costs numbered 42 and 43 respectively, and clamps each candidate at 16,777,215. It keeps the cheaper candidate and emits a decision bit showing which predecessor won. Ties go to the first predecessor. The chosen cost becomes an input to the next step. This feedback is why inserting an extra pipeline register halfway through the arithmetic would break the one-step-per-cycle schedule.

Every step emits a snapshot containing 64 × 24 metric bits, 64 decision bits, a 6-bit step number and a 16-bit job identifier. That totals **1,622 bits**. Once the receiver sees a valid snapshot, the hardware must leave it stable until the receiver asserts ready. With a continuously ready receiver, a new step must be accepted every clock and its output must appear within 16 clocks. The job stays busy through retirement of step 63.

## Same target and different bottlenecks

Vivado 2023.2 targeted the standalone U280, part `xcu280-fsvh2892-2L-e`. The constraints for the [initial build](trellis/r0/constraints.xdc), [ordinary optimization](trellis/r1/constraints.xdc) and [block version](../../comp-pipe-20261218/runs/n12-08-trellis-acs64/consumer-local-codex-r01/physical/constraints.xdc) match byte for byte. The clock period was 2.857143 ns, with 0.100 ns user uncertainty and 0.250 ns input and output delays. Vivado reports 0.135 ns total setup uncertainty including jitter. Each build used automatic placement and the same implementation commands. All setup and hold violation counts were zero.

| Version | Setup WNS | Worst hold slack | Slowest data path | Logic | Routing | LUTs | Flip-flops |
|---|---:|---:|---:|---:|---:|---:|---:|
| [No blocks, initial](trellis/r0/timing_summary.rpt) | +0.067 | +0.032 | 2.670 | 0.627 | 2.043 | 6,480 | 3,183 |
| [No blocks, ordinary optimization](trellis/r1/timing_summary.rpt) | +0.234 | +0.028 | 2.503 | 0.129 | 2.374 | 6,489 | 3,190 |
| [Blocks, r01](../../comp-pipe-20261218/runs/n12-08-trellis-acs64/consumer-local-codex-r01/physical/timing_summary.rpt) | +0.223 | +0.023 | 2.400 | 0.079 | 2.321 | 7,951 | 4,299 |

Times are in ns. Setup slack is the time left before the receiving element's deadline, accounting for the two clock paths and the receiving element's setup requirement. The worst setup slack, or WNS, is the smallest such margin. Hold slack checks that the new value does not arrive too early. The critical data paths in the last two rows end at **different kinds of storage**.

The block path takes **103 ps less** time for data to travel than the ordinary winner's worst path, yet has less margin. In the ordinary design the destination flip-flop's timing arc contributes +0.025 ns to the required time. In the block design the destination RAM's write-address setup arc contributes −0.113 ns. That costs 138 ps. Clock skew improves from −0.009 to +0.014 ns, giving back 23 ps. The net difference is approximately 103 + 23 − 138 = −12 ps. Vivado reports −11 ps using unrounded times. This explains the ordering without claiming that one 11 ps difference establishes a reproducible advantage across placements.

## No blocks, initial implementation

The [initial RTL](trellis/r0/compute_top.sv) updates the state and the output register on the same accepted edge. If the output register holds a valid result and the receiver is stalled, `in_ready` goes low. The producer must keep its pending step stable. While the output retires, the hardware can replace it with the next result in the same clock.

The [ten routed setup paths](trellis/r0/critical_paths.rpt) fall into two groups.

| Paths | Source → destination | Slack range | Function |
|---|---|---:|---|
| 4 of 10 | Previous metric → next metric | +0.067 to +0.134 ns | Compute and store the next cost |
| 6 of 10 | Job active → start selection → metric | +0.110 to +0.134 ns | Select the initial state when starting a job |

**Arithmetic.** The slowest connection starts at `metric_state_reg_reg[1023]`, which is state 42, bit 15 because 1,023 = 42 × 24 + 15. It ends at `metric_state_reg_reg[508]`, state 21, bit 4. The high bit of one predecessor can affect a low bit of the next state because it can change which of two entire 24-bit candidates wins. The reported seven combinational levels are five CARRY8 cells, dedicated eight-bit carry elements used in arithmetic and comparison, and two six-input lookup tables. The path traverses the sum carry, saturation and comparison logic, then the final data selection. The 72-load carry net costs 0.508 ns and a 49-load selection net costs 0.565 ns. Those two connections account for over half the 2.043 ns routing delay.

**Job launch.** `job_active_reg` determines whether a new job may start. A small gate combines that status with the start request and reset. The resulting `start_fire` tells the state registers when to take their starting costs instead of a computed update. Its 1,554 loads include the selection logic for 1,536 state bits. On the worst path in this family the wire alone takes 2.205 ns to reach the selection logic for bit 1,516, state 63, bit 4. The full data path takes 2.630 ns, leaving 0.110 ns. These loads describe connectivity in the mapped netlist, not 1,554 independent tasks.

## No blocks, ordinary optimization

The [optimization plan](trellis/plan-p0.json) requested explicit per-state arithmetic and local step enables. The [resulting RTL](trellis/r1/compute_top.sv) names the predecessor wiring for each state in a generate loop, creates four 16-state groups, and derives each group's enable from the same `in_fire` handshake. The assignments on lines 105–108 are logically identical. They alone do not establish four physically independent control registers. The new RTL also counts retired results to release the job after the final output. It retains a single holding register for each output field.

| Paths in the [routed report](trellis/r1/critical_paths.rpt) | Source → destination | Slack range | Meaning |
|---|---|---:|---|
| 1 of 10 | Job active → decision 47 | +0.234 ns | Permit an accepted step to refresh the decision snapshot |
| 6 of 10 | Previous metric → next metric | +0.248 to +0.300 ns | Feed the next step |
| 3 of 10 | Previous metric → output metric | +0.256 to +0.290 ns | Save the updated state for the receiver |

**The worst path is now control.** The active flag at slice X117Y118 feeds a 73-load net. It takes 2.325 ns to reach the lookup table in slice X116Y138 that drives the data input of `out_decisions_reg_reg[47]`. The final local wire costs 0.049 ns. The remaining 0.129 ns is clock-to-output delay plus a single lookup table. State 47 compares predecessors 23 and 55. The active flag controls when to capture or retain the comparison. The arithmetic determines which predecessor is cheaper. The report ends at the register's D input, so calling it a clock-enable pin would be inaccurate.

**Arithmetic remains close behind.** The next worst path goes from bit 216 (state 9, bit 0) to bit 436 (state 18, bit 4), with 0.771 ns logic and 1.718 ns routing. The worst snapshot path connects bit 1,181 (state 49, bit 5) to output bit 850 (state 35, bit 10), with 0.833 ns logic and 1.650 ns routing. One predecessor pair supplies both state registers and the output snapshot. This explains why similar arithmetic appears at two sets of destinations. The observed improvement versus the initial build is 167 ps. The reports support a different physical mapping and a change in worst path, but do not isolate the effect of any single source edit.

## Block version, r01

The [block implementation](../../comp-pipe-20261218/runs/n12-08-trellis-acs64/consumer-local-codex-r01/rtl/cp_p3_trellis.sv) uses a one-clock arithmetic loop with a register for the incoming costs and a separate queue after the loop. When the receiver is ready throughout, the sequence is as follows.

| Clock edge | Work performed for step k | What can overlap |
|---|---|---|
| t | Accept the 1,024 cost bits, reserve one result slot and save the step index. | The previous step may be committing. |
| t + 1 | Use the saved costs and the previous metrics to update all 64 state registers and decisions. | Accept step k + 1. |
| t + 2 | Capture the committed snapshot at the queue head, or put it in the tail if another reply is waiting. | Commit step k + 1. |
| t + 3 | The receiver can accept step k from the head. | The head can be replaced on the same edge. |

Lines 11–18 compute two 25-bit sums and compare them **in parallel** with clamping. For the numeric minimum it is safe to select using the raw sums because clamping cannot reverse their order. For the decision bit the block corrects ties at the ceiling. If the nominally cheaper second sum is at least 16,777,215, both clamped candidates are equal and predecessor zero wins. Lines 39–59 control admission, tagging and progress. Lines 61–74 implement the recurrence, and lines 75–78 connect to the queue. The [top-level simulation](../../comp-pipe-20261218/runs/n12-08-trellis-acs64/consumer-local-codex-r01/functional/run.log) reports 23 jobs, 1,518 responses checked, two aborts and three clocks of maximum latency with a ready sink. The archived no-block trials used static verification, so this does not prove equivalence across all three builds.

### How the new queue creates the critical path

The [credit sink](../../comp-pipe-20261218/runs/n12-08-trellis-acs64/consumer-local-codex-r01/rtl/cp_credit_sink.sv) counts accepted steps whose output is still owed. A step may start when fewer than eight reservations are outstanding. This count includes work in flight, a valid head and queued results. It prevents overflow even if the receiver stops suddenly. The first reply normally goes straight into the head register. When the head is occupied, the tail memory holds later snapshots in order. The queue reads its oldest saved row through `rd_ptr` and writes the next free row through `wr_ptr`.

The high-level expression `tail[wr_ptr] <= result_data` on line 83 looks like one write. Physically all 1,622 bits of the snapshot have to go to the **same** selected row on the same edge. The [synthesis and placement log](../../comp-pipe-20261218/runs/n12-08-trellis-acs64/consumer-local-codex-r01/physical/vivado.log) reports an 8 × 1,622 distributed memory implemented as 116 RAM32M16 groups. The [utilization report](../../comp-pipe-20261218/runs/n12-08-trellis-acs64/consumer-local-codex-r01/physical/utilization.rpt) shows 928 lookup tables used as memory. Neither original implementation used any. Relative to the ordinary optimization, the full block build uses 1,462 more lookup tables and 1,109 more flip-flops.

`wr_ptr[2]` is the high address bit that distinguishes rows 0–3 from 4–7. It starts in a flip-flop at X69Y28 and reaches the write-address pins of the memory group storing bits 336–349 at X60Y0. The [routed path](trellis/response_write.rpt) has **1,857 loads** on this net. That count includes physical pin loads, including multiple memory primitives within each group. The queue itself holds only eight reservations. Vivado reports a 0.079 ns flip-flop clock-to-output delay, zero intermediate logic levels and 2.321 ns of wire delay, or **96.7% routing**. The ordinary design never needs to distribute this address because there is only one place for the current snapshot.

The log's `Physopt 32-1132` entries show why the standard optimization step did not eliminate the bottleneck automatically. For write pointer bit 2 the optimizer considered only 118 of the 1,857 loads eligible for its very-high-fanout pass and skipped the net. Similar messages cover the other write and read pointer bits. The follow-up should preserve the original timing constraints.

### What lies behind the first ten paths

All ten entries in the [default report](../../comp-pipe-20261218/runs/n12-08-trellis-acs64/consumer-local-codex-r01/physical/critical_paths.rpt) are pins of that same memory group. To find the next limiting paths, I reopened the existing routed checkpoint with Vivado 2023.2. The [read-only query](trellis/query.tcl) obtained the worst paths between named register sets and one worst setup path per endpoint below 0.600 ns. There was no new placement, route or timing exception. The [endpoint list](trellis/endpoints.tsv) contains 2,482 rows. These are timing pins and must not be counted as independent hardware defects.

| Family in the same routed checkpoint | Worst slack | Logic + route in ns | What physically travels |
|---|---:|---:|---|
| [Tail write address](trellis/response_write.rpt) | +0.223 | 0.079 + 2.321 | Write pointer bit 2 selects the same one of eight rows across the memory. |
| [State feedback](trellis/recurrence.rpt) | +0.225 | 0.738 + 1.776 | State 28 bit 4 affects the choice saved into state 56 bit 20. |
| [Tail read address](trellis/response_read.rpt) | +0.268 | 0.367 + 2.104 | Read pointer bit 0 selects the queued value for head bit 698. |
| [Reset to tail write enable](trellis/input_to_reg.rpt) | +0.295 | 0.179 + 1.860 | Reset changes whether the head can retire, affecting whether a result is written behind it. |
| [Receiver ready to tail write enable](trellis/out_ready.rpt) | +0.320 | 0.154 + 1.860 | Receiver readiness selects direct delivery or queuing. |
| [Job control to state](trellis/input_control.rpt) | +0.363 | 0.333 + 2.042 | The launch signal selects initial metrics for a new job. |
| [Registered costs to state](trellis/cost_metric.rpt) | +0.409 | 0.937 + 1.392 | Bit 896 is the low bit of branch cost 112, state 56's first candidate. |
| [State to decision](trellis/decisions.rpt) | +0.438 | 0.783 + 1.518 | State 20 bit 3 contributes to the predecessor choice for state 41. |
| [State to tail data](trellis/data_to_tail.rpt) | +1.324 | 0.079 + 1.273 | A committed metric bit reaches the memory data input. |
| [State to head data](trellis/data_to_head.rpt) | +1.501 | 0.202 + 1.035 | A committed metric bit reaches the direct response register. |

**Exactly 33 endpoint pins fall below the +0.234 ns comparison target.** Sixteen pins at +0.223 ns and another sixteen at +0.233 ns are served by the same write pointer bit, at different memory sites. The single remaining endpoint is the +0.225 ns state recurrence. The next endpoint is at +0.268 ns. If the write-address delay disappeared and everything else stayed fixed, this route would therefore still trail the ordinary implementation by 9 ps.

The state path starts at slice X49Y5. A 0.545 ns wire reaches the adder at X50Y22. After the first two carry blocks, the intermediate sum bit 8 takes **0.735 ns** to reach the comparison near X55Y2. The comparison result `raw_b` then travels 0.239 ns to a selection gate before the state register at X57Y2. The two longest connections alone consume 1.280 of the 1.776 ns routing delay. This is an arithmetic path sensitive to physical separation between its add and compare logic. No supplied evidence shows that the queue caused that placement. The next state-to-state path is at +0.270 ns.

The read side is also a plausible next bottleneck. The 1,627-load read address takes 1.789 ns to reach the distributed RAM. The head then selects the queued snapshot or the arriving result. For reset and receiver readiness the common write-enable net drives 1,862 loads and takes 1.671 ns. These signals control which slot is used. The much larger slack on the data inputs shows why adding a register to the **data only** would miss the actual problem.

## What the agent should change and how to assess it

1. **Recognize a wide, shallow queue.** Inspect the packed response width, the number of reservations and the actual worst path. A pointer bit terminating on many distributed-memory address pins justifies changing queue structure. A generic rule that attacks every adder or pipelined operation would miss this case.
2. **Keep one atomic response while making control local.** Split the 1,622-bit word into narrower physical slices. Give each slice a synchronized local write pointer, read pointer and selection control. All slices take the same enqueue and dequeue events. A single count may govern reservations. Keep tag, step, decisions and metrics aligned on every push and pop. Check the synthesized result for merged identical pointer registers and avoid preserving unrelated datapath logic. A small registered queue with enough capacity for all in-flight steps is another candidate if pointer distribution remains costly.
3. **Recheck the feedback loop after placement.** The arithmetic must still consume the immediately preceding state every clock. If the lane remains slow, keep each state's adder, raw comparison and final selection near each other. The measured intermediate sum wire makes that a more specific target than splitting the recurrence over two cycles. The next trial has to improve both the memory-address and state paths to win.
4. **Apply the same acceptance test.** Require one step per clock with a ready receiver, the 16-clock latency bound, exact saturation and ties, stable stalled outputs, no stale response after reset, correct job lifetime and unchanged timing constraints. Check a fully routed implementation with nonnegative hold slack and setup **strictly above +0.234 ns**. Report its area and any latency changes. An 11 ps gain alone warrants caution about placement sensitivity.

The [original archive](../../../novel-discovery-20261210/n12-08-trellis-acs64.zip) contains the initial and ordinary builds under `synthesis/av1-r0-p0-v0-attempt5` and `synthesis/av1-r0-p1-v0-attempt10`. The linked extracts preserve their RTL and reports. The block query used the saved r01 checkpoint ([timing report](../../comp-pipe-20261218/runs/n12-08-trellis-acs64/consumer-local-codex-r01/physical/timing_summary.rpt), checkpoint retained locally). The [query log](trellis/query.log) and [register counts](trellis/groups.txt) record the scope of the additional analysis.

## Repair 01 measured result

**The repaired version routed at +0.307 ns setup and +0.013 ns hold.** This gains 0.084 ns against the prior block and 0.073 ns against ordinary optimization. The [new RTL](../runs/n12-08-trellis-acs64/repair-01/rtl/cp_striped_credit_sink.sv) partitions the response into twelve 128-bit slices and one 86-bit slice. All slices see the same reservation, result and retirement. Their empty states agree at reset and every occupancy transition depends only on those shared events, so one slice supplies the external ready and valid signals. The full queue still admits at most eight outstanding results.

| Routed path family | Prior Lego WNS | Repaired Lego WNS | Difference |
|---|---:|---:|---:|
| [Queue write address](trellis-repair01/response_write.rpt) | +0.223 | +0.863 | +0.640 |
| [State feedback](trellis-repair01/recurrence.rpt) | +0.225 | +0.307 | +0.082 |
| [Queue read address](trellis-repair01/response_read.rpt) | +0.268 | +0.409 | +0.141 |
| [Receiver ready to queue write](trellis-repair01/out_ready.rpt) | +0.320 | +0.528 | +0.208 |
| [Job control to state](trellis-repair01/input_control.rpt) | +0.363 | +0.407 | +0.044 |
| [State to decision](trellis-repair01/decisions.rpt) | +0.438 | +0.524 | +0.086 |

The [post-route cell query](trellis-repair01/groups.txt) finds 39 write and 39 read pointer registers, exactly three bits per pointer in 13 queues. The implementation retained the separate drivers. The worst write-address wire drives **152 loads**, down from 1,857 on the former worst write-address wire. Its route delay decreased from 2.321 to 1.679 ns. The reduction on this family is considerably larger than the gain in whole-design WNS because another family now limits the clock.

The [ten slowest paths](../runs/n12-08-trellis-acs64/repair-01/physical/critical_paths.rpt) now consist of seven state updates and three queue head enables. State 18 chooses between the previous costs of states 9 and 41. The worst path starts at bit 1 of state 41 (packed bit 985), passes through the candidate sum and comparison, and ends at bit 6 of state 18 (packed bit 438). The route takes 1.524 ns and eight logic levels take 0.907 ns. Five of the seven state paths share this source and destination state. The remaining two update states 26 and 20. The three control paths at +0.355 ns carry the commit indication to head register enables for slice 5. The arithmetic RTL is unchanged. Its improved margin is an observed placement and mapping effect, with no guarantee of the same value on another build.

The [routed utilization](../runs/n12-08-trellis-acs64/repair-01/physical/utilization.rpt) increased by 157 LUTs and 132 registers versus the previous block, to 8,108 LUTs and 4,431 registers. The [repaired simulation](../runs/n12-08-trellis-acs64/repair-01/functional/run.log) checked 1,518 replies with 23 complete jobs, two aborts, three-cycle ready-sink latency, and one step per cycle. The [initial](../control-checks/n12-08-trellis-acs64/r0/functional/run.log) and [optimized](../control-checks/n12-08-trellis-acs64/r1/functional/run.log) no-block implementations passed the same checker at one-cycle latency. The count of observed responses differs because the two aborted jobs can leave different amounts of work queued.

[Timing and route result](../runs/n12-08-trellis-acs64/repair-01/physical/timing.tsv) · [Checkpoint query](trellis-repair01/query.tcl) · [All write-pointer pin counts](trellis-repair01/write_fanout.tsv)
