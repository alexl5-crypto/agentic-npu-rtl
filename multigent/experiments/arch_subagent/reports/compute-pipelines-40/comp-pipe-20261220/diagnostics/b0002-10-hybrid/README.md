# Hybrid functional comparison • 20 December 2026

The [archived no-block control](../../controls/b0002-10-hybrid/provenance.json) was a later inspector replay. It routed at −2.044 ns worst setup slack at a 4 ns clock. It fails the same arithmetic test used for the new block design. Keep its timing as historical evidence. Use the independently implemented, corrected no-block control for a matched timing comparison once both implementations return.

The [checker](check.py) verifies the archived manifest against its physical result and all six original RTL hashes against the campaign control. It runs the same full-size [top-level testbench](../../../../../../../comp_pipe/tests/tb_p4_hybrid.sv) for each diagnostic arm. The test predicts signed matrix and vector results from the loaded data, issues commands at the public interface and checks status, exact response latency and held responses. No internal DUT signal contributes to the expected value. The original workload's static-only run had no such functional verdict. These are separate diagnostic simulations.

## Two independent arithmetic failures

1. The [archived control](archive/input-hashes.json) correctly returned all 3,072 GEMM elements. On the [first vector reply](archive/functional/run.log), row 0 was 2,147,483,648 instead of 1,073,741,824. Its only nonzero product is (−32,768) × (−32,768), at index 0. Both the GEMV group counter and the registered address start at zero. On the first read, the original sequencer writes the current counter back into the address, so the next read also uses zero. The 128 addresses are 0, 0, 1, …, 126. The missing group 127 follows directly from the RTL. The run stopped at the first mismatch. The checker caught the wrong number while holding ready low, before retirement.
2. The [address-only repair](address-step.diff) advances the registered address together with the counter. This passed all 3,200 elements, the first pair operations, accumulation, and the independent-engine stall scenario. The [final reply](corrected/functional/run.log) after a one-cycle abort and restart was 0x55ea20795b versus 0x54f8030a67 for vector row 1 minus row 47. The excess of 4,062,015,220 matches precisely the three in-flight eight-element group contributions at groups 40, 41, and 42. These equal 1,602,797,372 + 1,682,871,548 + 776,346,300. Reset clears the row accumulators and the issue control. The reduction tree had no reset input, so three old valid bits still enabled accumulation when the restarted job began.

The [two-repair control](control-fixed.diff) changes only the GEMV read address and connects synchronous reset to the three reduction validity registers. It preserves the original unregistered BRAM-to-product-to-first-adder path, all memories, ports and arithmetic stages. No block from the compute library is inserted into the control. The [block candidate](../../runs/b0002-10-hybrid/lego-r01/guide.txt) separately registers this path and propagates validity through the longer datapath.

## Matched comparison

Both the [corrected control](corrected-reset/functional/run.log) and the [block candidate](../../runs/b0002-10-hybrid/lego-r01/functional/run.log) passed 17,090 loads, 3,222 checked replies, and 407 stalled response cycles. They use all three engines concurrently. Matrix and vector done pulses occur at 184 and 136 clocks. Matrix, scalar vector, and paired vector reads take 12, 8 and 9 clocks. These are directed functional checks, not exhaustive equivalence or a timing result.

The [control release](../../runs/b0002-10-hybrid/control-fixed/verification.json) and [block release](../../runs/b0002-10-hybrid/lego-r01/verification.json) bind the same testbench hash to their respective source hashes. The [release script](release_reference.py) checks the source set, passing simulation and shared bench before copying the verification receipt last. The campaign driver handles both physical builds independently at 250 MHz. The original RTL remains unchanged.

To reproduce the three no-block simulations from this directory, set PYTHONPATH to the cohort flow copy and run the following with the study virtual environment. The first two commands intentionally fail on the assertions described above.

```sh
export PYTHONPATH=/home/alex/arch_subagent_experiments_lego_cohort4_20261220
/home/alex/agentic-npu-rtl-team-20261120/.venv/bin/python check.py archive
/home/alex/agentic-npu-rtl-team-20261120/.venv/bin/python check.py corrected
/home/alex/agentic-npu-rtl-team-20261120/.venv/bin/python check.py corrected-reset
```

### Physical outcome of the corrected reference

The same test passes on both sides. The [corrected reference implementation](../../runs/b0002-10-hybrid/control-fixed/physical/vivado.log) stopped in initial routing. Vivado reported 78 unreachable DSP cascade pins in Route 35-278 and 35-7, followed by Route 35-4445. The first 30 were A-cascade bits at DSP48E2_X8Y185, the next 30 A-cascade bits at X10Y185 and 18 B-cascade bits at X11Y185. For example, the placer tried a dedicated connection from row 14, column 30 to column 31 of GEMM engine 0 at X8Y185 → X8Y186. These are hard-wired paths between neighboring multiplier blocks. The router said the required site pin had no connectivity. Congestion warnings also appeared. The immediate exit was the unreachable pins, so the congestion severity alone does not explain it.

The [pre-route −2.274 ns](../../runs/b0002-10-hybrid/control-fixed/physical/pre_route_critical_paths.rpt) on the separate vector path is an estimate. The original −2.044 ns came from a numerically wrong controller. Neither provides a valid routed comparison. The [Lego run](../../runs/b0002-10-hybrid/lego-r01/physical/timing.tsv) retained all 4,096 DSPs, routed with zero errors and met 250 MHz with +0.107 ns setup and +0.019 ns hold. Count one route recovery. A different placement of the control could also succeed. This result alone cannot identify which individual RTL edit avoided the failed site pairing.
