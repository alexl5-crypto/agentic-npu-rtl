# Timing families to investigate

Two original one-round trajectories give collaborators small, source-bound starting points. The optimizer's explanation is a hypothesis to check in the attached critical-path reports.

| Proposed family | Design and data | What to inspect |
|---|---|---|
| DSP accumulation chain | [Grouped dot product](../data/trajectories/toy1-d02-groups8x16.json), routed WNS −8.877 → +0.627 ns | The baseline optimizer identified 35 logic levels in the DSP path. Compare the pipeline boundaries in both submitted RTL sets and the endpoints in each routed path report. |
| Cross-engine result enable | [Attention score engines](../data/trajectories/b0001-02-attention.json), routed WNS −0.986 → −0.505 ns | The optimizer attributed the baseline path to a clock enable crossing two SLR boundaries. Group paths by destination and count how often the family occurs before designing a detector. |

Both measurements used static verification. These are ordinary native optimization runs. A guided/control replay and independent functional check are still needed for a claim about a new rule. Ownership is open.

The [cohort-wide failure analysis](../reports/archive-20261207/failure-analysis.md) extends these examples to all 13 routed baseline timing misses, with four passing baselines as controls and the measured round-one results.
