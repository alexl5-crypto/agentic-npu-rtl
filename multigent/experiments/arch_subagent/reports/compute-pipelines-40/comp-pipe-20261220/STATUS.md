# Fourth compute pipeline cohort

Observed 2026-12-21T00:40:12-06:00. [Experiment](README.md) · [Hourly records](review.jsonl) · [Comparison data](review.csv)

Setup slack, hold slack and differences are in ns. Each repair has its own row. Higher setup slack is better. Controls are extra measurements, excluded from the ten. For histogram, Batch 2 tracking and hybrid, only a routed corrected design can supply a numerical target. The archived scores for these three are historical. C03 has no numeric reference. The control thresholds for retries are in the CSV.

| Design | Version | Stage | Archived | Target | Setup | Hold | Difference | Assessment |
|---|---|---|---:|---:|---:|---:|---:|---|
| [n12-07-histogram16x512](runs/n12-07-histogram16x512/control-fixed/physical/critical_paths.rpt) | control-fixed | PASS | +1.612 | — | +0.034 | +0.011 | — | Control |
| [b0002-05-tracking](runs/b0002-05-tracking/control-fixed/physical/critical_paths.rpt) | control-fixed | TIMING_FAILED | -0.195 | — | -0.242 | +0.019 | — | Control |
| [b0002-10-hybrid](runs/b0002-10-hybrid/control-fixed/physical/vivado.log) | control-fixed | IMPLEMENTATION_FAILED | -2.044 | — | — | — | — | Control |
| [c02-upfront-bundle](runs/c02-upfront-bundle/lego-r01/physical/critical_paths.rpt) | lego-r01 | PASS | +0.033 | +0.033 | +0.647 | +0.000 | +0.614 | Higher WNS |
| [c03-upfront-lookup](runs/c03-upfront-lookup/lego-r01/physical/critical_paths.rpt) | lego-r01 | PASS | — | — | +0.372 | +0.018 | — | Recovered route |
| [c04-upfront-pipeline](runs/c04-upfront-pipeline/lego-r01/physical/critical_paths.rpt) | lego-r01 | PASS | +0.035 | +0.035 | +0.619 | +0.000 | +0.584 | Higher WNS |
| [c05-upfront-conv](runs/c05-upfront-conv/lego-r01/physical/critical_paths.rpt) | lego-r01 | PASS | +0.352 | +0.352 | +0.417 | +0.000 | +0.065 | Higher WNS |
| [h06-dot128-500mhz](runs/h06-dot128-500mhz/lego-r01/physical/critical_paths.rpt) | lego-r01 | PASS | +0.223 | +0.223 | +0.513 | +0.000 | +0.290 | Higher WNS |
| [n12-07-histogram16x512](runs/n12-07-histogram16x512/lego-r01/physical/critical_paths.rpt) | lego-r01 | PASS | +1.612 | +0.034 | +0.601 | +0.007 | +0.567 | Higher WNS |
| [toy1-d01-dot64](runs/toy1-d01-dot64/lego-r01/physical/critical_paths.rpt) | lego-r01 | PASS | +0.467 | +0.467 | +1.713 | +0.000 | +1.246 | Higher WNS |
| [b0001-05-tracking](runs/b0001-05-tracking/lego-r01/physical/critical_paths.rpt) | lego-r01 | PASS | -0.572 | -0.572 | +0.061 | +0.019 | +0.633 | Higher WNS |
| [b0002-05-tracking](runs/b0002-05-tracking/lego-r01/physical/critical_paths.rpt) | lego-r01 | TIMING_FAILED | -0.195 | -0.242 | -1.316 | +0.019 | -1.074 | Retried in lego-r02 |
| [b0002-05-tracking](runs/b0002-05-tracking/lego-r02/physical/critical_paths.rpt) | lego-r02 | PASS | -0.195 | -0.242 | +0.069 | +0.019 | +0.311 | Higher WNS |
| [b0002-10-hybrid](runs/b0002-10-hybrid/lego-r01/physical/critical_paths.rpt) | lego-r01 | PASS | -2.044 | — | +0.107 | +0.019 | — | Recovered route |
