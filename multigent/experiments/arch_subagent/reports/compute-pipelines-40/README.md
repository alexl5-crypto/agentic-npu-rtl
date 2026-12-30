# Reusable compute pipelines across 40 FPGA workloads

[All 40 measurements](updated-40.csv) · [RTL library](../../../../comp_pipe/README.md) · [Timing rules](../../../../comp_pipe/timing_rules.py) · [Verification script](verify_results.py) · [Collaborator guide](../../../../../howto.md)

**34 of 40 selected implementations met setup and hold timing.** The best measured block implementation improved worst setup slack (WNS) on all 38 designs with a numerical no-block reference. Two more designs met timing after their controls failed synthesis or routing. The remaining six timing misses all improved. Larger WNS gives more setup margin at the same clock.

The four cohorts include 35 primary workloads and five supplemental benchmarks. Some share kernels at different dimensions or clock rates. These are standalone U280 Vivado 2023.2 results. The table takes the best observed block run per design, sometimes after several attempts. Cases include work by local Codex agents and manual repairs. The numbers cannot establish an autonomous GPT-5.3 success rate, repeatability across placements, or end-to-end application speedup.

## Read the evidence

Choose a design name to see its selected trial, including the RTL, simulation receipt and implementation inputs. The two slack columns link directly to the corresponding post-route reports. Times are in ns. The control is the strongest applicable prior comparison, including guided or inspector runs where available. [The first 30 trials and controls](comp-pipe-summary-20261218/README.md), [two subsequent repairs](comp-pipe-repair-20261218/README.md) and [the final ten workloads](comp-pipe-20261220/RESULTS.md) explain how the selections changed.

| Design and RTL | No-block WNS | Block WNS | Gain | Block hold | Block attempts | Timing |
|---|---:|---:|---:|---:|---:|---|
| [b0001-01-qkv](comp-pipe-20261217/runs/b0001-01-qkv/consumer-local-codex-r02) | [-0.490](no-block/b0001-01-qkv/timing_summary.rpt) | [+0.024](comp-pipe-20261217/runs/b0001-01-qkv/consumer-local-codex-r02/physical/timing_summary.rpt) | +0.514 | +0.019 | 5 | Pass |
| [b0001-02-attention](comp-pipe-20261217/runs/b0001-02-attention/consumer-local-codex-r02) | [-0.505](no-block/b0001-02-attention/timing_summary.rpt) | [+0.057](comp-pipe-20261217/runs/b0001-02-attention/consumer-local-codex-r02/physical/timing_summary.rpt) | +0.562 | +0.028 | 4 | Pass |
| [b0001-06-gru](comp-pipe-20261215/runs/b0001-06-gru/consumer-local-codex-r01) | [-1.292](no-block/b0001-06-gru/timing_summary.rpt) | [-0.650](comp-pipe-20261215/runs/b0001-06-gru/consumer-local-codex-r01/physical/timing_summary.rpt) | +0.642 | +0.039 | 3 | Setup miss |
| [b0001-09-two-tower](comp-pipe-20261215/runs/b0001-09-two-tower/lut-reduction) | [-0.188](no-block/b0001-09-two-tower/timing_summary.rpt) | [+0.250](comp-pipe-20261215/runs/b0001-09-two-tower/lut-reduction/physical/timing_summary.rpt) | +0.438 | +0.044 | 2 | Pass |
| [b0002-07-lstm](comp-pipe-20261215/runs/b0002-07-lstm/fixed-source) | [-0.835](no-block/b0002-07-lstm/timing_summary.rpt) | [-0.559](comp-pipe-20261215/runs/b0002-07-lstm/fixed-source/physical/timing_summary.rpt) | +0.276 | +0.042 | 1 | Setup miss |
| [n12-02-image-window3x3](comp-pipe-20261215/runs/n12-02-image-window3x3/r03) | [-0.183](no-block/n12-02-image-window3x3/timing_summary.rpt) | [+0.894](comp-pipe-20261215/runs/n12-02-image-window3x3/r03/physical/timing_summary.rpt) | +1.077 | +0.014 | 2 | Pass |
| [n12-04-compact32](comp-pipe-20261215/runs/n12-04-compact32/r02) | [-0.839](no-block/n12-04-compact32/timing_summary.rpt) | [+0.441](comp-pipe-20261215/runs/n12-04-compact32/r02/physical/timing_summary.rpt) | +1.280 | +0.005 | 2 | Pass |
| [n12-10-byte-rle8](comp-pipe-20261215/runs/n12-10-byte-rle8/r01) | [-3.324](no-block/n12-10-byte-rle8/timing_summary.rpt) | [+0.925](comp-pipe-20261215/runs/n12-10-byte-rle8/r01/physical/timing_summary.rpt) | +4.249 | +0.015 | 2 | Pass |
| [n12-11-csr-spmv32x256](comp-pipe-20261215/runs/n12-11-csr-spmv32x256/fixed-source) | [-2.721](no-block/n12-11-csr-spmv32x256/timing_summary.rpt) | [+0.913](comp-pipe-20261215/runs/n12-11-csr-spmv32x256/fixed-source/physical/timing_summary.rpt) | +3.634 | +0.002 | 3 | Pass |
| [toy1-d04-argmax64](comp-pipe-20261215/runs/toy1-d04-argmax64/r03) | [+1.181](no-block/toy1-d04-argmax64/timing_summary.rpt) | [+1.577](comp-pipe-20261215/runs/toy1-d04-argmax64/r03/physical/timing_summary.rpt) | +0.396 | +0.011 | 2 | Pass |
| [b0001-07-lstm](comp-pipe-20261217/runs/b0001-07-lstm/consumer-local-codex-r02) | [-1.638](no-block/b0001-07-lstm/timing_summary.rpt) | [+0.170](comp-pipe-20261217/runs/b0001-07-lstm/consumer-local-codex-r02/physical/timing_summary.rpt) | +1.808 | +0.028 | 1 | Pass |
| [b0002-06-gru](comp-pipe-20261217/runs/b0002-06-gru/consumer-local-codex-r02) | [-1.611](no-block/b0002-06-gru/timing_summary.rpt) | [-1.422](comp-pipe-20261217/runs/b0002-06-gru/consumer-local-codex-r02/physical/timing_summary.rpt) | +0.189 | +0.045 | 1 | Setup miss |
| [b0002-09-two-tower](comp-pipe-20261217/runs/b0002-09-two-tower/consumer-local-codex-r02) | [-2.731](no-block/b0002-09-two-tower/timing_summary.rpt) | [+0.236](comp-pipe-20261217/runs/b0002-09-two-tower/consumer-local-codex-r02/physical/timing_summary.rpt) | +2.967 | +0.037 | 1 | Pass |
| [n12-06-ternary-classifier128](comp-pipe-20261217/runs/n12-06-ternary-classifier128/consumer-local-codex-r02) | [-1.105](no-block/n12-06-ternary-classifier128/timing_summary.rpt) | [+0.373](comp-pipe-20261217/runs/n12-06-ternary-classifier128/consumer-local-codex-r02/physical/timing_summary.rpt) | +1.478 | +0.005 | 1 | Pass |
| [n12-12-affine-gemm8x8](comp-pipe-20261217/runs/n12-12-affine-gemm8x8/consumer-local-codex-r03) | [-2.509](no-block/n12-12-affine-gemm8x8/timing_summary.rpt) | [+0.167](comp-pipe-20261217/runs/n12-12-affine-gemm8x8/consumer-local-codex-r03/physical/timing_summary.rpt) | +2.676 | +0.016 | 2 | Pass |
| [toy1-d02-groups8x16](comp-pipe-20261217/runs/toy1-d02-groups8x16/consumer-local-codex-r02) | [+0.627](no-block/toy1-d02-groups8x16/timing_summary.rpt) | [+1.555](comp-pipe-20261217/runs/toy1-d02-groups8x16/consumer-local-codex-r02/physical/timing_summary.rpt) | +0.928 | +0.000 | 1 | Pass |
| [toy1-d03-gemv32x128](comp-pipe-20261217/runs/toy1-d03-gemv32x128/consumer-local-codex-r02) | [-5.073](no-block/toy1-d03-gemv32x128/timing_summary.rpt) | [+0.577](comp-pipe-20261217/runs/toy1-d03-gemv32x128/consumer-local-codex-r02/physical/timing_summary.rpt) | +5.650 | +0.000 | 1 | Pass |
| [toy1-d05-dot64-500mhz](comp-pipe-20261217/runs/toy1-d05-dot64-500mhz/consumer-local-codex-r02) | [+0.130](no-block/toy1-d05-dot64-500mhz/timing_summary.rpt) | [+0.440](comp-pipe-20261217/runs/toy1-d05-dot64-500mhz/consumer-local-codex-r02/physical/timing_summary.rpt) | +0.310 | +0.000 | 1 | Pass |
| [toy1-h04-gemv48x192](comp-pipe-20261217/runs/toy1-h04-gemv48x192/consumer-local-codex-r02) | [-3.362](no-block/toy1-h04-gemv48x192/timing_summary.rpt) | [+0.575](comp-pipe-20261217/runs/toy1-h04-gemv48x192/consumer-local-codex-r02/physical/timing_summary.rpt) | +3.937 | +0.000 | 1 | Pass |
| [toy1-h05-argmax96](comp-pipe-20261217/runs/toy1-h05-argmax96/consumer-local-codex-r02) | [+1.395](no-block/toy1-h05-argmax96/timing_summary.rpt) | [+1.639](comp-pipe-20261217/runs/toy1-h05-argmax96/consumer-local-codex-r02/physical/timing_summary.rpt) | +0.244 | +0.010 | 1 | Pass |
| [b0001-03-gated-ffn](comp-pipe-20261218/runs/b0001-03-gated-ffn/consumer-local-codex-r01) | [-0.520](no-block/b0001-03-gated-ffn/timing_summary.rpt) | [-0.268](comp-pipe-20261218/runs/b0001-03-gated-ffn/consumer-local-codex-r01/physical/timing_summary.rpt) | +0.252 | +0.019 | 1 | Setup miss |
| [b0001-04-stereo](comp-pipe-repair-20261218/runs/b0001-04-stereo/repair-01) | [+0.037](no-block/b0001-04-stereo/timing_summary.rpt) | [+0.046](comp-pipe-repair-20261218/runs/b0001-04-stereo/repair-01/physical/timing_summary.rpt) | +0.009 | +0.011 | 4 | Pass |
| [b0001-08-beamforming](comp-pipe-20261218/runs/b0001-08-beamforming/consumer-local-codex-r01) | [-0.814](no-block/b0001-08-beamforming/timing_summary.rpt) | [-0.109](comp-pipe-20261218/runs/b0001-08-beamforming/consumer-local-codex-r01/physical/timing_summary.rpt) | +0.705 | +0.041 | 1 | Setup miss |
| [b0002-04-stereo](comp-pipe-20261218/runs/b0002-04-stereo/consumer-local-codex-r03) | [-1.225](no-block/b0002-04-stereo/timing_summary.rpt) | [-0.223](comp-pipe-20261218/runs/b0002-04-stereo/consumer-local-codex-r03/physical/timing_summary.rpt) | +1.002 | +0.015 | 3 | Setup miss |
| [b0002-08-beamforming](comp-pipe-20261218/runs/b0002-08-beamforming/consumer-local-codex-r01) | [-2.390](no-block/b0002-08-beamforming/timing_summary.rpt) | [+0.037](comp-pipe-20261218/runs/b0002-08-beamforming/consumer-local-codex-r01/physical/timing_summary.rpt) | +2.427 | +0.039 | 1 | Pass |
| [n12-01-adaptive-fir8x32](comp-pipe-20261218/runs/n12-01-adaptive-fir8x32/consumer-local-codex-r01) | [+0.236](no-block/n12-01-adaptive-fir8x32/timing_summary.rpt) | [+0.513](comp-pipe-20261218/runs/n12-01-adaptive-fir8x32/consumer-local-codex-r01/physical/timing_summary.rpt) | +0.277 | +0.000 | 1 | Pass |
| [n12-03-stable-sort32](comp-pipe-20261218/runs/n12-03-stable-sort32/consumer-local-codex-r01) | [+0.174](no-block/n12-03-stable-sort32/timing_summary.rpt) | [+0.548](comp-pipe-20261218/runs/n12-03-stable-sort32/consumer-local-codex-r01/physical/timing_summary.rpt) | +0.374 | +0.006 | 1 | Pass |
| [n12-05-packet-crc512](comp-pipe-20261218/runs/n12-05-packet-crc512/consumer-local-codex-r01) | [+1.046](no-block/n12-05-packet-crc512/timing_summary.rpt) | [+1.646](comp-pipe-20261218/runs/n12-05-packet-crc512/consumer-local-codex-r01/physical/timing_summary.rpt) | +0.600 | +0.014 | 1 | Pass |
| [n12-08-trellis-acs64](comp-pipe-repair-20261218/runs/n12-08-trellis-acs64/repair-01) | [+0.234](no-block/n12-08-trellis-acs64/timing_summary.rpt) | [+0.307](comp-pipe-repair-20261218/runs/n12-08-trellis-acs64/repair-01/physical/timing_summary.rpt) | +0.073 | +0.013 | 2 | Pass |
| [toy1-h01-dot96](comp-pipe-20261218/runs/toy1-h01-dot96/consumer-local-codex-r01) | [+0.333](no-block/toy1-h01-dot96/timing_summary.rpt) | [+1.771](comp-pipe-20261218/runs/toy1-h01-dot96/consumer-local-codex-r01/physical/timing_summary.rpt) | +1.438 | +0.000 | 1 | Pass |
| [b0001-05-tracking](comp-pipe-20261220/runs/b0001-05-tracking/lego-r01) | [-0.572](no-block/b0001-05-tracking/timing_summary.rpt) | [+0.061](comp-pipe-20261220/runs/b0001-05-tracking/lego-r01/physical/timing_summary.rpt) | +0.633 | +0.019 | 1 | Pass |
| [b0002-05-tracking](comp-pipe-20261220/runs/b0002-05-tracking/lego-r02) | [-0.242](no-block/b0002-05-tracking/timing_summary.rpt) | [+0.069](comp-pipe-20261220/runs/b0002-05-tracking/lego-r02/physical/timing_summary.rpt) | +0.311 | +0.019 | 2 | Pass |
| [b0002-10-hybrid](comp-pipe-20261220/runs/b0002-10-hybrid/lego-r01) | [Routing failed](comp-pipe-20261220/diagnostics/b0002-10-hybrid/README.md) | [+0.107](comp-pipe-20261220/runs/b0002-10-hybrid/lego-r01/physical/timing_summary.rpt) | — | +0.019 | 1 | Pass |
| [n12-07-histogram16x512](comp-pipe-20261220/runs/n12-07-histogram16x512/lego-r01) | [+0.034](no-block/n12-07-histogram16x512/timing_summary.rpt) | [+0.601](comp-pipe-20261220/runs/n12-07-histogram16x512/lego-r01/physical/timing_summary.rpt) | +0.567 | +0.007 | 1 | Pass |
| [toy1-d01-dot64](comp-pipe-20261220/runs/toy1-d01-dot64/lego-r01) | [+0.467](no-block/toy1-d01-dot64/timing_summary.rpt) | [+1.713](comp-pipe-20261220/runs/toy1-d01-dot64/lego-r01/physical/timing_summary.rpt) | +1.246 | +0.000 | 1 | Pass |
| [c02-upfront-bundle](comp-pipe-20261220/runs/c02-upfront-bundle/lego-r01) | [+0.033](no-block/c02-upfront-bundle/timing_summary.rpt) | [+0.647](comp-pipe-20261220/runs/c02-upfront-bundle/lego-r01/physical/timing_summary.rpt) | +0.614 | +0.000 | 1 | Pass |
| [c04-upfront-pipeline](comp-pipe-20261220/runs/c04-upfront-pipeline/lego-r01) | [+0.035](no-block/c04-upfront-pipeline/timing_summary.rpt) | [+0.619](comp-pipe-20261220/runs/c04-upfront-pipeline/lego-r01/physical/timing_summary.rpt) | +0.584 | +0.000 | 1 | Pass |
| [c05-upfront-conv](comp-pipe-20261220/runs/c05-upfront-conv/lego-r01) | [+0.352](no-block/c05-upfront-conv/timing_summary.rpt) | [+0.417](comp-pipe-20261220/runs/c05-upfront-conv/lego-r01/physical/timing_summary.rpt) | +0.065 | +0.000 | 1 | Pass |
| [h06-dot128-500mhz](comp-pipe-20261220/runs/h06-dot128-500mhz/lego-r01) | [+0.223](no-block/h06-dot128-500mhz/timing_summary.rpt) | [+0.513](comp-pipe-20261220/runs/h06-dot128-500mhz/lego-r01/physical/timing_summary.rpt) | +0.290 | +0.000 | 1 | Pass |
| [c03-upfront-lookup](comp-pipe-20261220/runs/c03-upfront-lookup/lego-r01) | [Synthesis failed](comp-pipe-20261220/controls/c03-upfront-lookup/result.json) | [+0.372](comp-pipe-20261220/runs/c03-upfront-lookup/lego-r01/physical/timing_summary.rpt) | — | +0.018 | 1 | Pass |

## Limits of the comparison

The original runs included static-only experiments. Several archived implementations had arithmetic, alignment or scheduling bugs. The study uses corrected controls where available, including Batch 1 stereo, histogram, Batch 2 tracking and hybrid. Other comparisons measure a combined change in correctness and timing. A valid simulation receipt for the candidate does not establish functional equivalence with every historical control. Read the [first-cohort caveats](../../../../comp_pipe/README.md) and [last-cohort control diagnostics](comp-pipe-20261220/README.md#validity-of-the-no-block-controls) before attributing a gain to one change. The two recoveries have no numerical gain.

## Verify a checkout

From the repository root, use Python 3.11 or later.

```bash
python3 multigent/experiments/arch_subagent/reports/compute-pipelines-40/verify_results.py
```

The checker reads the 40 routed summaries, setup paths, route counts, resource limits, source and testbench hashes, and 38 matched control reports. It checks the two failed control records separately. This is an offline evidence check. No model, FPGA tools or private mounts are required.

To run an independent simulation with Verilator, a C++ compiler, make and the project's Python environment, copy one trial to a new directory. The following example tests the 64-lane dot product without overwriting the archived run.

```bash
trial=multigent/experiments/arch_subagent/reports/compute-pipelines-40/comp-pipe-20261220/runs/toy1-d01-dot64/lego-r01
scratch=$(mktemp -d)
cp -R "$trial/rtl" "$trial/experiment.json" "$scratch"
python3 -m multigent.comp_pipe.bench verify "$scratch"
cat "$scratch/functional/run.log"
```

## Trial history

- [Readout recovery study](../patchup-evaluation-20261214/README.md) and [six follow-up runs](routing-review-loop-20261214/HOURLY_STATUS.md) with the [paired replay](fixed-patchup-replay-20261214/README.md)
- [First ten workloads](comp-pipe-20261215/STATUS.md) and [attention and QKV timing analysis](../../../../comp_pipe/attention-qkv-architecture-and-timing-20261217.md)
- [Second cohort](comp-pipe-20261217/README.md) and [third cohort](comp-pipe-20261218/RESULTS.md)
- [Early 30-design table](comp-pipe-summary-20261218/designs.csv), [attempt history](comp-pipe-summary-20261218/trials.csv) and [updated 30](comp-pipe-repair-20261218/updated-30.csv)
- [Final cohort trial history](comp-pipe-20261220/STATUS.md) and [tracking repair](comp-pipe-20261220/runs/b0002-05-tracking/diagnosis.md)
- [Pilot slides and speaker notes](../../../../../presentations/) reflect their dates and earlier study sizes.

The table at the top of this directory supersedes all earlier snapshots. The archived scripts, JSON receipts and raw tool reports can retain original machine paths and timestamps. Use the relative links and CSV in this directory when browsing a clone. The earlier campaign drivers document the lab setup. Live model runs require a separately configured account. This export excludes API transport traces, private launchers, budgets, compiled outputs, binary checkpoints and bulky repeated tool logs. Failed build logs retain relevant diagnostics. The physical recipes and results remain available with the sources.
