"""Build a read-only, lineage-preserving status table for the 42 primary IDs."""
from pathlib import Path
import csv
import hashlib
import json

STUDY = Path(__file__).resolve().parents[1]
REPO = STUDY.parents[2]
DATE = '20261214'
OUT = STUDY / 'reports' / f'design-status-{DATE}'


def load(path):
    return json.loads(path.read_text())


def fmt(x):
    return f'{x:+.3f}' if x is not None else '—'


def bits(rounds, newer=False):
    result = []
    for r in rounds:
        result += [bool(r.get('rtl') if newer else r.get('rtl_available')), r.get('ppa') is not None]
    return ''.join('1' if x else '0' for x in result)


def wns(rounds):
    return [r['ppa']['wns_ns'] if r.get('ppa') else None for r in rounds]


def pair_text(values):
    return ' → '.join(fmt(x) for x in values)


ROUTING = {
    'b0001-03-gated-ffn': (
        'Latest fine-tree candidate: route_design aborted at congestion level 7. Earlier legal −0.520 ns source retained; separate operand-wavefront correctness defect remains.',
        'First rewrite worsened conflicts 134,054→158,487. Later baseline repair routed at −0.520; newer refined tree failed routing. No full replay tuple.'),
    'b0001-04-stereo': (
        'Replay round one passes setup (+0.022 ns); old worker waits at post-implementation review. Full arithmetic verification NOT_RUN.',
        'First rewrite recovered illegal routing (21,470 conflicts) to legal −1.563 ns; one ordinary optimizer round reached +0.022. Full replay tuple.'),
    'b0001-05-tracking': (
        'Latest refined r2 routes but misses setup (−0.572 ns). Earlier native repair was rejected for changing protected startup/clear behavior.',
        'First rewrite worsened 4→98,656 conflicts. Sharpened local/registered merge guidance later recovered routing at −0.572. One new physical point, not a full tuple.'),
    'b0001-06-gru': (
        'Replay round one still misses setup (−1.292 ns); old worker waits at post-implementation review.',
        'First rewrite recovered 26,096-conflict route to legal −1.292; ordinary round one stayed −1.292. Operand delivery also implicated; selector-only attribution unresolved.'),
    'b0002-04-stereo': (
        'Replay round one still misses setup (−1.225 ns); old worker waits at post-implementation review.',
        'First rewrite recovered 298,117-conflict route to legal −1.813; ordinary round one improved to −1.225. Full replay tuple.'),
    'b0002-05-tracking': (
        'Latest refined r1 routes but misses setup (−0.195 ns); request-index distribution remains critical. Old replay worker is parked on an earlier failed result.',
        'First rewrite/native retry failed routing. Sharpened local/registered guidance recovered legal routing at −0.195. One new point, not a full tuple.'),
    'b0002-10-hybrid': (
        'Latest combined follow-up legally routes but misses setup (−2.044 ns). Readout-only r4 previously aborted routing; full arithmetic verification NOT_RUN.',
        'Initial rewrite halted: GEMV selector remained, a detector false negative. Later readout-only candidate failed routing. Physical memory/locality detector + generator follow-up routed at −2.044; 4,096 DSPs, 338 BRAM tiles. Combined intervention.'),
}

NOVEL_OUTCOMES = {
    'n12-01-adaptive-fir8x32': 'Local enable coding: +0.179→+0.236; both timing passes.',
    'n12-02-image-window3x3': 'Balanced row sums: −0.183→−0.279; wire delay outweighed lower logic delay.',
    'n12-03-stable-sort32': 'Stage-local CE coding: +0.149→+0.174; both pass, no proven independent physical CE trees.',
    'n12-04-compact32': 'Unregistered 4×8 hierarchy: −0.839→−2.423; LUTs 12,043→24,979.',
    'n12-05-packet-crc512': 'Result-write control refactor: +0.795→+1.046; both pass.',
    'n12-06-ternary-classifier128': 'Grouped priority network: −1.914→−1.105; improvement, still misses.',
    'n12-07-histogram16x512': 'Streamer CE refactor: +1.320→+1.612, but counter datapath was removed by synthesis due to the unchanged read-bound bug.',
    'n12-08-trellis-acs64': 'Lane-local ACS/control: +0.067→+0.234; both pass.',
    'n12-10-byte-rle8': 'Packer/count/ready rewrite: −3.324→−3.510; deep dependence remains. Legal partial-final packets malformed in baseline and blocked in round one.',
    'n12-11-csr-spmv32x256': 'Registered final-row write: −2.785→−2.721; small slack improvement, still misses. Syntax repair preceded baseline.',
    'n12-12-affine-gemm8x8': 'Shared operand differences + DSP-intended products: −3.577→−2.509; DSP count 0→64, still misses.',
}


def build():
    OUT.mkdir(parents=True, exist_ok=True)
    archived = [load(p) for p in sorted((STUDY / 'data/trajectories').glob('*.json'))]
    primary = [a for a in archived if a['category'] in ['gemm_original', 'toy_original']]
    replays = {a['run_id'].removeprefix('inspector-'): a for a in archived if a['category'] == 'inspector_replay'}
    with (STUDY / 'reports/serial-reduction-family-20261209/coverage.csv').open() as f:
        serial = {r['design']: r for r in csv.DictReader(f)}
    frontend = {}
    for a in load(STUDY / 'reports/front-end-recovery-20261207/results.json'):
        frontend[a['run_id']] = a
    rows = []
    for a in primary:
        rid = a['run_id']
        replay = replays.get(rid)
        selected = a
        if replay and bits(replay['rounds']).count('1') > bits(a['rounds']).count('1'):
            selected = replay
        values = wns(selected['rounds'])
        complete = bool(selected['complete_native_tuple'])
        ordinary = 'Measured; primary'
        if not a['complete_native_tuple']:
            ordinary = 'Plan only; no round-one RTL/PPA' if a['proposal'].get('action') == 'OPTIMIZE' else 'Not reached / no plan retained'
        if selected is replay:
            ordinary = 'Measured; inspector replay' if complete else 'Not reached in selected replay (post-baseline review wait)'
        last = f'Round-one setup timing miss ({fmt(values[1])} ns).' if complete and values[1] < 0 else 'No physical failure: round one passes. Full function NOT_RUN.'
        if not complete:
            last = a['status_detail']
        detector = 'A: not run'
        result = 'No detector-guided rewrite. Ordinary PPA-optimizer result is shown separately.'
        if rid in ROUTING:
            last, result = ROUTING[rid]
            detector = 'YES: A detector → GPT-5.3 rewrite (separate replay)'
            if rid == 'b0002-10-hybrid':
                detector += '; later P physical screen → generator'
        elif rid in frontend:
            label = 'Port-source validation' if rid in ['b0002-01-qkv', 'b0002-02-attention'] else 'Architecture/contract validation'
            last = f'{label} stopped original run; later architecture-only replay reached READY_FOR_RTL. Fresh RTL/implementation not run.'
            result = 'Contract/parser recovery only; no PPA-detector rewrite or physical comparison.'
        elif rid == 'b0001-10-hybrid':
            last = 'Contract-review budget exhausted; broader architecture/semantic convergence remains deferred. No RTL/PPA.'
        elif not complete and a['status_detail'] == 'budget_stop':
            last = f'API admission stopped after baseline ({fmt(values[0])} ns); no round-one PPA.'
        screen = serial[rid]['classification']
        if rid not in replays and screen == 'TRIGGERED_REPORT_CANDIDATE':
            detector = 'NO pair: S matched in offline report screen only'
            result = 'Serial-reduction screen matched retrospectively. No S-guided generator replay; any measured gain came from the ordinary optimizer.'
        elif rid not in replays:
            detector += '; S: ' + ('no match' if screen == 'NO_TRIGGER' else 'UNKNOWN (no routed baseline)')
        rows.append({
            'design_id': rid, 'group': a['category'], 'primary_lineage': rid,
            'primary_tuple_bits': bits(a['rounds']), 'primary_complete': a['complete_native_tuple'],
            'available_lineage': selected['run_id'], 'available_tuple_bits': bits(selected['rounds']),
            'complete_available': complete, 'selected_wns_ns': values,
            'ordinary_optimizer': ordinary, 'last_failure_or_stop': last,
            'detector_generator': detector, 'detector_result': result, 'serial_screen': screen,
            'full_functional_verification': 'NOT_RUN',
            'known_functional_issue': rid == 'b0001-03-gated-ffn',
            'source': f'data/trajectories/{rid}.json',
            'inspector_replay': f'data/trajectories/inspector-{rid}.json' if replay else None,
        })
    original = load(STUDY / 'reports/novel-discovery-20261210/status.json')['runs']
    recovery = load(STUDY / 'reports/novel-metadata-recovery-20261210/status.json')['runs']
    descendants = {a['parent_design_id']: a for a in recovery}
    for parent in original:
        rid = parent['design_id']; a = descendants.get(rid, parent)
        values = wns(a['rounds']); complete = a['complete_four_tuple']
        native = Path(a['artifact_root'])
        checks = {p.name: load(p)['status'] for p in (native / 'patchup').glob('inspection-*.json')}
        if complete:
            assert checks and all(x == 'NO_TRIGGER' for x in checks.values())
        last = f'Round-one setup timing miss ({fmt(values[1])} ns).' if complete and values[1] < 0 else 'No physical failure: round one passes. Full function NOT_RUN.'
        if not complete:
            last = 'Architecture/review repair stopped on lifecycle overlap/type/duplicate-path issues; manual semantic hold. No RTL/PPA.'
        if rid == 'n12-07-histogram16x512':
            last = 'KNOWN FUNCTIONAL FAIL: capacity 512 truncates to nine-bit zero; all count outputs are zero. Both versions timing-pass after counters are optimized away.'
        elif rid == 'n12-10-byte-rle8':
            last = 'Round-one setup miss (−3.510 ns) AND KNOWN FUNCTIONAL FAIL in both versions: malformed partial-final output / refusal to accept legal packets.'
        rows.append({
            'design_id': rid, 'group': 'novel', 'primary_lineage': a['design_id'],
            'primary_tuple_bits': bits(a['rounds'], True), 'primary_complete': complete,
            'available_lineage': a['design_id'], 'available_tuple_bits': bits(a['rounds'], True),
            'complete_available': complete, 'selected_wns_ns': values,
            'ordinary_optimizer': 'Measured; baseline + one plan/rewrite' if complete else 'Not reached',
            'last_failure_or_stop': last,
            'detector_generator': 'NO rewrite: A executed, NO_TRIGGER' if complete else 'Not reached: no accepted RTL',
            'detector_result': 'No detector-driven candidate. Ordinary optimizer: ' + NOVEL_OUTCOMES[rid] if complete else 'No detector/generator optimization tested.',
            'serial_screen': 'NOT_RUN', 'source_inspections': checks,
            'full_functional_verification': 'NOT_RUN',
            'known_functional_issue': rid in ['n12-07-histogram16x512', 'n12-10-byte-rle8'],
            'source': f'data/{a["cohort"]}/{a["design_id"]}/summary.json',
            'inspector_replay': None,
        })
    assert len(rows) == 42 and len({r['design_id'] for r in rows}) == 42
    assert sum(r['primary_complete'] for r in rows) == 25
    assert sum(r['complete_available'] for r in rows) == 28
    sources = {r['source'] for r in rows} | {r['inspector_replay'] for r in rows if r['inspector_replay']}
    source_hashes = {p: hashlib.sha256((STUDY / p).read_bytes()).hexdigest() for p in sorted(sources)}
    supporting = [
        'reports/front-end-recovery-20261207/results.json',
        'reports/accum-readout-refinement-20261208/status.json',
        'reports/hybrid-physical-followup-20261209/status.json',
        'reports/serial-reduction-family-20261209/coverage.csv',
        'reports/novel-batch-review-20261212/snapshot.json',
        'reports/optimizer-regression-audit-20261212/rle-directed-result.json',
    ]
    for name in supporting:
        source_hashes[name] = hashlib.sha256((STUDY / name).read_bytes()).hexdigest()
    refinement = load(STUDY / supporting[1])
    latest = {c['case']: c['attempts'][-1] for c in refinement['cases']}
    assert latest['b0001-03-gated-ffn']['physical_status'] == 'IMPLEMENTATION_FAILED'
    assert latest['b0001-05-tracking']['metrics']['wns_ns'] == -.572
    assert latest['b0002-05-tracking']['metrics']['wns_ns'] == -.195
    assert load(STUDY / supporting[2])['wns_ns'] == -2.044
    snapshot = {'date_local': '2026-12-14', 'scope': '42 primary design IDs; replays joined to their parent, not counted as new designs',
                'primary_complete': 25, 'complete_in_any_single_lineage': 28, 'incomplete_in_all_lineages': 14,
                'extra_readout_detector_generator_replay_designs': 7,
                'new_designs_source_inspected_without_trigger': 11,
                'retrospective_serial_screen_matches_without_guided_replay': 6,
                'source_sha256': source_hashes, 'rows': rows}
    (OUT / 'rows.json').write_text(json.dumps(snapshot, indent=2) + '\n')
    cols = ['design_id', 'primary_tuple_bits', 'available_tuple_bits', 'available_lineage', 'complete_available',
            'ordinary_optimizer', 'last_failure_or_stop', 'detector_generator', 'detector_result',
            'serial_screen', 'full_functional_verification', 'known_functional_issue']
    with (OUT / 'table.csv').open('w', newline='') as f:
        writer = csv.DictWriter(f, fieldnames=cols, extrasaction='ignore'); writer.writeheader(); writer.writerows(rows)
    text = ['# Distinct design status and detector–generator outcomes', '',
            'Updated December 14, 2026, America/Chicago. Covers the **42 primary design IDs** from the previous count, with replays joined to their parent. IDs are distinct experimental prompts/trajectory rows; related matrix batches are not independent operator families.', '',
            '**28/42 IDs have a full four-tuple in at least one single recorded lineage: 25 primary tuples plus 3 inspector-only replay tuples. Fourteen have no complete tuple.** This table does not splice missing primary slots with sources from unrelated descendants.', '',
            'Slots are ordered **RTL0, PPA0, RTL1, PPA1**. `1111` means all four exist; `1100` means only baseline RTL/PPA; `1000` means baseline RTL exists but no accepted baseline PPA; `0000` means no accepted physical tuple slots. Legally routed negative-WNS results count as PPA; illegal routes do not. A saved draft rejected by source checking is not admitted RTL0. For replay-only full tuples, the selected lineage is explicitly named and the original primary slots are retained.', '',
            '**Detector pair** means an extra deterministic failure detector → GPT-5.3 RTL-generator rewrite, separate from the ordinary PPA Optimizer → RTL Generator. **A** = accumulator-readout source inspector; **P** = report-assisted memory/fanout/locality screen; **S** = retrospective serial-DSP report screen. Running a screen is not running a guided rewrite. S has no generator-guided physical replay yet.', '',
            'WNS numbers below are nanoseconds; positive passes setup. All listed designs lack a full functional-regression acceptance. Histogram and RLE are known incorrect in both measured versions; FFN has a separately documented inherited operand-wavefront issue. Tuple completeness is not correctness.', '',
            '[CSV](multigent/experiments/arch_subagent/reports/design-status-20261214/table.csv) · [Machine-readable rows and source hashes](multigent/experiments/arch_subagent/reports/design-status-20261214/rows.json)', '']
    for title, group in [('Original matrix trajectories (20)', 'gemm_original'), ('Original toy trajectories (10)', 'toy_original'), ('New application prompts (12)', 'novel')]:
        text += ['## ' + title, '', '| Design | Available four-tuple / selected WNS0 → WNS1 | Last failure or current stopping point | Ordinary PPA optimizer | Extra detector → generator run? | Detector result / follow-up |',
                 '|---|---|---|---|---|---|']
        for r in rows:
            if r['group'] != group: continue
            lineage = 'primary' if r['available_lineage'] == r['primary_lineage'] else 'inspector replay; original ' + r['primary_tuple_bits']
            tuple_cell = f'`{r["available_tuple_bits"]}` ({lineage}); {pair_text(r["selected_wns_ns"])}'
            source_link = 'multigent/experiments/arch_subagent/' + r['source']
            cells = [f'[{r["design_id"]}]({source_link})', tuple_cell, r['last_failure_or_stop'], r['ordinary_optimizer'], r['detector_generator'], r['detector_result']]
            text.append('| ' + ' | '.join(x.replace('|', '/') for x in cells) + ' |')
        text += ['']
    text += ['## What the detector counts mean', '',
             '- **Seven IDs had the accumulator detector → generator replay.** First rewritten physical implementation recovered legal routing in three. Later investigator-sharpened readout guidance and, for hybrid, a combined physical/memory repair produced at least one legal descendant for all seven. This is not seven successes from one immutable pass.',
             '- **Eleven new IDs ran the source inspector and did not trigger.** Their round-one results are ordinary PPA-optimizer results, not wins or regressions caused by a detector hint. Decoder stopped before the inspector.',
             '- **All 30 old IDs were screened retrospectively for serial reductions:** six matches, eleven nonmatches and thirteen UNKNOWNs without a legal routed baseline. No additional S-guided generator replay was launched; ordinary optimizations that already improved those designs must not be attributed to S.',
             '- Five previously pre-implementation old IDs reached a fresh architecture-only RTL handoff after parser/contract fixes. Those are front-end recoveries, not detector-driven physical results.',
             '- Three old replay workers with complete physical pairs still wait for post-implementation review. Physical tuple availability is recorded separately from graph finalization. Failed one-point refinement/follow-up candidates do not create extra full tuples.', '',
             '## Additional paired-guidance benchmarks (outside the 42 primary-ID inventory)', '',
             'These examples are included for completeness; they are not extra rows silently inserted into the 42-ID denominator. They used supplied guidance, not an automatic cheap-detector → rewrite pair.', '',
             '| Benchmark | Data availability | Last failure / outcome | Detector-pair status |', '|---|---|---|---|',
             '| C02 | Two upfront-generation arms; not a native round-one tuple | Control −66.312, guided +0.033; guided timing pass | Upfront bundled hints; no automatic detector pair |',
             '| C03 | RTL in both arms; no accepted routed pair | Both fail synthesis variable-size limit | Guidance only; no measured detector-pair benefit |',
             '| C04 | Two upfront-generation arms | Control −54.615, guided +0.035; guided timing pass | Upfront bundled hints; no automatic detector pair |',
             '| C05 | Two upfront-generation arms | Control −4.872, guided +0.352; guided timing pass | Upfront bundled hints; no automatic detector pair |',
             '| H06 | Shared baseline with separate control/guided optimized candidates | Both pass; guided +0.076 has less margin than control +0.223 | Catalogue guidance; no cheap-detector replay or demonstrated efficiency win |', '',
             'The native U55C shell attempt is another separately indexed physical experiment: it failed routing and has no accepted PPA. It is not repaired by borrowing U280 OOC results. Supplemental fixed-source measurements, failed temporary generator attempts and recovery phases remain separate records rather than new primary IDs.', '',
             '## Evidence and interpretation', '',
             '- [Full project scope and accounting](PROJECT_STATE_20261213.md).',
             '- [Original 30-design diagnoses](multigent/experiments/arch_subagent/reports/archive-20261207/failure-analysis.md).',
             '- [Architecture-only recoveries](multigent/experiments/arch_subagent/reports/front-end-recovery-20261207/README.md).',
             '- [Four difficult readout refinements](multigent/experiments/arch_subagent/reports/accum-readout-refinement-20261208/README.md).',
             '- [Combined hybrid routing recovery](multigent/experiments/arch_subagent/reports/hybrid-physical-followup-20261209/README.md).',
             '- [All-30 serial screen](multigent/experiments/arch_subagent/reports/serial-reduction-family-20261209/README.md).',
             '- [All twelve newer designs and optimizer rounds](multigent/experiments/arch_subagent/reports/novel-batch-review-20261212/README.md).',
             '- [Three-regression audit](multigent/experiments/arch_subagent/reports/optimizer-regression-audit-20261212/README.md).', '',
             'Generated by [update_distinct_design_status.py](multigent/experiments/arch_subagent/scripts/update_distinct_design_status.py) from retained records and explicitly labeled follow-up findings. It does not launch models, modify RTL, approve review gates, or run Vivado. Last failure means the latest retained failure/current stop described for that design; older legal candidates remain visible when the latest attempted rewrite regressed.', '']
    (REPO / f'DESIGN_STATUS_{DATE}.md').write_text('\n'.join(text))
    print(json.dumps({k: v for k, v in snapshot.items() if k not in ['rows', 'source_sha256']}))


if __name__ == '__main__':
    build()
