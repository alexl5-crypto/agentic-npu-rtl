# Twelve fresh workload trajectories — December 10, 2026

This discovery cohort adds **12 prompts: ten non-GEMM/GEMV workloads, one sparse matrix-vector projection and one affine-quantized GEMM**. All are new requests rather than matrix-size reruns. They share primitives with earlier work where appropriate; the overlap is explicitly recorded below. They are discovery examples, not a held-out comparison or proof of twelve independent optimization families.

**Final outcome: two complete four-tuples, ten architecture/contract stops, zero live workers.** The prompt/driver revision was committed before generation (`5678042`), and all twelve native preflights plus six offline round-policy tests passed. All four physical submissions from the two completed designs routed legally. Functional verification remains NOT_RUN.

These are the original-attempt outcomes. By December 12, the [metadata-recovery child runs](../novel-metadata-recovery-20261210/README.md) completed nine more four-tuples, bringing the distinct-prompt total to **11/12**; decoder check nodes remain on manual hold. The original failed records below are preserved for comparison.

The [latest detailed review](../novel-batch-review-20261212/README.md) combines both lineages, explains every design and optimization round, and identifies known functional failures in histogram and RLE. Tuple completeness and positive routed slack must be interpreted alongside those findings.

| Complete trajectory | Baseline WNS | Round-one WNS | Gain | Outcome |
|---|---:|---:|---:|---|
| Trellis ACS64, 350 MHz | +0.067 ns | +0.234 ns | +0.167 ns | Both implementations pass setup and hold. |
| CSR SpMV32×256, 300 MHz | −2.785 ns | −2.721 ns | +0.064 ns | Both route legally; setup timing still misses. |

The ten stopped designs are FIR, image window, stable sort, compaction, CRC, classifier, histogram, decoder check nodes, RLE and affine GEMM. They stopped in architecture/contract repair before RTL generation and Vivado. Most first contracts omitted required `index_order` metadata; several assigned incompatible signal roles or lifecycle-extension replacement paths. The attempted draft corrections then hit local-patcher restrictions on composite/list edits or duplicate patch paths and exhausted the revision allowance. The original candidates and validation histories are retained in finished-run evidence/state. These ten cases supply front-end failure examples, with no physical PPA point.

The batch made **65 API calls**, with a configured-rate estimated cost of **$7.215**. No calls remain pending and the separate $30 campaign cap was not exhausted. Both completed comparisons came from the ordinary one-round optimization opportunity, not a new guided-versus-unguided experiment.

Every trajectory targets **(RTL0, PPA0, RTL1, PPA1)** at unchanged constraints. A legal route with negative slack supplies a PPA point. An illegal route supplies diagnostics and null PPA. Generation/contract failures and optimizer STOP decisions are retained. [Latest exported status](STATUS.md) · [Machine-readable status](status.json) · [Frozen prompt/cohort manifest](../../cohorts/novel-discovery-20261210.json).

[Campaign and launch manifest](campaign-manifest.json) · [Twelve zero-API preflight results](preflight.json) · [Frozen runtime/driver/config replay support](replay-support.zip) · [Replay-support integrity](replay-support.json). The compact support archive excludes credentials, checkpoints and raw API transports. Lab-local absolute paths identify this run; adapt path bindings explicitly on another machine.

## Workload pool

| Design and prompt | MHz | What makes it different; likely engineering pressure |
|---|---:|---|
| [n12-01 adaptive FIR](../../prompts/novel-discovery-20261210/n12-01-adaptive-fir8x32/request.md) | 350 | Eight channels, 32 accepted-sample history taps and runtime coefficients per beat. Shares dot-product arithmetic, but adds persistent history and stall-sensitive coefficient/sample alignment. |
| [n12-02 image window](../../prompts/novel-discovery-20261210/n12-02-image-window3x3/request.md) | 400 | Streaming 3×3 sums from raw 32×32 frames, with line-buffer reuse, borders and coordinate ordering. |
| [n12-03 stable sort](../../prompts/novel-discovery-20261210/n12-03-stable-sort32/request.md) | 350 | Full stable permutation of 32 key/payload records every clock. Related comparators to argmax, but all payloads/ties must survive a wide network. |
| [n12-04 compaction](../../prompts/novel-discovery-20261210/n12-04-compact32/request.md) | 400 | Stable 32-lane mask compaction, prefix ranks and variable-lane permutation, including empty transactions. |
| [n12-05 packet CRC](../../prompts/novel-discovery-20261210/n12-05-packet-crc512/request.md) | 300 | Explicit 512-bit GF(2) update with packet feedback and one-beat-per-clock throughput; no external CRC convention is left implicit. |
| [n12-06 classifier](../../prompts/novel-discovery-20261210/n12-06-ternary-classifier128/request.md) | 350 | Runtime 128-rule key/mask table, parallel matches and lowest-index priority with atomic configuration. |
| [n12-07 histogram](../../prompts/novel-discovery-20261210/n12-07-histogram16x512/request.md) | 300 | Sixteen arbitrary scatter increments per clock, duplicate destinations and repeated-bin hazards, then complete ordered readout. |
| [n12-08 trellis ACS](../../prompts/novel-discovery-20261210/n12-08-trellis-acs64/request.md) | 350 | 64-state saturating min-plus feedback, predecessor decisions and whole-state outputs for every accepted step. |
| [n12-09 decoder check nodes](../../prompts/novel-discovery-20261210/n12-09-check-node16x12/request.md) | 400 | Sixteen degree-12 leave-one-out magnitude minima and sign parity; equal minima and excluded-edge semantics matter. |
| [n12-10 byte RLE](../../prompts/novel-discovery-20261210/n12-10-byte-rle8/request.md) | 350 | Cross-beat run state, canonical 255-length splitting and bounded variable-rate output packing. Related to compaction, but persistent state crosses transactions. |
| [n12-11 CSR SpMV](../../prompts/novel-discovery-20261210/n12-11-csr-spmv32x256/request.md) | 300 | Still SpMV, but runtime row pointers, empty/skewed rows, repeated columns and four arbitrary vector gathers replace the old dense row-bank schedule. |
| [n12-12 affine GEMM](../../prompts/novel-discovery-20261210/n12-12-affine-gemm8x8/request.md) | 350 | Still GEMM, but unsigned INT8 inputs, signed nine-bit zero-point differences and column bias require different arithmetic. A modest 64-result panel avoids another huge dense-selector benchmark. |

All prompts state computation, public ports, accepted-transfer behavior, reset/restart, exact arithmetic, observable outputs, throughput/latency bounds and resource ceilings. Clock uncertainty is 0.10 ns and I/O delays 0.25 ns. The supplied XDC explicitly creates the `primary` clock before applying those constraints. U280 OOC results do not establish shell/board performance.

These targets are plausible engineering challenges, not a promise that each baseline fails or each prompt is feasible at its requested clock. Passing baselines remain valuable controls. The first ten workloads are not GEMM/GEMV workloads even where they use sums, comparators, memories or products.

## Execution policy

- **GPT-5.3-Codex only**, medium reasoning, standard service tier, output cap 24,576 tokens per call. No alternate-model fallback.
- **Static/lint/elaboration checks only.** No generated testbench, Cocotb or heavy functional rounds. Correctness, throughput and latency are contractual requirements, but functional verification is recorded **NOT_RUN**.
- The source accumulator inspector runs after generated edits. A NO_TRIGGER passes through without an invented manual approval. An inspector-induced rewrite waits for a genuine, source-bound independent Codex review receipt; GPT-5.3 cannot approve itself. This may pause individual cases.
- **At most two physical submissions per design.** A legal baseline receives one ordinary PPA optimization opportunity, including when it passes. If baseline implementation fails, its first native diagnostic-driven repair is labeled study round one. A second failure stops; no third implementation or extra ordinary optimization follows. Infrastructure failures and optimizer STOP may leave incomplete tuples.
- Architecture/review and pre-implementation lint repair are bounded separately: four architecture revisions, three contract-review revisions and three functional/lint repairs. API admission is capped at 14 calls per design and **$30 for this new cohort**, using a separate ledger. Existing campaign caps and ledgers are unchanged. Accounting uses the retained configured token rates; it is not an invoice reconciliation.
- Twelve worker processes are launched; **six** can actively execute the flow at once and the rest wait without API calls. The shared EDA queue admits **two Vivado jobs**, eight threads each, with a three-hour per-submission timeout.

The [opt-in driver](../../scripts/novel_discovery.py) freezes the previously exercised static-only study runtime and latest source inspector/parser into a new artifact root. It preserves the upstream graph's agents and existing routing-recovery machinery. Its round accounting and review pass-through are explicit experimental wrappers; the default production graph is unchanged. [Offline round-policy tests](../../scripts/test_novel_discovery.py).

## Sources and result collection

Lab/artifact root: `/mnt/storage/alex/ppa-guidance-study-20261201/novel-discovery-20261210`. Each design has its request, spec, XDC/config, architecture, snapshots, native synthesis bundles, model usage and completion or stop evidence. Prompt/runtime/driver/constraint hashes are retained in the campaign manifest. The raw pre-inspector source is retained in native attempt snapshots when a rewrite occurs; RTL0 names the source actually handed to the first implementation.

The [collector](../../scripts/collect_novel_discovery.py) builds `data/novel-discovery-20261210/<design>/summary.json`, two exact round references, and compact completed-run evidence ZIPs. Native attempt manifests bind RTL to the PPA reports. Failed-route diagnostic slots remain distinct from accepted routed PPA. Full checkpoints and raw API transports remain in local artifact storage. The token-free watcher runs for at most 48 hours; it collects outcomes and never restarts stopped workers or buys more API calls.

Owner: `codex-coordinator`. The user reported that no other collaborator is launching prompts; ownership and overlap are registered here and in Git. No Teams message is sent by this task.
