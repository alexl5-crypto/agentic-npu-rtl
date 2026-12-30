# Batch 1 stereo read timing check

The no-block inspector replay reached **+0.022 ns** at 250 MHz. Its archived [manifest](archive/manifest.json) records static checks only. The experiment below tests whether this same hardware computes all 64 terms of a dot product. Neither the archived timing report nor the source RTL was changed. [Source hash check](integrity.txt) · [Testbench](tb_stereo_tail.sv)

## Result

**The archived replay misses the last product of each fresh job. Both cameras return the previous job’s final product instead.** The same test passed after delaying the read qualifier by one clock. Lego r03 also passed.

| Full-size RTL | k = 63 results in each camera, expected 35, 77, 0 | k = 62 controls | Total correct |
|---|---|---:|---:|
| [Archived no-block round 1](run-archive.log) | 0, 35, 77 | 6/6 | 6/12 |
| [Archived RTL with only the response-valid correction](run-delayed.log) | 35, 77, 0 | 6/6 | 12/12 |
| [Lego r03](run-lego03.log) | 35, 77, 0 | 6/6 | 12/12 |
| [Lego repair 01](../stereo-tail-repair01/run-repair.log) | 35, 77, 0 | 6/6 | 12/12 |

The +0.022 ns routed timing value remains a historical comparison target. Treat it as the measured timing of incorrect RTL. The diagnostic simulation isolates this one defect. The [separate Vivado control](../../control-checks/b0001-04-stereo/delayed/physical/timing.tsv) on the corrected RTL subsequently measured +0.037 ns setup and +0.027 ns hold. Passing sampled checks does not prove full equivalence.

## Test design

The test instantiates the complete top with two 40 × 56 engines and K = 64. It writes every A row and B column in both cameras on every job, requests a fresh sum for both cameras together, waits for both done bits, and reads results through the public interface. Each job has two deliberately isolated nonzero products per camera.

- The control output at row 1, column 0 uses only k = 62. A is 2 and B is 3. All three jobs must return 6.
- The output at row 0, column 0 uses only k = 63. B is 7 throughout and A changes from 5 to 11 to 0 across three successive jobs. The required answers are 35, 77 and 0.

Job 1 starts after reset. Jobs 2 and 3 deliberately change the last product without a reset between jobs. This catches a stale final word even if the initial value of an unreset read register is unknown. The scoreboard waits for response valid, so different legal response latencies cannot explain a mismatch.

## Read request and response alignment

In [the archived engine](archive/stereo_gemm_engine.sv), lines 115–116 select the requested k. Lines 164–165 and 184–185 update the synchronous memory output registers on the clock edge. Lines 205 and 211 decide whether to inject those registers into the skew network on the **same** edge, using the current request signal. The skew network therefore sees the **previous** word. The array's row and column delays align matching operands at each multiply.

| Edge | Memory request | Archived skew input | Required skew input |
|---|---|---|---|
| First request | k = 0 | Leftover memory output | No word |
| Second request | k = 1 | k = 0 | k = 0 |
| Last request | k = 63 | k = 62 | k = 62 |
| First drain | None | Zero | k = 63 |

Lines 270–275 switch to drain immediately after the final request. The last returned word stays in the memory output registers until the next job. A fresh sum clears accumulator history, but it cannot stop an old operand product entering that new sum.

The [diagnostic edit](issue_to_reply.diff) delays the read-request bit by one clock and uses that bit to qualify both A and B returns. It leaves the memories, K, drain schedule, arithmetic and output selection unchanged. The [separate physical control](../../control-checks/b0001-04-stereo/delayed) measures this one-bit change independently. The archived timing score belongs only to the archived source.

## Reproduction

The no-block sources were extracted from [the inspector archive](../../../../../data/evidence/inspector-b0001-04-stereo.zip) under `synthesis/av2-r1-p1-v0-attempt10/rtl/`. Lego sources come from [the r03 physical bundle](../../../comp-pipe-20261218/runs/b0001-04-stereo/consumer-local-codex-r03/physical/rtl). Both sets were checked against the RTL hashes and the manifest digest in the corresponding result. Verilator 5.49 simulated the top with default parameters. The archived check intentionally exits with an assertion failure when the six incorrect results are detected.

```sh
python3 verify_sources.py
./check.sh archive
python3 local_correction.py
./check.sh delayed
./check.sh lego03
```
