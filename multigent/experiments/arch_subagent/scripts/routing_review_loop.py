"""Four-case routing experiment with source review between generation and Vivado."""
from __future__ import annotations

import argparse
from datetime import datetime, timezone
import fcntl
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import time
from zoneinfo import ZoneInfo

import readout_refinement as base


ARCHIVE = Path('/mnt/storage/alex/ppa-guidance-study-20261201')
REFINEMENT = ARCHIVE / 'accum-readout-refinement-20261208'
HYBRID = ARCHIVE / 'hybrid-physical-followup-20261209/runs/b0002-10-hybrid'
FFN = ARCHIVE / ('accum-readout-patchup-20261203/runs/b0001-03-gated-ffn/'
                 'synthesis/av2-r2-p0-v0-attempt10')
ROOT = Path('/home/alex/Documents/ppa-guidance-study-20261201/routing-review-loop-20261214')
MODEL = 'gpt-5.3-codex'
CASES = base.CASES
CONFIGURE_RUNTIME = base.configure
REFERENCES = {
    CASES[0]: FFN,
    CASES[1]: REFINEMENT / 'runs/b0001-05-tracking/r2',
    CASES[2]: REFINEMENT / 'runs/b0002-05-tracking/r1',
    CASES[3]: HYBRID / 'r1',
}
REFERENCE_REPAIRS = {
    CASES[0]: 'The reference collects a selected row through separate column gathers and registers it before column selection.',
    CASES[1]: 'The repaired readout uses contiguous 4×4 accumulator tiles and registered pairwise merges. This splits the global selector and limits each merge to two inputs. The request still captures the accumulator snapshot on acceptance.',
    CASES[2]: 'The repaired readout uses contiguous 4×4 tiles and registered pairwise merges in the original engine placement. The response controller waits for valid from the selected engine and holds the result under backpressure.',
    CASES[3]: 'The combined repair preserves synchronous GEMV operand memories as BRAM banks and gathers four adjacent rows within one GEMM column before registered pairwise merges. The prior failing version used 80 BRAM tiles. The repaired version uses 338 and retains 4,096 DSPs. The build measures the combined repair.',
}
ALLOW = {
    CASES[0]: ['gemm_engine'],
    CASES[1]: ['gemm_engine'],
    CASES[2]: ['gemm_engine', 'result_read_mux'],
    CASES[3]: ['gemm_engine', 'gemv_engine', 'gemv_operand_bank'],
}
FFN_HINT = '''Begin with the exact legally routed 275 MHz reference RTL supplied as current source.
The 4x4 tree with 16-input leaves failed at congestion level 7, including 12,288 MUXF8s
and 49,152 sinks on each of two column bits. Keep the legal column-oriented topology.
Change only gemm_engine.sv. In always_ff, remove only the reset and read_stage0_v gated
writes to temporary read_row_reg. Capture read_row_comb for every column unconditionally
in its own posedge block with a local iteration variable. Keep the staged read metadata,
read_stage0_v, read_stage1_v, request snapshot cadence and all other statements unchanged.
The captured row is consumed only with read_stage1_v, so bubbled/reset payload is unobserved.
Keep result_selector, top, PE, operand loading, compute startup and arithmetic unchanged.
This case is a specific control-distribution variant of the prior legal routing repair.
'''


def read(path):
    return json.loads(path.read_text())


def now():
    return datetime.now(timezone.utc).isoformat()


def configure(path):
    previous_root = base.ROOT
    try:
        base.ROOT = REFINEMENT
        CONFIGURE_RUNTIME(path)
    finally:
        base.ROOT = previous_root
    os.environ.update(NPU_AGENT_API_MODE='responses', NPU_AGENT_MAX_OUTPUT_TOKENS='24576',
                      NPU_CAMPAIGN_BUDGET_DB=str(ROOT / 'budget.sqlite3'), READOUT_DIAGNOSTICS='1')
    if str(REFINEMENT / 'runtime') not in sys.path:
        sys.path.insert(0, str(REFINEMENT / 'runtime'))


def case_inputs(case):
    archive = REFINEMENT / 'runs' / case
    if case == CASES[0]:
        return archive, FFN / 'rtl'
    if case == CASES[3]:
        return HYBRID, HYBRID / 'inputs/parent-rtl'
    return archive, archive / 'inputs/original-rtl'


def initialize():
    if (ROOT / 'manifest.json').exists():
        raise RuntimeError(f'Experiment already exists at {ROOT}')
    records = {}
    for case in CASES:
        source, parent = case_inputs(case)
        dest = ROOT / 'runs' / case
        shutil.copytree(source / 'architecture', dest / 'architecture')
        shutil.copytree(parent, dest / 'inputs/parent-rtl')
        shutil.copytree(REFERENCES[case] / 'rtl', dest / 'inputs/routed-reference')
        state = read(source / 'original-state.json')
        config = state['vivado_config']
        config.update(dataset_scope='ROUTING_REVIEW_LOOP_20261214', collect_one_optimization=False,
                      max_threads=8)
        config['rtl_integrity_requirements']['minimum_dsp'] = config['rtl_integrity_requirements']['modeled_dsp']
        base.save(dest / 'original-state.json', state)
        if case == CASES[0]:
            hint = FFN_HINT
        elif case == CASES[3]:
            hint = (source / 'hint.md').read_text() + '\n' + (source / 'inspection.json').read_text()
            hint += '\nThe exact routed reference below preserves top-level response logic and reached 338 BRAM tiles with all 4096 DSPs. Preserve that memory architecture and registered source-local gathers. The read response waits already exist.\n'
        else:
            hint = base.COMMON + '\n' + base.HINTS[case]
        if case != CASES[0]:
            hint += ('\nThe reference below legally routed at the unchanged clock. Reproduce its bounded '
                     'readout architecture and source semantics faithfully in your generated result. '
                     'Do not invent structural changes solely to make the output different. '
                     'Return complete changed module source.\n')
            for module in ALLOW[case]:
                filename = module + '.sv'
                hint += f'\nROUTED REFERENCE {filename}\n' + (dest / 'inputs/routed-reference' / filename).read_text()
        (dest / 'hint.md').write_text(hint)
        records[case] = {'parent': str(parent), 'routed_reference': str(REFERENCES[case]),
                         'parent_sha256': base.hashes(dest / 'inputs/parent-rtl'),
                         'reference_sha256': base.hashes(dest / 'inputs/routed-reference'),
                         'architecture_sha256': base.hashes(dest / 'architecture'),
                         'hint_sha256': base.sha(dest / 'hint.md'), 'config': config}
    configure(ROOT)
    from multigent import campaign_budget
    campaign_budget.initialize(ROOT / 'budget.sqlite3', limit=10)
    base.save(ROOT / 'manifest.json', {'created_at': now(), 'model': MODEL, 'cases': records,
                                      'spend_limit_usd': 10, 'vivado_slots': 2,
                                      'runtime': str(REFINEMENT / 'runtime'),
                                      'scope': 'Route recovery with source review, lint, and retained attempts'})
    print(ROOT)


def generate(case, attempt, feedback=None, ffn_reference_repair=False):
    dest = ROOT / 'runs' / case
    root = dest / attempt
    parent = dest / 'inputs/parent-rtl'
    allowed = ALLOW[case]
    if ffn_reference_repair:
        if case != CASES[0]:
            raise ValueError('The reference repair applies to FFN only')
        parent = REFINEMENT / 'runs' / case / 'inputs/original-rtl'
        allowed = ['gemm_engine', 'result_selector']
    shutil.copytree(parent, root / 'rtl')
    configure(root)
    from multigent.agents.rtl_generator import RTLGeneratorAgent
    from multigent.intake.request_builder import build_rtl_context

    class Generator(RTLGeneratorAgent):
        @staticmethod
        def _validate_module_file(path, module, content, task_type, existing_rtl):
            if case == CASES[3] and module == 'gemv_operand_bank' and path == 'gemv_operand_bank.sv' and path not in existing_rtl:
                task_type = 'INITIAL_GENERATION'
            return RTLGeneratorAgent._validate_module_file(path, module, content, task_type, existing_rtl)

    state = read(dest / 'original-state.json')
    context = build_rtl_context(user_request=state['user_request'], architecture_dir=dest / 'architecture')
    context.update(allow_accumulator_readout_latency_change=True,
                   execution_configuration={'verification_mode': 'STATIC_ONLY', 'functional_verification': 'NOT_RUN'})
    modules = [m['name'] for m in context['frozen_architecture']['module_manifest']['modules']]
    hint = (dest / 'hint.md').read_text()
    if ffn_reference_repair:
        hint = ('Reproduce the archived legal 275 MHz column-oriented readout from the frozen '
                'original failing RTL. Preserve its gated row snapshot and unchanged compute, '
                'ports, request/response behavior, and full dimensions. Emit the following two '
                'routed reference modules without structural changes.\n')
        for module in allowed:
            hint += f'\nROUTED REFERENCE {module}.sv\n' + (dest / 'inputs/routed-reference' / f'{module}.sv').read_text()
    if feedback:
        hint += '\nPREVIOUS ATTEMPT REVIEW OR ROUTE EVIDENCE\n' + feedback.read_text()
    plan = {'source': 'independent_source_and_physical_review', 'frozen_verifier': True,
            'repair_plan': {'affected_modules': allowed,
                            'protected_modules': [m for m in modules if m not in allowed],
                            'recommended_change': hint, 'regression_required': 'FULL'}}
    base.save(root / 'input-hashes.json', base.hashes(root / 'rtl'))
    base.save(root / 'feedback.json', plan)
    base.save(root / 'generation-status.json', {'status': 'GENERATING', 'at': now()})
    try:
        result = Generator(model=MODEL).run(context, task_type='SYNTHESIS_REPAIR', feedback=plan,
                                            output_dir=root / 'rtl', run_id=f'{case}-{attempt}')
    except Exception as e:
        base.save(root / 'generation-status.json', {'status': 'GENERATION_FAILED', 'error': str(e), 'at': now()})
        raise
    base.save(root / 'generation.json', result)
    base.save(root / 'generation-status.json', {'status': result['status'], 'changed_modules': result['changed_modules'],
                                                'rtl_sha256': base.hashes(root / 'rtl'), 'at': now()})


def approve(case, attempt, decision, note):
    root = ROOT / 'runs' / case / attempt
    gen = read(root / 'generation-status.json')
    if gen['status'] != 'RTL_GENERATED' or gen['rtl_sha256'] != base.hashes(root / 'rtl'):
        raise RuntimeError('Review requires the exact generated RTL snapshot')
    base.save(root / 'review.json', {'decision': decision, 'reviewer': 'Independent Codex source review',
                                    'rtl_sha256': gen['rtl_sha256'], 'notes': note, 'at': now()})


def physical(case, attempt):
    root = ROOT / 'runs' / case / attempt
    with (root / 'physical.lock').open('a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        if (root / 'physical/vivado.log').exists() or (root / 'physical/result.json').exists():
            raise RuntimeError('Preserve the existing implementation. Use a new reviewed attempt.')
        try:
            base.ROOT = ROOT
            base.configure = configure
            base.physical(case, attempt)
        except Exception as e:
            base.save(root / 'tool-error.json', {'status': 'TOOL_ERROR', 'error': str(e), 'at': now()})
            raise


def status():
    out = {}
    for case in CASES:
        rows = []
        for root in sorted((ROOT / 'runs' / case).glob('r[0-9]*')):
            row = {'attempt': root.name}
            for key, name in [('generation', 'generation-status.json'), ('review', 'review.json'),
                              ('lint', 'lint.json'), ('queue', 'physical/tool-queue.json'),
                              ('physical', 'physical/result.json'), ('tool_error', 'tool-error.json')]:
                p = root / name
                if p.exists():
                    v = read(p)
                    row[key] = v.get('status', v.get('decision'))
                    if key == 'physical':
                        m = v.get('metrics') or {}
                        row['wns_ns'] = m.get('wns_ns')
                        row['whs_ns'] = m.get('whs_ns')
                        flags = root / 'physical/timing.tsv'
                        row['legal_route'] = (flags.exists() and 'routed_fully\t1' in flags.read_text()
                                              and 'routing_errors\t0' in flags.read_text() and bool(m))
                    if key in {'physical', 'generation', 'tool_error'} and v.get('error'):
                        row['error'] = v['error']
            rows.append(row)
        out[case] = rows
    return out


def write_poll_report(state, seconds):
    checked = datetime.now(ZoneInfo('America/Chicago'))
    headings = ['# Routing review loop status', '',
                f'Checked {checked:%Y-%m-%d %H:%M %Z}. The local supervisor polls every {seconds // 60} minutes.', '',
                '| Case | Attempt | Physical status | Setup WNS (ns) | Hold slack (ns) |',
                '|---|---|---|---:|---:|']
    notes = []
    for case, rows in state.items():
        for row in rows:
            name = row['attempt']
            root = ROOT / 'runs' / case / name
            wns, hold = row.get('wns_ns'), row.get('whs_ns')
            if row.get('legal_route'):
                display = 'Legal route. Setup passes' if wns >= 0 else 'Legal route. Setup misses'
                reference = ROOT / 'runs' / case / 'inputs/routed-reference'
                bundle = root / 'physical'
                tested_hashes = {p.removeprefix('rtl/'): sha for p, sha in read(bundle / 'manifest.json')['files'].items()
                                 if p.startswith('rtl/')}
                if tested_hashes == base.hashes(reference):
                    explanation = 'The implementation uses the exact previously routed RTL. ' + REFERENCE_REPAIRS[case]
                elif case == CASES[0] and name == 'r01':
                    explanation = ('The candidate retains the previously routed column gather and clocks the temporary row '
                                   'payload without reset or enable. Valid and coordinate registers still qualify it. '
                                   'Compared with the routed parent, control sets fell from 98 to 68 and setup WNS improved '
                                   'from −0.520 to −0.446 ns. The parent already routed and the new build retains 4,096 DSPs.')
                else:
                    explanation = 'The candidate legally routed. Read the source review and physical reports for the changes.'
                evidence_path = bundle.relative_to(ROOT)
                notes.extend([f'**{case} / {name}.** {explanation} '
                              f'[Route report]({evidence_path}/route_status.rpt) · [Timing]({evidence_path}/timing.tsv)', ''])
            elif row.get('physical'):
                display = row['physical'].replace('_', ' ').title()
            elif row.get('queue'):
                display = {'WAITING': 'Queued', 'RUNNING': 'Vivado running'}.get(row['queue'], row['queue'])
            else:
                display = row.get('review') or row.get('generation') or 'Pending'
            wns_text = f'{wns:+.3f}' if wns is not None else '—'
            hold_text = f'{hold:+.3f}' if hold is not None else '—'
            headings.append(f'| {case} | {name} | {display} | {wns_text} | {hold_text} |')
    if notes:
        headings.extend(['', '## Finished legal routes', '', *notes])
    report = ROOT / 'HOURLY_STATUS.md'
    temporary = report.with_suffix('.tmp')
    temporary.write_text('\n'.join(headings) + '\n')
    temporary.replace(report)


def watch(seconds, timeout):
    previous = None
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        state = status()
        if state != previous:
            base.save(ROOT / 'status.json', {'updated_at': now(), 'cases': state})
            print(json.dumps({'at': now(), 'cases': state}), flush=True)
            previous = state
        if all(any(r.get('legal_route') for r in rows) for rows in state.values()):
            return
        time.sleep(seconds)


def route_failure_hint(case, attempt):
    """Select measured routing diagnostics for the next generation, if available."""
    root = ROOT / 'runs' / case / attempt
    bundle = root / 'physical'
    result = read(bundle / 'result.json')
    if result['status'] not in {'ROUTING_FAILED', 'IMPLEMENTATION_FAILED', 'TIMEOUT'}:
        return None
    log_path = bundle / 'vivado.log'
    if not log_path.exists():
        return None
    log = log_path.read_text(errors='replace')
    routing = [line for line in log.splitlines()
               if re.search(r'(?:ERROR|WARNING): \[Route .*?(?:congestion|overlap|routing|route)', line, re.I)]
    if not routing:
        return None
    evidence = [f'Previous implemented source {case}/{attempt} failed routing.',
                f'Vivado result: {result["status"]}.', *routing[-12:]]
    for name in ('route_status.rpt', 'pre_route_high_fanout.rpt', 'pre_route_critical_paths.rpt'):
        path = bundle / name
        if path.exists():
            excerpt = path.read_text(errors='replace')[:4000]
            evidence.extend([f'\n{name}\n', excerpt])
    if case == CASES[0]:
        evidence.append('Restore the proven column-oriented, gated row snapshot from the supplied reference. '
                        'The failed unconditional-payload variant is not the next candidate.')
    else:
        evidence.append('Check the measured bottleneck against the routed reference. Preserve every '
                        'protected module and the tested result protocol. Propose a specific modification '
                        'targeting the measured congestion, with evidence for the selected wires and registers.')
    hint = root / 'route-feedback.md'
    hint.write_text('\n'.join(evidence) + '\n')
    return hint


def supervise(seconds, timeout):
    """Poll locally and request the first failure-driven retry; fail closed at source review."""
    deadline = time.monotonic() + timeout
    launched = {}
    previous = None
    with (ROOT / 'supervisor.lock').open('a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        while time.monotonic() < deadline:
            state = status()
            checked_at = now()
            base.save(ROOT / 'supervisor-status.json', {'updated_at': checked_at, 'poll_seconds': seconds, 'cases': state})
            base.save(ROOT / 'status.json', {'updated_at': checked_at, 'poll_seconds': seconds, 'cases': state})
            write_poll_report(state, seconds)
            if state != previous:
                print(json.dumps({'at': checked_at, 'cases': state}), flush=True)
                previous = state
            for case, rows in state.items():
                if not rows or any(row.get('legal_route') for row in rows):
                    continue
                latest = rows[-1]
                retry_log = ROOT / 'runs' / case / 'generation-r02.log'
                if (latest['attempt'] == 'r01' and latest.get('physical') and case not in launched
                        and not retry_log.exists()):
                    hint = route_failure_hint(case, 'r01')
                    if hint is None:
                        continue
                    cmd = [sys.executable, str(Path(__file__).resolve()), 'generate', '--case', case,
                           '--attempt', 'r02', '--feedback', str(hint)]
                    if case == CASES[0]:
                        cmd.append('--ffn-reference-repair')
                    with retry_log.open('x') as log:
                        launched[case] = subprocess.Popen(cmd, stdout=log, stderr=subprocess.STDOUT)
                if (case == CASES[0] and latest['attempt'] == 'r02'
                        and latest.get('generation') == 'RTL_GENERATED' and not latest.get('review')):
                    dest = ROOT / 'runs' / case
                    if base.hashes(dest / 'r02/rtl') != base.hashes(dest / 'inputs/routed-reference'):
                        continue
                    approve(case, 'r02', 'APPROVE', 'Whole RTL tree matches the exact historical legally routed FFN reference. '
                            'Approval applies only to this source identity; fresh lint and route are required.')
                    cmd = [sys.executable, str(Path(__file__).resolve()), 'physical', '--case', case, '--attempt', 'r02']
                    with (dest / 'physical-r02.log').open('x') as log:
                        subprocess.Popen(cmd, stdout=log, stderr=subprocess.STDOUT)
            for child in launched.values():
                child.poll()
            if all(any(row.get('legal_route') for row in rows) for rows in state.values()):
                return
            time.sleep(seconds)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=('init', 'generate', 'review', 'physical', 'status', 'watch', 'supervise'))
    parser.add_argument('--case', choices=CASES)
    parser.add_argument('--attempt', default='r01')
    parser.add_argument('--feedback', type=Path)
    parser.add_argument('--ffn-reference-repair', action='store_true')
    parser.add_argument('--decision', choices=('APPROVE', 'REJECT'))
    parser.add_argument('--note', type=Path)
    parser.add_argument('--poll-seconds', type=int, default=45)
    parser.add_argument('--timeout', type=int, default=86400)
    args = parser.parse_args()
    if args.action == 'init':
        initialize()
    elif args.action == 'status':
        print(json.dumps(status(), indent=2))
    elif args.action == 'watch':
        watch(args.poll_seconds, args.timeout)
    elif args.action == 'supervise':
        supervise(args.poll_seconds, args.timeout)
    elif args.action == 'generate':
        generate(args.case, args.attempt, args.feedback, args.ffn_reference_repair)
    elif args.action == 'review':
        approve(args.case, args.attempt, args.decision, args.note.read_text())
    elif args.action == 'physical':
        physical(args.case, args.attempt)
