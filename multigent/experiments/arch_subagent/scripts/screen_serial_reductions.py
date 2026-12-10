"""Rebuild the 30-design serial-reduction screen from frozen release evidence."""
from __future__ import annotations
import csv
import importlib.util
import json
from pathlib import Path
import hashlib

ROOT = Path(__file__).resolve().parents[1]
RULE = ROOT / 'rules/serial-dsp-reduction/inspector.py'
DEST = ROOT / 'reports/serial-reduction-family-20261209'


def main():
    spec = importlib.util.spec_from_file_location('serial_reduction', RULE)
    rule = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(rule)
    path_file = ROOT / 'reports/archive-20261207/setup-paths.csv'
    paths = list(csv.DictReader(path_file.open()))
    rows, detailed = [], []
    for file in sorted((ROOT / 'data/trajectories').glob('*.json')):
        run = json.loads(file.read_text())
        if run['category'] not in ('gemm_original', 'toy_original'):
            continue
        sample = [p for p in paths if p['run_id'] == run['run_id'] and p['round'] == '0']
        result = rule.inspect_paths(sample)
        rounds = run['rounds']
        p0, p1 = rounds[0]['ppa'], rounds[1]['ppa']
        w0, w1 = (p0 or {}).get('wns_ns'), (p1 or {}).get('wns_ns')
        worst = sorted(sample, key=lambda p: int(p['rank']))[0] if sample else {}
        row = {'design': run['run_id'], 'classification': result['status'],
               'baseline': 'LEGAL_PASS' if p0 and w0 >= 0 else 'LEGAL_TIMING_MISS' if p0 else 'ILLEGAL_ROUTE' if sample else 'NO_PHYSICAL_BASELINE',
               'baseline_wns_ns': w0, 'round1_wns_ns': w1,
               'gain_ns': round(w1-w0, 3) if w0 is not None and w1 is not None else None,
               'worst_path_dsp_alu': worst.get('dsp_alu'), 'sample_stage': worst.get('stage'),
               'matching_path_count': sum(int(p['dsp_alu']) >= 8 for p in sample),
               'sample_size': len(sample), 'proposal_modules': ', '.join((run.get('proposal') or {}).get('affected_modules', [])),
               'evidence_zip': run['evidence']['path'], 'reason': result.get('reason')}
        rows.append(row)
        detailed.append({'design': run['run_id'], 'inspection': result, 'paths': sample,
                         'trajectory_sha256': hashlib.sha256(file.read_bytes()).hexdigest()})
    assert len(rows) == 30
    DEST.mkdir(exist_ok=True)
    with (DEST / 'coverage.csv').open('w') as f:
        writer = csv.DictWriter(f, fieldnames=list(rows[0]), lineterminator='\n')
        writer.writeheader()
        writer.writerows(rows)
    (DEST / 'screen.json').write_text(json.dumps({
        'scope': 'Retrospective report screen; six positive RTL cases independently reviewed by Codex; no new guided physical experiment',
        'rule_sha256': hashlib.sha256(RULE.read_bytes()).hexdigest(),
        'path_table_sha256': hashlib.sha256(path_file.read_bytes()).hexdigest(),
        'results': detailed}, indent=2) + '\n')
    from collections import Counter
    print(json.dumps(dict(Counter(row['classification'] for row in rows))))


if __name__ == '__main__':
    main()
