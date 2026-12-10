# Unregistered accumulator readout

The [frozen inspector](inspector.py) and [rule contract](rule.json) identify the exact version used for the seven hardware replays. It traces dependencies from PE accumulator banks to a response register, records source locations, and returns a generator hint. It makes zero model calls. The [initial replay results](initial-replay.json) include its measured inspection time by case.

The [later detector revision](followup/inspector.py) tightened index parsing after manual review caught a remaining GEMV selector in the hybrid design. The [offline replay](followup/replay.json) records its results on original and rewritten RTL. The seven physical replay outcomes belong to the frozen version. Neither file changes the default agent graph.

Run `python3 scripts/check_dataset.py` from the study root to exercise the positive and negative RTL fixtures and verify the evidence bundles.

The [physical follow-up](physical-followup/README.md) is a separately versioned report-assisted revision for a tree that is already registered but still fails implementation. It checks actual RAM mapping, command fanout and placed tile spread, and supplies sharpened GPT-5.3 guidance for the [new hybrid trial](../../reports/hybrid-physical-followup-20261209/README.md). It does not change the historical replay attribution or automatically hook the shared graph. [High-level process and outcomes](../../reports/accumulator-inspector-process-20261209.md).
