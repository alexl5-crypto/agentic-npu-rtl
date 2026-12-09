"""Collect source-bound readout trial outcomes without issuing model/tool calls."""
from __future__ import annotations

import argparse
from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path
import re
import zipfile

STUDY = Path(__file__).resolve().parents[1]
DEFAULT_ROOT = Path('/mnt/storage/alex/ppa-guidance-study-20261201/accum-readout-refinement-20261208')
REPORT = STUDY / 'reports/accum-readout-refinement-20261208'


def read(path, default=None):
    return json.loads(path.read_text()) if path.is_file() else default


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def collect(root, export=False):
    rows = []
    for case in sorted((root / 'runs').iterdir()):
        attempts = []
        for attempt in sorted(case.glob('r[0-9]*'), key=lambda p: int(p.name[1:])):
            if not attempt.is_dir():
                continue
            generation = read(attempt / 'generation.json', {})
            review = read(attempt / 'review.json', {})
            result = read(attempt / 'physical/result.json', {})
            queue = read(attempt / 'physical/tool-queue.json', {})
            actual = {str(p.relative_to(attempt / 'rtl')): digest(p)
                      for p in sorted((attempt / 'rtl').rglob('*.sv'))}
            if review.get('decision') == 'APPROVE' and actual != review['rtl_sha256']:
                raise ValueError('Reviewed RTL changed: ' + str(attempt))
            manifest = read(attempt / 'physical/manifest.json')
            if manifest:
                for name, expected in manifest['files'].items():
                    if digest(attempt / 'physical' / name) != expected:
                        raise ValueError('Physical bundle source changed: ' + name)
                if any(manifest['files'].get('rtl/' + name) != value for name, value in actual.items()):
                    raise ValueError('Physical bundle differs from reviewed RTL')
            if result and result['manifest_sha256'] != digest(attempt / 'physical/manifest.json'):
                raise ValueError('Result describes a different physical manifest')
            for name, expected in result.get('reports', {}).items():
                if digest(attempt / 'physical' / name) != expected:
                    raise ValueError('Physical report changed: ' + name)
            usage_path = attempt / 'usage.jsonl'
            calls = [json.loads(line) for line in usage_path.read_text().splitlines()] if usage_path.exists() else []
            for call in calls:
                if not call['model_requested'].startswith('gpt-5.3-codex') or not call['model_returned'].startswith('gpt-5.3-codex'):
                    raise ValueError('Unexpected model in trial')
            route_path = attempt / 'physical/route_status.rpt'
            conflicts = None
            if route_path.is_file():
                match = re.search(r'# of nets with resource conflicts[^:\n]*:\s*([\d,]+)', route_path.read_text(), re.I)
                if match:
                    conflicts = int(match[1].replace(',', ''))
            attempts.append({'attempt': attempt.name, 'generation': generation.get('status'),
                'changed_modules': generation.get('changed_modules'), 'review': review.get('decision'),
                'rtl_sha256': actual, 'latency': review.get('latency'),
                'focused_check': review.get('focused_readout_check'),
                'physical_status': result.get('status') or queue.get('status') or 'NOT_SUBMITTED',
                'metrics': result.get('metrics'), 'conflicting_nets': conflicts,
                'physical_error': result.get('error'), 'physical_bundle': str(attempt / 'physical') if manifest else None,
                'model_calls': len(calls),
                'tokens': {key: sum((c.get('usage') or {}).get(key, 0) for c in calls)
                           for key in ('input_tokens', 'output_tokens', 'total_tokens')},
                'reported_models': sorted({c['model_returned'] for c in calls})})
        row = {'case':case.name, 'attempts':attempts,
               'config':read(case / 'original-state.json')['vivado_config']}
        if export:
            path = REPORT / (case.name + '.zip')
            allowed = {'.json','.jsonl','.sv','.yaml','.md','.tcl','.tsv','.rpt','.log','.jou'}
            with zipfile.ZipFile(path, 'w', compression=zipfile.ZIP_DEFLATED, compresslevel=6) as archive:
                for source in sorted(case.rglob('*')):
                    rel = source.relative_to(case)
                    if not source.is_file() or source.suffix not in allowed:
                        continue
                    if any(part.startswith('obj') or part in {'.Xil','__pycache__'} for part in rel.parts):
                        continue
                    # API trace and seed state are deliberately omitted. Exact context,
                    # structured results and response usage are retained separately.
                    if 'logs' in rel.parts or source.name == 'original-state.json':
                        continue
                    if source.name.startswith('physical-worker') or source.name.startswith('generate-'):
                        continue
                    if rel.parts[0] == 'architecture' and source.name not in {
                            'architecture_contract.yaml', 'interface_contract.yaml',
                            'module_manifest.json', 'acceptance_criteria.yaml'}:
                        continue
                    archive.write(source, rel.as_posix())
                archive.writestr('case-summary.json', json.dumps(row, indent=2) + '\n')
            row.update(evidence_zip=path.name, evidence_zip_sha256=digest(path))
        rows.append(row)
    output = {'updated_at': datetime.now(timezone.utc).isoformat(),
        'scope':'MANUALLY_REFINED_ACCUMULATOR_READOUT',
        'full_functional_regression':'NOT_RUN', 'cases':rows,
        'model_calls':sum(a['model_calls'] for r in rows for a in r['attempts']),
        'tokens':{key:sum(a['tokens'][key] for r in rows for a in r['attempts'])
                  for key in ('input_tokens','output_tokens','total_tokens')}}
    REPORT.mkdir(parents=True, exist_ok=True)
    if export:
        support = REPORT / 'replay-support.zip'
        manifest = read(root / 'manifest.json')
        with zipfile.ZipFile(support, 'w', compression=zipfile.ZIP_DEFLATED, compresslevel=6) as archive:
            for name, expected in manifest['runtime_sources'].items():
                source = root / 'runtime' / name
                if digest(source) != expected:
                    raise ValueError('Frozen generation runtime changed: ' + name)
                archive.write(source, 'runtime/' + name)
            for name in ('manifest.json', 'driver-revisions.json', 'run_sv.py', 'watch_results.py'):
                if (root / name).is_file():
                    archive.write(root / name, name)
            for name in ('readout_refinement.py', 'collect_readout_refinement.py'):
                archive.write(STUDY / 'scripts' / name, 'scripts/' + name)
        output['replay_support'] = {'path':support.name, 'sha256':digest(support)}
    (REPORT / 'status.json').write_text(json.dumps(output, indent=2) + '\n')
    print(json.dumps({'model_calls':output['model_calls'], 'tokens':output['tokens'],
        'physical':{r['case']:[(a['attempt'],a['physical_status'],a['metrics']) for a in r['attempts']
                               if a['physical_bundle']] for r in rows}}, indent=2))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--root', type=Path, default=DEFAULT_ROOT)
    parser.add_argument('--export', action='store_true')
    args = parser.parse_args()
    REPORT.mkdir(parents=True, exist_ok=True)
    collect(args.root, args.export)
