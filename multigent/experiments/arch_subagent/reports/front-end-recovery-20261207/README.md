# Architecture and review recovery experiment

December 7, 2026. Five original prompts were replayed with GPT-5.3-Codex at medium reasoning effort. Each replay ran the native architect, deterministic contract validation, patcher and contract reviewer, stopping after approval and creation of the RTL handoff context. The [full phase records](results.json) retain stops, subsequent development repairs and API usage. The original 30 trajectories retain their historical results.

| Design | Latest phase | Result | Total architect calls | Total reviewer calls |
|---|---|---|---:|---:|
| b0002-01-qkv | frontend-recovery-20261207 | READY_FOR_RTL | 3 | 2 |
| b0002-02-attention | frontend-recovery-20261207-r3 | READY_FOR_RTL | 19 | 4 |
| b0002-03-gated-ffn | frontend-recovery-20261207-r2 | READY_FOR_RTL | 9 | 3 |
| toy1-h02-groups6x24 | frontend-recovery-20261207 | READY_FOR_RTL | 3 | 1 |
| toy1-h03-groups4x48 | frontend-recovery-20261207 | READY_FOR_RTL | 2 | 2 |

The archived phases account for 36 architect calls and 12 reviewer calls, including unsuccessful attempts. Usage reports total 1,596,972 input tokens and 166,977 output tokens. These are development retries. The experiment measures whether the contract gate can advance after repair.

## Changes and direct regressions

- The SystemVerilog port checker splits declarations and removes default assignments only at the header depth. Comparisons in packed widths and commas inside expressions remain intact. All seven modules in the two saved final QKV/attention responses now match their original manifest port-name sets. [Saved-source checks](offline.json)
- Before approval, reviewer-identified extra interface signals and corresponding top ports can be deleted by stable name in one patch. Surviving declarations retain their protected identity fields. The exact archived H02/H03 patches now restore both lists from 17 to 11 signals. Frozen-contract and unrelated deletions remain rejected by regression fixtures. [Archived patch replay](offline.json)
- Dimensions tagged `range_kind=index` use an exclusive upper bound derived from their named integer count parameter. A literal exclusive bound is supported when no parameter applies. Untagged legacy parameter-value domains retain their inclusive checks. The FFN regression covers counts 2, 32, 64 and 96, and a singleton index domain is covered.
- Draft repairs may append parameter declarations that a module already references and that validation explicitly reports as missing. Ordered scalar appends to the same list can share the `/-` path. Removal operations ignore their unused value field. Regression fixtures exercise approval boundaries and the actual failed append/deletion patterns.
- Architect and reviewer prompts describe one handshake for an atomic multi-bus transaction and use the same index-range convention. Revised candidates are validated again before saving.

## Errors encountered after the first fixes

**H02.** The fresh architecture omitted input/output tags from channel carried-object lists. One architect revision added them, and review approved. Its intended 11-port interface was retained. A temporary schema-file edit interrupted the first retry. The file was corrected, checks rerun and the candidate resumed.

**H03.** The fresh architecture had the intended ports. Review found asynchronous wording for a counter in a synchronous-reset design. One revision corrected the wording, followed by approval.

**QKV.** The first architect response exceeded the experiment's initial 16,384-output-token allowance. The retry used 32,768. Review then requested consistency between parameter legality, loader group widths and command encoding. The architect revised the contract and obtained approval. Its previous parser failure is reproduced separately using the unchanged saved source.

**Gated FFN.** The count/index conflict was resolved. The new architecture referred to undeclared generic memory parameters. After several rejected declaration/list edits it reached review. Review identified contradictory zero-mask start acceptance and unnecessarily broad parameter domains in the fixed build. A patch used an invalid nested artifact path. The first phase reached its architecture cap. A separately recorded continuation corrected the path, resolved the remaining wording and obtained approval.

**Attention.** The new draft tagged a literal-bound group index without a count parameter. Early revisions attempted prohibited rebinding, then removed the tag. Further diagnostics exposed status objects absent from channel metadata and inconsistent producer/consumer references. One proposed fix appended two control-state names to the same operation input list. The patcher rejected repeated `/-` paths, and subsequent numeric-index additions also failed. Two recorded phases exhausted their architecture allowance. The append policy was fixed, and a third phase advanced to review. Review then requested explicit loader mapping, invalid-result read behavior, error triggering and static-only acceptance wording. The final reviewer also questioned whether the numeric default-build bank-index maximum represented other allowed compile-time bank counts. The architect proposed a maximum of two, Python rederived one from the actual default count of one, and the reviewer approved the canonicalized contract. The final prompt wording now makes the default-build versus symbolic-bound interpretation explicit. A regression checks rederivation for counts one and two. That wording clarification followed the live approvals. All three development phases remain in the table above.

**Hybrid follow-up.** Batch 1 hybrid remains deferred. Today's running notes flag its six distinct review findings for further analysis before changing that case's review policy.

## Reproduce and inspect

Each phase ZIP includes the original prompt, contract revisions, final state, experiment receipt, sanitized model-call metadata and an RTL handoff context when approval was obtained. The ZIP index binds each member by SHA-256. Raw transport responses and credentials stay in the lab workspace. The `bundle.path` field in results.json is relative to the experiment root.

Run from the repository root with the original archive mounted. Set API credentials in your environment or pass your own env file.

```bash
python multigent/experiments/arch_subagent/scripts/replay_frontend_contracts.py toy1-h02-groups6x24 --archive-root /path/to/archive-parent --work-root /path/to/new-work-root
```

Use `--resume` for an interrupted phase. Use `--from-state /path/to/state.json` with a new work root for an explicitly separate repair phase. Such a phase records the parent state hash and starts a fresh six-revision allowance. All earlier phase calls remain in the totals.

Validation completed with 122 relevant tests spanning the architecture, patcher, parser, graph and routing-recovery code. Saved-source port matching and approved contracts establish progress to the RTL handoff. RTL generation, elaboration, functional verification and physical implementation are subsequent checks.
