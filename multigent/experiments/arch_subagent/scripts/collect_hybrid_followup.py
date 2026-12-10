"""Collect one source-bound hybrid trial; optional bounded watch makes no API calls."""
from __future__ import annotations
import argparse
from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path
import time
import zipfile

import hybrid_physical_followup as trial
import readout_refinement as base

REPORT = Path(__file__).resolve().parents[1] / 'reports/hybrid-physical-followup-20261209'


def read(path):
    return json.loads(path.read_text()) if path.exists() else {}


def collect(export=False):
    root = trial.ROOT / 'runs' / trial.CASE / 'r1'
    bundle = root / 'physical'
    physical = read(bundle / 'result.json')
    queue = read(bundle / 'tool-queue.json')
    review = read(root / 'review.json')
    if physical:
        assert physical['manifest_sha256'] == base.sha(bundle / 'manifest.json')
    if review:
        assert review['rtl_sha256'] == base.hashes(root / 'rtl')
    manifest = read(bundle / 'manifest.json')
    if manifest:
        assert all(base.sha(bundle / name) == h for name, h in manifest['files'].items())
    metrics = physical.get('metrics') or {}
    record = {'updated_at': datetime.now(timezone.utc).isoformat(), 'run': trial.ROOT.name,
              'design': trial.CASE, 'attempt': 'r1',
              'generation_status': read(root / 'generation.json').get('status'),
              'independent_review': review.get('decision'),
              'focused_checks': {n: read(root / f'checks/{n}/result.json').get('status') for n in ('trees','gemv')},
              'lint': read(root / 'lint.json').get('status'),
              'physical_status': physical.get('status') or queue.get('status') or 'PREPARING',
              'wns_ns': metrics.get('wns_ns'), 'whs_ns': metrics.get('whs_ns'),
              'metrics': metrics or None, 'physical_finished': bool(physical),
              'full_arithmetic_verification': 'NOT_RUN',
              'candidate_sha256': base.hashes(root / 'rtl'),
              'launch': read(trial.ROOT / 'physical-r1-launch.json'),
              'api_usage': [json.loads(l) for l in (root / 'usage.jsonl').read_text().splitlines()]}
    lines = ['# Hybrid physical follow-up status', '', f"Updated {record['updated_at']} (UTC).", '',
             '| Candidate | Generation | Independent review | Focused checks | Lint | Physical | Routed WNS |',
             '|---|---|---|---|---|---|---|',
             f"| {trial.CASE}/r1 | {record['generation_status']} | {record['independent_review']} | {record['focused_checks']} | {record['lint']} | {record['physical_status']} | {record['wns_ns'] if record['wns_ns'] is not None else 'pending/unavailable'} |", '',
             'Full arithmetic verification was not run. No timing acceptance is claimed for an illegal route.',
             'The bounded watcher collects reports only; it makes no model calls and does not rewrite RTL.']
    base.save(trial.ROOT / 'status.json', record)
    (trial.ROOT / 'LIVE_STATUS.md').write_text('\n'.join(lines)+'\n')
    if export:
        REPORT.mkdir(exist_ok=True)
        members = {}
        for f in sorted(trial.ROOT.rglob('*')):
            if not f.is_file() or f.suffix not in ('.sv','.tcl','.rpt','.json','.jsonl','.yaml','.md'):
                continue
            relative = f.relative_to(trial.ROOT)
            if any(p in ('runtime', 'obj', 'family-review', '__pycache__') for p in relative.parts):
                continue
            members['lab/' + relative.as_posix()] = f
        for name in ('generation-r1.log','physical-r1.log','check-trees.log','check-gemv.log'):
            f=trial.ROOT/name
            if f.exists():members['lab/'+name]=f
        for n in ('trees','gemv'):
            f=root/f'checks/{n}/simulation.log'
            if f.exists():members['lab/'+str(f.relative_to(trial.ROOT))]=f
        hashes={}
        with zipfile.ZipFile(REPORT/'evidence.zip','w',compression=zipfile.ZIP_DEFLATED,compresslevel=6) as z:
            for name,f in sorted(members.items()):
                data=f.read_bytes()
                z.writestr(name,data)
                hashes[name]=hashlib.sha256(data).hexdigest()
        record['export']={'files':hashes,'archive_sha256':base.sha(REPORT/'evidence.zip')}
        base.save(REPORT/'status.json',record)
        (REPORT/'STATUS.md').write_text('\n'.join(lines)+'\n')
    return record


if __name__ == '__main__':
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--export',action='store_true')
    p.add_argument('--watch',action='store_true')
    args=p.parse_args()
    if not args.watch:
        result=collect(args.export)
        print(json.dumps({'status':result['physical_status'],'finished':result['physical_finished']}))
    else:
        deadline=time.monotonic()+10*3600
        while time.monotonic()<deadline:
            try:
                result=collect()
                if result['physical_finished']:
                    collect(True)
                    break
            except (OSError, ValueError, AssertionError) as exc:
                base.save(trial.ROOT/'collector-error.json',{'error':str(exc)})
            time.sleep(30)
