# R65fix to R67: source each score token from its own QK row stripe

**Success category:** measured improvement between completed legal full-shell routes. The final result still fails the requested 325-MHz setup constraint.

## Abstraction and players

A receiving register placed near its consumer does not remove a long path from a distant source. When each consumer has a corresponding nearby producer with the same token schedule, use that local source and preserve both ends of the ownership boundary.

| Player | Actual RTL | Function |
| --- | --- | --- |
| Four numerical producers | QK row stripes in `qk_pingpong_overlap_grid_64x64` | Each produces scores for sixteen query rows. |
| Old shared source | Tile 0's drain-valid/row | Originally supplied all softmax groups' score tokens. |
| New local sources | `engine_drain_valid[4*group]` and corresponding row slices | Takes tokens from tiles 0, 4, 8, and 12. |
| Public local token outputs | `score_valid_group_o`, `score_row_group_o` | Carries each stripe's own timing/row identity. |
| Boundary and consumers | Group score token registers and matching softmax group | Captures score data with its valid/row tag and processes that row. |

## Older and newer designs

Earlier changes already created score-valid and row receivers near each softmax group. All receivers still depended on tile 0 in SLR0. The SLR2 receiver's D input therefore remained a long one-clock source-to-receiver route.

R67 exposed one token from the first engine in each row stripe and captured that token beside the corresponding score-data stripe. Existing QK/softmax placement assigned groups to regions 0/1/2/1. Source token registers were protected so synthesis could not merge equivalent sources back into tile 0.

```text
Old: tile 0 token → local receiver_0, receiver_1, receiver_2, receiver_3
New: tile 0  → group 0 receiver
     tile 4  → group 1 receiver
     tile 8  → group 2 receiver
     tile 12 → group 3 receiver
```

## Trigger

Identify a negative, interconnect-dominated producer-token→group receiver path where source and receiver represent different row stripes/regions. Then determine whether an equivalent token already exists in the numerical producer belonging to the destination. R63's formal placed report showed tile 0 `draining_q`→group-2 score valid at **−0.598 ns**, with **97.5%** interconnect delay. R65 removed a separate credit regression but inherited the shared score-token source.

This is a source-locality rule. Merely adding more destination copies or another stage to the same distant source does not reproduce it.

## Safety conditions and resolution

Require all selected stripe sources to have equivalent valid/row schedules under legal feeding, stalls, drain overlap, and reset. Preserve the existing capture edge and the numerical stripe mapping. A local row number must identify that local group's row, rather than another global row coordinate convention.

```text
For every active group g:
    stripe_valid_g(t) = reference_valid(t)
    stripe_valid_g(t) → stripe_row_g(t) = reference_row(t)
    score_data_stripe_g and token_g refer to the same drain clock
```

Expose per-stripe outputs, connect the matching receiver, and preserve the originating drain-valid/row registers. Keep scalar outputs for existing shared accounting and equivalence assertions. Apply the existing producer/softmax group region map and verify source as well as destination sites. No arithmetic, buffer depth, memory interface, or intended pipeline clock changes.

## Checks and historical outcome

The source checks confirm the selected 4×group engine indices and local outputs; the recorded regression checks agreement with the scalar token throughout active cycles. R67's archived log has **14 PASS cases** and retains the 2,783-clock ideal eight-panel schedule. The physical hooks require four distinct source valid registers and sixteen source row bits, in addition to the receiving score tokens.

R65fix→R67 routed WNS improved **−0.330 → −0.012 ns**, with setup failures **4,982 → 9**. Hold passed at +0.006 ns and routing was legal. The remaining worst path was a numerical score-data connection from tile 11 in SLR2 to a register in SLR1. The setup gate prevented board programming, so there is no R67 board throughput/correctness measurement. The whole-design routed gain includes placement changes and cannot be identified with one net's removed delay alone. [R67 contract and completed route](/home/alex/mnt/storage/alex_stage6_timing_loop_r67_local_score_20261123/docs/timing_loop_r67_local_score_architecture_and_plan.md).

<!-- AUDIT -->

## Direct audit for this document

The following matched-stage timing values were read directly from the archived summaries. A resource-success case may still regress in this table.

| Snapshot | Setup WNS | Setup TNS | Failing setup endpoints | Stage |
| --- | ---: | ---: | ---: | --- |
| [r65fix_routed](/home/alex/mnt/storage/alex_stage6_timing_loop_20261119_artifacts/r65fix_resume1/impl_1_hw_bb_locked_timing_summary_routed.rpt) | -0.330 ns | -337.189 ns | 4,982 | routed |
| [r67_routed](/home/alex/mnt/storage/alex_stage6_timing_loop_20261119_artifacts/r67_resume1/impl_1_hw_bb_locked_timing_summary_routed.rpt) | -0.012 ns | -0.030 ns | 9 | routed |

These are matches in the named archived worst-path samples under the stated screening policy, not whole-design family totals. A zero in one subfamily is retained; it is not replaced with a guessed count.

| Archived sample | Candidate signature | Matching failing paths | Worst slack |
| --- | --- | ---: | ---: |
| [r48_setup_paths_placed.rpt](/home/alex/mnt/storage/alex_stage6_timing_loop_20261119_artifacts/r63/r48_setup_paths_placed.rpt) | score_source | 1 | -0.598 ns |

The following actual source locations were checked. These are structural checks, not a new end-to-end proof.

| Snapshot/source | Checked concrete logic |
| --- | --- |
| [R67 qk_pingpong_overlap_grid_64x64.sv](/home/alex/mnt/storage/alex_stage6_timing_loop_r67_local_score_20261123/rtl/qk_pingpong_overlap_grid_64x64.sv:54) | `score_valid_group_o[group] = engine_drain_valid[4*group];` |
| [R67 qk_pingpong_overlap_grid_64x64.sv](/home/alex/mnt/storage/alex_stage6_timing_loop_r67_local_score_20261123/rtl/qk_pingpong_overlap_grid_64x64.sv:55) | `score_row_group_o[4*group +: 4]` |
| [R67 sparse_attention_overlap_64x128_pv32.sv](/home/alex/mnt/storage/alex_stage6_timing_loop_r67_local_score_20261123/rtl/sparse_attention_overlap_64x128_pv32.sv:43) | `score_valid_group_q` |

Source/report hashes and verification limits are recorded in [audit.json](/home/alex/r67_optimization_rules_20261201/audit.json). All hardware results cited here are preserved historical results.
