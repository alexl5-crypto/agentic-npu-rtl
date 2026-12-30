# Routing review loop · December 14, 2026

Four fresh GPT-5.3-Codex candidates are in this run. Each candidate requires a source-bound approval before lint and Vivado. The two-slot Vivado queue uses the original U280 targets: FFN 275 MHz, tracking 225 MHz, hybrid 250 MHz. The experiment accepts legal routing and records setup and hold slack independently.

| Design | Source reviewed before Vivado |
|---|---|
| Batch 1 gated FFN | New variant of the legally routed column gather. Only the temporary row payload capture changed. The reduced 4×8 K4 differential check compared 33 responses, stalls, reset cancellation and immediate read followed by start. |
| Batch 1 tracking | GPT-5.3 reproduced the previously routed 4×4 leaf and staged pairwise gather RTL byte for byte. |
| Batch 2 tracking | GPT-5.3 reproduced the previously routed readout and selected-engine response-wait RTL byte for byte. |
| Batch 2 hybrid | GPT-5.3 reproduced the previously routed local collection and preserved GEMV RAM-bank RTL byte for byte. |

Full arithmetic regression is unrun in this routing experiment. The FFN change leaves the inherited compute logic in place.

The local supervisor checks once an hour and updates [HOURLY_STATUS.md](HOURLY_STATUS.md) and `status.json`. Polling reads local files and uses no API calls. The original source revisions, generation plans, model ledger, review receipts and physical bundles live in this directory. The next generation receives the previous candidate’s failure evidence. Each changed source requires independent review. An exact reference match retains its source-bound focused test evidence, and the fresh Vivado attempt records its own physical result.

An explicit Vivado routing failure on `r01` triggers a metered `r02` generation with the actual congestion and path excerpts saved as `route-feedback.md`. For FFN, the supervisor submits a retry automatically only if the generated tree is byte-identical to the independently reviewed 275 MHz routed reference. A different retry waits for an independent review receipt. Setup misses on legal routes complete the routing objective. RTL retries require evidence of a routing failure.

The review driver is multigent/experiments/arch_subagent/scripts/routing_review_loop.py in the experiment checkout. Individual case directories contain the generation and physical logs. Vivado builds may take several hours.
