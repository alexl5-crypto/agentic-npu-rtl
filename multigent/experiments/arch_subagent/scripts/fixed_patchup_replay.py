"""Reference-guided FFN and hybrid relaunch with source and mapped checks."""
import argparse
from datetime import datetime
import fcntl
import json
from pathlib import Path
import shutil
import sys
import time
from zoneinfo import ZoneInfo

import routing_review_loop as prior


PREVIOUS = prior.ROOT
ROOT = PREVIOUS.parent / 'fixed-patchup-replay-20261214'
FFN, HYBRID = 'b0001-03-gated-ffn', 'b0002-10-hybrid'
CASES = (FFN, HYBRID)
HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / 'rules/accumulator-readout/followup'))
from bounded_inspector import inspect_rtl

PARENTS = {
    FFN: prior.ARCHIVE / ('accum-readout-patchup-20261203/runs/b0001-03-gated-ffn/'
                          'synthesis/av2-r1-p0-v0-attempt5/rtl'),
    HYBRID: prior.HYBRID / 'inputs/parent-rtl',
}
ALLOWED = {FFN: ['gemm_engine', 'result_selector'], HYBRID: prior.ALLOW[HYBRID]}
HINTS = {
    FFN: ('Replace the first-stage register drawing from 512 accumulators with a column-local gather '
          'of at most 32 raw words into each register, then choose the column from registered words. '
          'Preserve the prior snapshot, valid and coordinate staging, and held response. Use the supplied '
          'unconditional temporary row payload capture and unchanged PE, operand and compute logic. '
          'The failed 4x4 tree used 12,288 MUXF8 and some column controls had 49,152 sinks.'),
    HYBRID: ('Keep both GEMM and GEMV readouts staged, including the two ordered GEMV reads. '
             'Gather four adjacent rows in one GEMM column per first register and merge using registered '
             'pairwise stages. Keep the original snapshot edges and selected-engine valid wait. '
             'Preserve synchronous GEMV bank modules so their operand arrays infer BRAM, including '
             'read, write, and hold behavior. The failed parent mapped 38,184 GEMV LUTRAM LUTs, '
             'with load-address fanout near 43,000. The routed reference uses 338 BRAM tiles '
             'and retains all 4,096 DSPs.'),
}


def initialize():
    if (ROOT / 'manifest.json').exists():
        raise RuntimeError('Use the existing campaign')
    records = {}
    for case in CASES:
        dest = ROOT / 'runs' / case
        old = PREVIOUS / 'runs' / case
        reference = old / 'r01/rtl'
        native = old / 'r01/physical'
        timing = dict(line.split('\t', 1) for line in (native / 'timing.tsv').read_text().splitlines())
        assert timing['routed_fully'] == '1' and timing['routing_errors'] == '0'
        files = prior.read(native / 'manifest.json')['files']
        assert prior.base.hashes(reference) == {p[4:]: h for p, h in files.items() if p.startswith('rtl/')}
        shutil.copytree(old / 'architecture', dest / 'architecture')
        shutil.copytree(PARENTS[case], dest / 'inputs/parent-rtl')
        shutil.copytree(reference, dest / 'inputs/routed-reference')
        state = prior.read(old / 'original-state.json')
        state['vivado_config']['dataset_scope'] = 'FIXED_PATCHUP_REPLAY_20261214'
        prior.base.save(dest / 'original-state.json', state)
        hint = HINTS[case] + ('\nUse the exact previously routed implementation below as a reference. '
                             'Emit complete changed modules. A byte-identical reproduction is acceptable.\n')
        for name in ALLOWED[case]:
            filename = name + '.sv'
            hint += f'\nROUTED REFERENCE {filename}\n' + (reference / filename).read_text()
        (dest / 'hint.md').write_text(hint)
        records[case] = {'parent': str(PARENTS[case]), 'parent_sha256': prior.base.hashes(PARENTS[case]),
                         'reference': str(reference), 'reference_sha256': prior.base.hashes(reference),
                         'reference_manifest_sha256': prior.base.sha(native / 'manifest.json')}
    prior.ROOT = ROOT
    prior.configure(ROOT)
    from multigent import campaign_budget
    campaign_budget.initialize(ROOT / 'budget.sqlite3', limit=5)
    prior.base.save(ROOT / 'manifest.json', {'created_at': prior.now(), 'model': prior.MODEL,
                                           'cases': records, 'budget_usd': 5,
                                           'scope': 'Reference-guided regression of the corrected patch-up checks'})


def inspect(case, attempt=None):
    case_root = ROOT / 'runs' / case
    root = case_root / attempt if attempt else case_root / 'inputs'
    source = root / ('rtl' if attempt else 'parent-rtl')
    result = inspect_rtl(source, max_words_per_capture=32)
    result['rtl_sha256'] = prior.base.hashes(source)
    if attempt:
        result['matches_routed_reference'] = result['rtl_sha256'] == prior.base.hashes(case_root / 'inputs/routed-reference')
    prior.base.save(root / 'source-inspection.json', result)
    return result


def generate(case, attempt, feedback=None):
    evidence = inspect(case)
    dest = ROOT / 'runs' / case
    facts = {name: evidence[name] for name in ('status', 'issues', 'registered_partition_candidates') if name in evidence}
    combined = dest / f'feedback-{attempt}.md'
    combined.write_text('Source inspection of the failed candidate:\n' + json.dumps(facts, indent=2)
                        + ('\nIndependent review feedback:\n' + feedback.read_text() if feedback else '') + '\n')
    prior.ROOT = ROOT
    prior.ALLOW[case] = ALLOWED[case]
    prior.generate(case, attempt, combined)
    if prior.read(dest / attempt / 'generation-status.json')['status'] == 'RTL_GENERATED':
        result = inspect(case, attempt)
        print(json.dumps({'case': case, 'attempt': attempt, 'source_status': result['status'],
                          'matches_routed_reference': result['matches_routed_reference']}))


def approve_reference(case, attempt):
    root = ROOT / 'runs' / case / attempt
    check = prior.read(root / 'source-inspection.json')
    if check['status'] == 'TRIGGERED' or not check['matches_routed_reference']:
        raise RuntimeError('A changed or flagged candidate requires independent source review')
    expected = prior.base.hashes(root.parent / 'inputs/routed-reference')
    generation = prior.read(root / 'generation-status.json')
    if prior.base.hashes(root / 'rtl') != expected or check['rtl_sha256'] != expected or generation['rtl_sha256'] != expected:
        raise RuntimeError('Generated, inspected and independently reviewed sources must match')
    prior.base.save(root / 'review.json', {'decision': 'APPROVE', 'reviewer': 'Independent exact-source comparison',
                                          'rtl_sha256': expected,
                                          'source_gate_resolution': 'Identical to the routed source with focused verification',
                                          'reference': str(PREVIOUS / 'runs' / case / 'r01/review.json'),
                                          'at': prior.now()})


def physical(case, attempt):
    dest = ROOT / 'runs' / case
    root = dest / attempt
    with (root / 'physical.lock').open('a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        bundle = root / 'physical'
        if bundle.exists():
            raise RuntimeError('Preserve the existing build bundle')
        review = prior.read(root / 'review.json')
        sources = prior.base.hashes(root / 'rtl')
        source_gate = prior.read(root / 'source-inspection.json')
        if review['decision'] != 'APPROVE' or review['rtl_sha256'] != sources or source_gate['rtl_sha256'] != sources:
            raise RuntimeError('Exact source inspection and review are required')
        if source_gate['status'] == 'TRIGGERED':
            raise RuntimeError('A flagged candidate must be repaired before Vivado')
        if source_gate['status'] != 'NO_TRIGGER' and not review.get('source_gate_resolution'):
            raise RuntimeError('Resolve the inconclusive source check before Vivado')
        prior.ROOT = ROOT
        prior.configure(root)
        from multigent.tools.verilator import run_verilator_lint
        from multigent.tools.vivado import prepare_bundle, run_bundle
        manifest = prior.read(dest / 'architecture/module_manifest.json')
        top = manifest.get('top') or manifest.get('top_module') or next(m['name'] for m in manifest['modules'] if m.get('is_top'))
        lint = run_verilator_lint(rtl_dir=root / 'rtl', top_module=top, report_path=root / 'lint.json')
        if lint['status'] != 'PASS':
            print(json.dumps({'status': 'LINT_FAILED', 'errors': lint.get('error_diagnostics')}))
            return
        evidence = {'status': 'STATIC_CHECKS_PASS', 'verification_mode': 'STATIC_ONLY',
                    'functional_verification': 'NOT_RUN', 'verilator': lint, 'independent_review': review,
                    'source_inspection': source_gate,
                    'checks': {k: {'status': 'NOT_RUN'} for k in ('cocotb_regression', 'protocol_checks', 'coverage_checks')}}
        config = prior.read(dest / 'original-state.json')['vivado_config']
        prepare_bundle(root / 'rtl', bundle, top, config, evidence, allow_static_only=True)
        shutil.copy2(HERE / 'check_patchup_physical.py', bundle / 'check_patchup_physical.py')
        tcl = bundle / 'run.tcl'
        native = tcl.read_text()
        anchor = '\nroute_design\n'
        assert native.count(anchor) == 1
        gate = ('report_utilization -hierarchical -file pre_route_hierarchy.rpt\n'
                'report_high_fanout_nets -max_nets 100 -file pre_route_high_fanout.rpt\n'
                'write_checkpoint -force pre_route.dcp\n'
                f'if {{[catch {{exec python3 check_patchup_physical.py --case {case} --bundle [pwd] --output patchup-physical-gate.json}} gate]}} '
                '{error "PATCHUP_PHYSICAL_GATE_BLOCKED: $gate"}\n')
        tcl.write_text(native.replace(anchor, '\n' + gate + 'route_design\n'))
        bound = prior.read(bundle / 'manifest.json')
        for name in ('run.tcl', 'check_patchup_physical.py'):
            bound['files'][name] = prior.base.sha(bundle / name)
        prior.base.save(bundle / 'manifest.json', bound)
        result = run_bundle(bundle, executable='/tools/Xilinx/Vivado/2023.2/bin/vivado', timeout=21600)
        print(json.dumps({'case': case, 'attempt': attempt, 'status': result['status'], 'metrics': result.get('metrics')}))


def report():
    prior.ROOT = ROOT
    all_cases = prior.status()
    states = {case: all_cases[case] for case in CASES}
    date = datetime.now(ZoneInfo('America/Chicago'))
    lines = ['# Fixed patch-up replay', '', f'Checked {date:%Y-%m-%d %H:%M %Z}.', '',
             '| Design | Attempt | Source | Mapped check | Vivado | WNS (ns) |', '|---|---|---|---|---|---:|']
    for case, attempts in states.items():
        for row in attempts:
            root = ROOT / 'runs' / case / row['attempt']
            mapped = root / 'physical/patchup-physical-gate.json'
            check = root / 'source-inspection.json'
            source_status = prior.read(check)['status'] if check.exists() else row.get('generation', '—')
            mapped_status = prior.read(mapped)['status'] if mapped.exists() else '—'
            physical_status = 'LEGAL_ROUTE' if row.get('legal_route') else row.get('physical', row.get('queue', '—'))
            lines.append(f'| {case} | {row["attempt"]} | {source_status} | {mapped_status} | {physical_status} | {row.get("wns_ns", "—")} |')
    prior.base.save(ROOT / 'status.json', {'checked_at': date.isoformat(), 'cases': states})
    temp = ROOT / 'STATUS.tmp'
    temp.write_text('\n'.join(lines) + '\n')
    temp.replace(ROOT / 'STATUS.md')
    return states


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=('init', 'generate', 'inspect', 'approve-reference', 'physical', 'status', 'watch'))
    parser.add_argument('--case', choices=CASES)
    parser.add_argument('--attempt', default='r01')
    parser.add_argument('--feedback', type=Path)
    args = parser.parse_args()
    if args.action == 'init':
        initialize()
    elif args.action == 'generate':
        generate(args.case, args.attempt, args.feedback)
    elif args.action == 'inspect':
        print(json.dumps(inspect(args.case, args.attempt), indent=2))
    elif args.action == 'approve-reference':
        approve_reference(args.case, args.attempt)
    elif args.action == 'physical':
        physical(args.case, args.attempt)
    elif args.action == 'status':
        report()
    else:
        deadline = time.monotonic() + 86400
        while time.monotonic() < deadline:
            state = report()
            if all(any(row.get('legal_route') for row in entries) for entries in state.values()):
                break
            time.sleep(3600)
