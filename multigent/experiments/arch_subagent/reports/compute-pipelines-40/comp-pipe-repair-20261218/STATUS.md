# Implementation review

Checked 2026-12-18T18:05:37-06:00. All slack values are ns. Only legal routes receive scores. [Analysis](README.md)

| Design | Trial | Status | Setup | Hold | Target to beat | Difference | Improved |
|---|---|---|---:|---:|---:|---:|---|
| b0001-04-stereo | [delayed](control-checks/b0001-04-stereo/delayed/physical/critical_paths.rpt) | PASS | +0.037 | +0.027 | — | — | — |
| b0001-04-stereo | [repair-01](runs/b0001-04-stereo/repair-01/physical/critical_paths.rpt) | PASS | +0.046 | +0.011 | +0.037 | +0.009 | Yes |
| n12-08-trellis-acs64 | [repair-01](runs/n12-08-trellis-acs64/repair-01/physical/critical_paths.rpt) | PASS | +0.307 | +0.013 | +0.234 | +0.073 | Yes |
